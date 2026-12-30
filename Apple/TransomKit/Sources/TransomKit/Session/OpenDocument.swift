/// Returned for a change to a document whose text hasn't all arrived, or for a choice made while
/// something typed is still unanswered.
public struct DocumentNotReady: Error, Equatable, Sendable {}

/// An open file, with what was typed in it on top of the text shared with the runner.
public final class OpenDocument {
    enum Step {
        case open, opening, upload, follow
        // The runner refused an edit for a reason that sending it again wouldn't change.
        case stopped
    }

    struct Upload {
        let documentID: String
        var uploadID: String?
        var offset: ByteOffset = 0
        var keep = false
        var isAsked = false
    }

    // A choice a person made looking at the current text.
    struct Choice {
        let method: String
        let params: JSONValue
    }

    /// What to show: the shared text with everything typed since.
    public internal(set) var text: DocumentText = ""
    /// Why the runner refused an edit, if it did. What was typed is still kept.
    public internal(set) var refusal: RunnerError?
    /// Why the last save was refused, if it was.
    public internal(set) var saveRefusal: RunnerError?
    public internal(set) var path: String

    /// The document that was already open for the same file, under another path. It takes this one's
    /// place.
    public internal(set) var sameAs: OpenDocument?

    let newID: () -> String
    /// Where the text is shown and typed in, when that isn't `text` itself.
    weak var screen: (any DocumentScreen)?
    var step = Step.open
    // The document's ID on this connection. The shared text keeps its own ID until the text that
    // replaces it has all arrived, so an edit never names a version of the wrong one.
    var followedID = ""
    var shared = SharedText()
    // Each conflict's other text, since the runner sends it only once.
    var others: [String: SentText] = [:]
    var waiting: WaitingEdit?
    var isSent = false
    // Made to the text that `waiting` makes.
    var typed: [Change] = []
    // False until the first text has all arrived.
    var isLoaded = false
    // How large the shared text is when only the runner still has it, so that edits to it can be sent,
    // and nothing else can be done.
    var missingText: ByteOffset?
    // True for edits to a text that neither has any more. They stay on disk.
    var isLost = false
    // The most bytes to open without asking a person.
    var largest: Int?
    // True once a change was ignored that no answer is about to bring.
    var isBehind = false
    var reading: ArrivingText?
    var unread: [ArrivingText] = []
    var upload: Upload?
    var choice: Choice?
    // Until the runner has answered the last choice.
    var isChoosing = false
    var isClosing = false
    // True once the runner has been asked to stop sending changes.
    var isLeaving = false
    var isClosed = false
    // What the text kept on disk needs to become the shared text, or nil when it has to be written anew.
    var sinceKept: [Change]?
    // The shared text's hash, once it's been worked out for the text as it is.
    var sharedHash: String?

    init(path: String, newID: @escaping () -> String) {
        self.path = path
        self.newID = newID
    }

    convenience init(kept: KeptDocument, newID: @escaping () -> String) {
        self.init(path: kept.path, newID: newID)
        shared = kept.shared
        followedID = kept.shared.documentID
        waiting = kept.waiting
        typed = kept.typed
        isLoaded = true
        missingText = kept.missingText
        if missingText == nil {
            // Kept edits are checked when they're read, so the fallback is never expected.
            text = (try? kept.text()) ?? kept.shared.text
        }
    }

    public var documentID: String {
        followedID
    }

    /// Everything else, with every conflict's other text that has arrived.
    public var state: DocumentState {
        shared.state
    }

    /// Changes the text. It never waits, and what it changed is sent by the session's `next()`.
    public func type(_ changes: [Change]) throws {
        guard isReady else {
            throw DocumentNotReady()
        }
        text = try text.applying(changes)
        typed = Change.compose(typed, changes)
        if reading != nil {
            reading = nil
            isBehind = true
        }
    }

    /// Settles conflicts, making changes to the text as part of it.
    public func resolve(_ conflictIDs: [String], changes: [Change]) throws {
        try choose("document/resolve", ConflictResolution(
            documentID: shared.documentID, version: shared.version, conflictIDs: conflictIDs, changes: changes
        ))
    }

    /// Throws away the unsaved edits.
    public func revert() throws {
        try choose("document/revert", current)
    }

    /// Changes the encoding the file is saved in, or reads it again as that one.
    public func setEncoding(_ encoding: String, reread: Bool) throws {
        try choose("document/setEncoding", EncodingChange(
            documentID: shared.documentID, version: shared.version, encoding: encoding, reread: reread
        ))
    }

    /// Stops following the file, once everything typed in it has been answered.
    public func close() {
        isClosing = true
    }

    /// Says that someone is looking at a line. If it hasn't arrived, it's asked for next.
    public func want(line: Int64) {
        reading?.want(line: line)
    }

    /// How much of the text has arrived, in percent, while it does.
    var progress: Int? {
        isLoaded ? nil : reading?.progress
    }

    var isReady: Bool {
        isLoaded && missingText == nil
    }

    var current: DocumentVersion {
        DocumentVersion(documentID: shared.documentID, version: shared.version)
    }

    var hasUnanswered: Bool {
        !(waiting?.changes.isEmpty ?? true) || !typed.isEmpty
    }

    // Whether the text on screen is the newest the client has been told of.
    var isSettled: Bool {
        !isScreenAhead && step == .follow && isReady && waiting == nil && typed.isEmpty && !isBehind && reading == nil
            && !isChoosing
    }

    var isScreenAhead: Bool {
        screen?.isAhead ?? false
    }

    var kept: KeptDocument {
        KeptDocument(path: path, shared: shared, waiting: waiting, typed: typed, missingText: missingText)
    }

    func disconnected() {
        guard !isLost else {
            return
        }
        step = .open
        isClosed = isClosed || ((isClosing || isLeaving) && !hasUnanswered)
        isLeaving = false
        isSent = false
        isBehind = false
        reading = nil
        unread = []
        upload = nil
        choice = nil
        isChoosing = false
        refusal = nil
        if waiting?.changes.isEmpty == true {
            waiting = nil
        }
    }

    private func choose(_ method: String, _ params: some Encodable) throws {
        guard isSettled else {
            throw DocumentNotReady()
        }
        refusal = nil
        choice = Choice(method: method, params: try JSONValue(encoding: params))
        isChoosing = true
    }
}
