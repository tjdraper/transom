/// A text arriving in pieces, either a version of the document or a conflict's other text.
final class ArrivingText {
    let version: Version?
    let conflictID: String?
    var text = ""
    var size: ByteOffset
    var isAsked = false

    init(version: Version? = nil, conflictID: String? = nil, size: ByteOffset = 0) {
        self.version = version
        self.conflictID = conflictID
        self.size = size
    }

    var isWhole: Bool {
        ByteOffset(endOf: text) >= size
    }
}

/// What an answer about a document is the answer to.
enum DocumentRequest {
    case open
    case upload
    case read(ArrivingText)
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
