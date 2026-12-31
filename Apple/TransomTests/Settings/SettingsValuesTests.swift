import Foundation
import Testing
@testable import Transom

struct SettingsValuesTests {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    private func values(_ text: String) throws -> SettingsValues {
        try SettingsValues(Data(text.utf8))
    }

    @Test func twoDevicesComeToTheSameSettings() throws {
        // Arrange. Both start with the same file, with one setting from before any of them had a time.
        var first = try values(#"{"old": 1, "both": "a", "gone": true}"#)
        first.change(["both": "b"], at: start)
        var second = first
        first.change(["one": 1, "both": "c"], at: start.addingTimeInterval(10))
        second.change(["two": 2, "both": "d"], removing: ["gone"], at: start.addingTimeInterval(20))

        // Act
        var onFirst = first
        onFirst.merge(second)
        var onSecond = second
        onSecond.merge(first)

        // Assert
        #expect(onFirst.settings as NSDictionary == ["old": 1, "one": 1, "two": 2, "both": "d"])
        #expect(try onFirst.written() == onSecond.written())
        #expect(onFirst.isSame(as: onSecond))
    }

    @Test func aLaterChangeWinsWhateverTheClockSays() throws {
        // Arrange. The one before it came from a device whose clock is ahead.
        var values = SettingsValues()
        values.change(["a": 1], at: start.addingTimeInterval(9999))
        let before = values

        // Act
        values.change(["a": 2], at: start)

        // Assert
        #expect(values.isNewer("a", than: before) && !before.isNewer("a", than: values))
    }

    @Test func theyAreTheSameOnceRead() throws {
        // Arrange
        var written = SettingsValues()
        written.change(["a": [1, 2.5], "b": NSNull()], removing: ["c"], at: start)

        // Act and assert
        let read = try SettingsValues(written.written())
        #expect(read.isSame(as: written) && read.isNewer("c", than: SettingsValues()))
        #expect(read.settings["changedAt"] == nil)
    }

    @Test func numbersAreWrittenAsTheyWere() throws {
        // Arrange
        let text = #"{"a": 1.6, "b": [{"c": 1.1}], "d": 3, "e": true, "f": 1e300}"#

        // Act
        let written = try values(String(bytes: values(text).written(), encoding: .utf8) ?? "").written()

        // Assert
        let lines = try #require(String(bytes: written, encoding: .utf8))
        #expect(lines.contains("\"a\" : 1.6,") && lines.contains("\"c\" : 1.1\n") && lines.contains("\"d\" : 3,"))
        #expect(lines.contains("\"e\" : true"))
        #expect(try SettingsValues(written).settings["f"] as? Double == 1e300)
    }

    @Test func timesThatArentTimesMeanNothing() throws {
        // Arrange
        let odd = try values(#"{"a": 1, "changedAt": {"a": "zzz", "b": 5}}"#)
        let none = try values(#"{"a": 2, "changedAt": "now"}"#)

        // Act and assert
        #expect(!odd.isNewer("a", than: none) && !none.isNewer("a", than: odd))
        #expect(throws: SettingsValues.Unreadable.self) { try values("[1]") }
    }
}
