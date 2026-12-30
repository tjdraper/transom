import TransomCore

/// A text arriving in pieces, either a version of the document or a conflict's other text.
final class ArrivingText {
    let version: Version?
    let conflictID: String?
    private var pieces: transom.ArrivingText

    init(version: Version? = nil, conflictID: String? = nil) {
        self.version = version
        self.conflictID = conflictID
        pieces = transom.ArrivingText()
    }

    init(_ opened: DocumentOpenResult) {
        version = opened.version
        conflictID = nil
        let beginning = DocumentText(opened.text.text ?? "")
        pieces = transom.ArrivingText(Int64(opened.size.bytes), opened.lines, beginning.rope)
    }

    /// All of it, with the parts still to come missing.
    var text: DocumentText {
        DocumentText(pieces.text())
    }

    /// What has arrived from the start.
    var beginning: DocumentText {
        DocumentText(pieces.beginning())
    }

    var isWhole: Bool {
        pieces.isWhole()
    }

    /// How much of it has arrived, in percent.
    var progress: Int {
        let rope = pieces.text()
        return Int((rope.byteCount() - rope.missingBytes()) * 100 / max(rope.byteCount(), 1))
    }

    func want(line: Int64) {
        pieces.want(transom.LineIndex(value: line))
    }

    /// The next piece to ask for, if one is due.
    func next() -> transom.TextPiece? {
        let piece = pieces.next()
        return piece.isNeeded ? piece : nil
    }

    func take(_ result: DocumentReadResult, for asked: transom.TextPiece) throws {
        let start = transom.ByteOffset(value: Int64(result.offset.bytes))
        let line = transom.LineIndex(value: result.line)
        guard pieces.take(asked, start, line, Int64(result.size.bytes), DocumentText(result.text).rope) else {
            throw SessionError.wrongPiece
        }
    }
}

/// What an answer about a document is the answer to.
enum DocumentRequest {
    case open
    case upload
    case read(ArrivingText, transom.TextPiece)
    case edit
    case choice
    case close
}

struct DueRequest {
    let method: String
    let params: JSONValue
    let request: DocumentRequest

    init(_ method: String, _ params: some Encodable, _ request: DocumentRequest) throws {
        self.method = method
        self.params = try JSONValue(encoding: params)
        self.request = request
    }
}
