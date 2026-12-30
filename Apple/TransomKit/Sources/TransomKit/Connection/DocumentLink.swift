import Synchronization

/// What's known about a document besides its text.
public struct DocumentStatus: Equatable, Sendable {
    public var path: String
    public var state = DocumentState()
    /// Why the file couldn't be opened, or an edit to it was refused.
    public var refusal: RunnerError?
    public var saveRefusal: RunnerError?
    /// Whether something typed hasn't reached the runner's disk yet.
    public var isWaiting = false
    /// How much of the text has arrived, in percent, until all of it has.
    public var progress: Int?
    /// Set when the file turned out to be open already under another path, with that document.
    public var sameAs: DocumentLink?

    public init(path: String) {
        self.path = path
    }

    public static func == (lhs: DocumentStatus, rhs: DocumentStatus) -> Bool {
        lhs.path == rhs.path && lhs.state == rhs.state && lhs.refusal == rhs.refusal
            && lhs.saveRefusal == rhs.saveRefusal && lhs.isWaiting == rhs.isWaiting
            && lhs.progress == rhs.progress && lhs.sameAs === rhs.sameAs
    }
}

/// Joins an editor on the main thread to a document in its runner's client, so that neither ever
/// waits for the other. What's typed goes one way and changes from elsewhere the other. A change from
/// elsewhere is let through only while nothing typed is on its way, as §9 of the spec has it, so the
/// two never cross.
public final class DocumentLink: DocumentScreen, Sendable {
    private struct Contents {
        var typed: [Change] = []
        var isTyping = false
        var arrivals: [TextArrival] = []
        var status: DocumentStatus
        var wanted: Int64?

        mutating func takeArrivals() -> [TextArrival] {
            defer { arrivals = [] }
            return arrivals
        }
    }

    /// Something happens here whenever there are new arrivals or a new status.
    public let updates: AsyncStream<Void>
    private let updated: AsyncStream<Void>.Continuation
    private let contents: Mutex<Contents>
    private let onTyped: @Sendable () -> Void

    init(path: String, onTyped: @escaping @Sendable () -> Void) {
        contents = Mutex(Contents(status: DocumentStatus(path: path)))
        self.onTyped = onTyped
        (updates, updated) = AsyncStream.makeStream(bufferingPolicy: .bufferingNewest(1))
    }

    public var status: DocumentStatus {
        contents.withLock(\.status)
    }

    /// Whether `startTyping()` has been called without `finishTyping(_:)`.
    public var isTyping: Bool {
        contents.withLock(\.isTyping)
    }

    /// Holds back changes from elsewhere until `finishTyping(_:)`. Whatever is returned has to be made
    /// to the text on screen before it's edited.
    public func startTyping() -> [TextArrival] {
        contents.withLock { contents in
            contents.isTyping = true
            return contents.takeArrivals()
        }
    }

    /// Passes on what was typed since `startTyping()`.
    public func finishTyping(_ changes: [Change]) {
        contents.withLock { contents in
            contents.typed = Change.compose(contents.typed, changes)
            contents.isTyping = false
        }
        onTyped()
    }

    /// What has to be made to the text on screen.
    public func takeArrivals() -> [TextArrival] {
        contents.withLock { $0.takeArrivals() }
    }

    /// Says that someone is looking at a line that hasn't arrived, so it's asked for next.
    public func want(line: Int64) {
        let isNew = contents.withLock { contents in
            defer { contents.wanted = line }
            return contents.wanted != line
        }
        if isNew {
            onTyped()
        }
    }

    func takeWanted() -> Int64? {
        contents.withLock { $0.wanted.take() }
    }

    var isAhead: Bool {
        contents.withLock { $0.isTyping || !$0.typed.isEmpty }
    }

    func show(_ arrival: TextArrival) -> Bool {
        let isShown = contents.withLock { contents in
            switch arrival {
            case .start:
                contents.arrivals = [arrival]
            case .more, .finish:
                contents.arrivals.append(arrival)
            case .changes, .replacement:
                if contents.isTyping || !contents.typed.isEmpty {
                    return false
                }
                contents.arrivals.append(arrival)
            }
            return true
        }
        updated.yield()
        return isShown
    }

    func takeTyped() -> [Change] {
        contents.withLock { contents in
            defer { contents.typed = [] }
            return contents.typed
        }
    }

    func update(_ status: DocumentStatus) {
        let isNew = contents.withLock { contents in
            defer { contents.status = status }
            return contents.status != status
        }
        if isNew {
            updated.yield()
        }
    }

    func finish() {
        updated.finish()
    }
}
