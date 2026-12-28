import TransomKit

/// What each made-up value in an exchange stands for, such as `{"$": "edit1"}`.
final class ExchangeNames {
    private var values: [String: JSONValue] = [:]

    /// Puts values in place of names. A name it hasn't met gets a value of its own.
    func fill(_ value: JSONValue) -> JSONValue {
        if let name = name(in: value) {
            let known = values[name] ?? .string("made-up-\(name)")
            values[name] = known
            return known
        }
        return switch value {
        case let .object(members): .object(members.mapValues(fill))
        case let .array(elements): .array(elements.map(fill))
        default: value
        }
    }

    /// Whether `got` is `want`, learning the names it meets for the first time.
    func match(_ want: JSONValue, _ got: JSONValue) -> Bool {
        if let name = name(in: want) {
            if let known = values[name] {
                return match(known, got)
            }
            values[name] = got
            return true
        }
        switch (want, got) {
        case let (.object(want), .object(got)):
            return want.count == got.count && want.allSatisfy { key, value in
                got[key].map { match(value, $0) } ?? false
            }
        case let (.array(want), .array(got)):
            return want.count == got.count && zip(want, got).allSatisfy(match)
        case let (.string(want), .string(got)):
            // Swift's own comparison takes two ways of writing a letter as the same.
            return want.utf8.elementsEqual(got.utf8)
        default:
            return want == got
        }
    }

    private func name(in value: JSONValue) -> String? {
        guard case let .object(members) = value, members.count == 1, case let .string(name) = members["$"] else {
            return nil
        }
        return name
    }
}
