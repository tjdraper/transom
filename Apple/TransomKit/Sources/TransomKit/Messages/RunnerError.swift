/// Says what kind of error an answer holds, as §16 of the spec lists them.
public struct ErrorCode: RawRepresentable, Hashable, Codable, Sendable {
    public static let invalidRequest = ErrorCode(rawValue: -32600)
    public static let methodNotFound = ErrorCode(rawValue: -32601)
    public static let invalidParams = ErrorCode(rawValue: -32602)
    public static let internalError = ErrorCode(rawValue: -32603)
    public static let unauthenticated = ErrorCode(rawValue: 1000)
    public static let signInFailed = ErrorCode(rawValue: 1001)
    public static let rateLimited = ErrorCode(rawValue: 1002)
    public static let pairingRefused = ErrorCode(rawValue: 1003)
    public static let presenceFailed = ErrorCode(rawValue: 1004)
    public static let needsPerson = ErrorCode(rawValue: 1005)
    public static let localOnly = ErrorCode(rawValue: 1006)
    public static let notListening = ErrorCode(rawValue: 1007)
    public static let cancelled = ErrorCode(rawValue: 1010)
    public static let notFound = ErrorCode(rawValue: 1011)
    public static let alreadyAnswered = ErrorCode(rawValue: 1012)
    public static let noApp = ErrorCode(rawValue: 1013)
    public static let unreadable = ErrorCode(rawValue: 1020)
    public static let notText = ErrorCode(rawValue: 1021)
    public static let alreadyExists = ErrorCode(rawValue: 1022)
    public static let noTrash = ErrorCode(rawValue: 1023)
    public static let writeFailed = ErrorCode(rawValue: 1024)
    public static let isOpen = ErrorCode(rawValue: 1025)
    public static let isScratch = ErrorCode(rawValue: 1026)
    public static let outOfDate = ErrorCode(rawValue: 1030)
    public static let versionGone = ErrorCode(rawValue: 1031)
    public static let hasConflicts = ErrorCode(rawValue: 1032)
    public static let hasUnsavedEdits = ErrorCode(rawValue: 1033)
    public static let cannotEncode = ErrorCode(rawValue: 1034)
    public static let badPattern = ErrorCode(rawValue: 1040)

    public let rawValue: Int

    public init(rawValue: Int) {
        self.rawValue = rawValue
    }
}

/// A refusal or a failure. The message is safe to log, and the data may not be.
public struct RunnerError: Error, Codable, Equatable, Sendable {
    public let code: ErrorCode
    public let message: String
    public let data: JSONValue?

    public init(code: ErrorCode, message: String, data: JSONValue? = nil) {
        self.code = code
        self.message = message
        self.data = data
    }
}
