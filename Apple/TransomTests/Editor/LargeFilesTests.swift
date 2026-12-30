import Testing
@testable import Transom
import TransomKit

struct LargeFilesTests {
    private static let gigabyte = 1_000_000_000

    private func refusal(
        _ data: [String: JSONValue], isThisMac: Bool = true, most: Int = 10 * gigabyte
    ) -> OpeningRefusal {
        let error = RunnerError(code: .unreadable, message: "The file can’t be opened.", data: .object(data))
        return OpeningRefusal(error, of: "server.log", on: "Desk", isThisMac: isThisMac, most: most)
    }

    @Test func aPersonIsAskedAboutALargeFile() {
        let refusal = refusal(["reason": .string("overLargest"), "size": .integer(3_000_000_000)])
        #expect(refusal.askedSize == 3 * Self.gigabyte)
    }

    @Test func aFileThisMacHasNoMemoryForIsRefusedWithTheNumbers() {
        // Act
        let refusal = refusal(["reason": .string("overLargest"), "size": .integer(20_000_000_000)])

        // Assert
        #expect(refusal.askedSize == nil && !refusal.canTryAgain)
        #expect(refusal.text.contains("20 GB") && refusal.text.contains("10 GB") && refusal.text.contains("This Mac"))
    }

    @Test func aFileItsRunnerHasNoMemoryForSaysWhichComputerThatIs() {
        // Act
        let refusal = refusal([
            "reason": .string("tooLarge"), "size": .integer(9_000_000_000), "largest": .integer(2_000_000_000),
        ], isThisMac: false)

        // Assert
        #expect(refusal.askedSize == nil && !refusal.canTryAgain)
        #expect(refusal.text.contains("9 GB") && refusal.text.contains("2 GB") && refusal.text.contains("Desk"))
    }

    @Test func anyOtherRefusalCanBeTriedAgain() {
        let refusal = refusal(["reason": .string("denied")])
        #expect(refusal.canTryAgain && refusal.askedSize == nil && refusal.text == "The file can’t be opened.")
    }

    @Test func whatIsOpenAlreadyLeavesLessRoom() {
        // Arrange
        let memory = 16 << 30

        // Act
        let most = LargeFiles.most(withOpen: 0, memory: memory)

        // Assert
        #expect(most > 10 * Self.gigabyte && most < 12 << 30)
        #expect(LargeFiles.most(withOpen: Self.gigabyte, memory: memory) == most - Self.gigabyte)
        #expect(LargeFiles.most(withOpen: 100 * Self.gigabyte, memory: memory) == 1 << 20)
    }
}
