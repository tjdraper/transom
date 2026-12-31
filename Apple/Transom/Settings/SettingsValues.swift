#if os(macOS)
import Foundation

/// What one of the files in the settings folder has: JSON that a person can read and edit, and when each setting
/// in it was last changed. What this version of Transom doesn't know is left as it is, since other devices can
/// share the file.
nonisolated struct SettingsValues {
    struct Unreadable: Error {}

    private static let timesName = "changedAt"

    private(set) var settings: [String: Any] = [:]
    /// As ISO 8601 with milliseconds, in UTC, so comparing the texts compares the times.
    private var times: [String: String] = [:]

    init() {}

    init(_ data: Data) throws {
        guard var values = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw Unreadable()
        }
        times = (values.removeValue(forKey: Self.timesName) as? [String: Any] ?? [:])
            .compactMapValues { $0 as? String }
            .filter { (try? Date($0.value, strategy: Self.timeStyle)) != nil }
        settings = values
    }

    var isEmpty: Bool {
        settings.isEmpty
    }

    func written() throws -> Data {
        var values = settings
        if !times.isEmpty {
            values[Self.timesName] = times
        }
        let data = try JSONSerialization.data(
            withJSONObject: Self.plain(values), options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        )
        return data + Data("\n".utf8)
    }

    /// Has a number written as `1.6`, and not as the nearest that a computer has to it.
    private static func plain(_ value: Any) -> Any {
        switch value {
        case let values as [String: Any]: return values.mapValues(plain)
        case let values as [Any]: return values.map(plain)
        case let number as NSNumber where CFNumberIsFloatType(number):
            let decimal = NSDecimalNumber(string: String(number.doubleValue), locale: nil)
            return decimal.doubleValue == number.doubleValue ? decimal : number
        default: return value
        }
    }

    /// Whether both say the same, whenever they were changed.
    func hasSameSettings(as other: SettingsValues) -> Bool {
        settings as NSDictionary == other.settings as NSDictionary
    }

    func isSame(as other: SettingsValues) -> Bool {
        hasSameSettings(as: other) && times == other.times
    }

    // MARK: Changing them

    mutating func change(_ changes: [String: Any], removing removed: Set<String> = [], at now: Date = .now) {
        for (name, value) in changes {
            settings[name] = value
            times[name] = time(for: name, at: now)
        }
        for name in removed {
            settings[name] = nil
            times[name] = time(for: name, at: now)
        }
    }

    /// Later than the change before it, even one from a device whose clock is ahead.
    private func time(for name: String, at now: Date) -> String {
        let before = times[name].flatMap { try? Date($0, strategy: Self.timeStyle) }
        return max(now, before?.addingTimeInterval(0.001) ?? now).formatted(Self.timeStyle)
    }

    // MARK: Putting two together

    /// Whether a setting was changed here after it was in the other.
    func isNewer(_ name: String, than other: SettingsValues) -> Bool {
        times[name] ?? "" > other.times[name] ?? ""
    }

    /// Takes those of the settings that were changed later there.
    mutating func takeNewer(_ names: some Sequence<String>, from other: SettingsValues) {
        for name in names where other.isNewer(name, than: self) {
            settings[name] = other.settings[name]
            times[name] = other.times[name]
        }
    }

    /// Takes every change that's only in the other one, and the later of two to the same setting. Two devices that
    /// each do this come to the same settings.
    mutating func merge(_ other: SettingsValues) {
        takeNewer(Set(other.settings.keys).union(other.times.keys), from: other)
        for (name, value) in other.settings where settings[name] == nil && times[name] == nil {
            settings[name] = value
        }
    }

    private static var timeStyle: Date.ISO8601FormatStyle {
        Date.ISO8601FormatStyle(includingFractionalSeconds: true)
    }
}
#endif
