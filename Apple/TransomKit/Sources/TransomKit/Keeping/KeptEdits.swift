import Foundation

/// Everything about a document's unanswered edits but the text they start from.
private struct KeptRecord: Codable, Equatable {
    private enum CodingKeys: String, CodingKey {
        case text, size, sinceKept, path, version, state, waiting, typed
        case documentID = "documentId"
    }

    /// The file with the text, or nil while only the runner has it.
    let text: String?
    /// How large the shared text is, when it's in no file here.
    let size: ByteOffset?
    let sinceKept: [Change]
    let path: String
    let documentID: String
    let version: Version
    let state: DocumentState
    let waiting: WaitingEdit?
    let typed: [Change]
}

/// Edits the runner hasn't answered, on this computer's disk, so nothing typed is lost when the app
/// or the connection dies.
///
/// Each document with some has a small record, written for every edit, and the text its changes start
/// from in a file of its own. That way typing in a large file never writes all of it again.
///
/// A large text isn't written at all while there's a connection, since the runner has it on its own disk
/// before it answers an edit. Without one, it's written once, apart, and until then the record says which
/// of the runner's versions the edits were made to.
final class KeptEdits {
    private struct Kept {
        let name: String
        var text: String?
        var record: KeptRecord?
        var isWriting = false
    }

    /// A large text to write to a file, which can take a while.
    struct TextToKeep: Sendable {
        fileprivate let id: ObjectIdentifier
        fileprivate let name: String
        fileprivate let text: DocumentText
        fileprivate let url: URL

        func write() throws {
            try text.write(to: url)
        }
    }

    // Past this, writing the whole text again costs less than writing the changes with every edit.
    private static let heaviestChanges = 256 << 10
    private static let heaviestChangesToLarge = 4 << 20
    private static let recordSuffix = ".edits"
    private static let textSuffix = ".text"

    private let folder: URL
    /// How large a text can be and still be written straight away.
    private let smallText: ByteOffset
    private var kept: [ObjectIdentifier: Kept] = [:]
    private var found: [Kept] = []
    /// Whether something here couldn't be read, so what was typed may be missing.
    private(set) var hasUnreadable = false

    init(folder: URL, smallText: ByteOffset) {
        self.folder = folder
        self.smallText = smallText
    }

    /// The documents that had unanswered edits. One that can't be read is left where it is.
    func read() -> [KeptDocument] {
        var documents: [KeptDocument] = []
        for name in names().sorted() where name.hasSuffix(Self.recordSuffix) {
            do {
                let data = try Data(contentsOf: folder.appending(path: name))
                let record = try JSONDecoder().decode(KeptRecord.self, from: data)
                documents.append(try document(from: record))
                let ownName = String(name.dropLast(Self.recordSuffix.count))
                found.append(Kept(name: ownName, text: record.text, record: record))
            } catch {
                hasUnreadable = true
            }
        }
        return documents
    }

    /// Makes the disk hold every document's unanswered edits, and no others. Gives the large texts that
    /// have to be written too, which `finish(_:for:)` has to hear of.
    func keep(_ documents: [OpenDocument], isConnected: Bool) throws -> [TextToKeep] {
        var due: [TextToKeep] = []
        var gone = Set(kept.keys)
        for document in documents {
            let id = ObjectIdentifier(document)
            gone.remove(id)
            if document.isLost {
                hasUnreadable = true
            } else if document.hasUnanswered {
                try keep(document, id)
                if !isConnected, let text = textToKeep(of: document, id) {
                    due.append(text)
                }
            } else if let entry = kept[id], entry.record != nil {
                try remove(entry.name + Self.recordSuffix)
                kept[id]?.record = nil
            }
        }
        for id in gone {
            if let entry = kept[id] {
                try remove(entry.name + Self.recordSuffix)
                if let text = entry.text {
                    try remove(text)
                }
                kept[id] = nil
            }
        }
        return due
    }

    private func textToKeep(of document: OpenDocument, _ id: ObjectIdentifier) -> TextToKeep? {
        guard document.missingText == nil, let entry = kept[id], !entry.isWriting,
              entry.text == nil || weight(of: document) > Self.heaviestChangesToLarge else {
            return nil
        }
        kept[id]?.isWriting = true
        let name = UUID().uuidString + Self.textSuffix
        return TextToKeep(id: id, name: name, text: document.shared.text, url: folder.appending(path: name))
    }

    /// Goes on from a text that was written, unless it's been changed since.
    func finish(_ text: TextToKeep, isWritten: Bool, for documents: [OpenDocument]) throws {
        kept[text.id]?.isWriting = false
        let document = documents.first { ObjectIdentifier($0) == text.id }
        guard isWritten, let document, let entry = kept[text.id], document.shared.text == text.text else {
            try remove(text.name)
            return
        }
        kept[text.id]?.text = text.name
        document.sinceKept = []
        if document.hasUnanswered {
            try keep(document, text.id)
        }
        if let old = entry.text {
            try remove(old)
        }
    }

    /// Goes on keeping the documents made from what `read()` returned, in the same order, and clears
    /// away texts that nothing needs.
    func adopt(_ documents: [OpenDocument]) throws {
        for (document, entry) in zip(documents, found) {
            document.sinceKept = entry.record?.sinceKept
            kept[ObjectIdentifier(document)] = entry
        }
        let needed = Set(found.compactMap(\.text))
        found = []
        // A record that can't be read may need any of them.
        guard !hasUnreadable else {
            return
        }
        for name in names() where name.hasSuffix(Self.textSuffix) && !needed.contains(name) {
            try remove(name)
        }
    }

    private func weight(of document: OpenDocument) -> Int {
        document.sinceKept?.reduce(0) { $0 + $1.text.utf8.count + 32 } ?? .max
    }

    private func keep(_ document: OpenDocument, _ id: ObjectIdentifier) throws {
        var entry = kept[id] ?? Kept(name: UUID().uuidString)
        let isLarge = document.missingText != nil || document.shared.text.end > smallText
        var replaced: String?
        if document.sinceKept == nil {
            replaced = entry.text
            entry.text = nil
        }
        if !isLarge, entry.text == nil || weight(of: document) > Self.heaviestChanges {
            replaced = replaced ?? entry.text
            let name = UUID().uuidString + Self.textSuffix
            try write(Data(document.shared.text.string.utf8), to: name)
            entry.text = name
            document.sinceKept = []
        }
        let record = KeptRecord(
            text: entry.text, size: entry.text == nil ? document.missingText ?? document.shared.text.end : nil,
            sinceKept: entry.text == nil ? [] : document.sinceKept ?? [], path: document.path,
            documentID: document.shared.documentID, version: document.shared.version, state: document.shared.state,
            waiting: document.waiting, typed: document.typed
        )
        if record != entry.record {
            try write(JSONEncoder().encode(record), to: entry.name + Self.recordSuffix)
            entry.record = record
        }
        kept[id] = entry
        // Only once the record names the new one.
        if let replaced {
            try remove(replaced)
        }
    }

    private func names() -> [String] {
        (try? FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false))) ?? []
    }

    private func document(from record: KeptRecord) throws -> KeptDocument {
        var text: DocumentText = ""
        if let name = record.text {
            text = try DocumentText(contentsOf: folder.appending(path: name)).applying(record.sinceKept)
        } else if record.size == nil {
            throw CocoaError(.fileReadCorruptFile)
        }
        let shared = SharedText(
            documentID: record.documentID, version: record.version, text: text, state: record.state
        )
        let document = KeptDocument(
            path: record.path, shared: shared, waiting: record.waiting, typed: record.typed,
            missingText: record.text == nil ? record.size : nil
        )
        if document.missingText == nil {
            _ = try document.text()
        }
        return document
    }

    private func write(_ data: Data, to name: String) throws {
        try FileManager.default.createDirectory(
            at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]
        )
        try data.write(to: folder.appending(path: name), options: .atomic)
    }

    private func remove(_ name: String) throws {
        do {
            try FileManager.default.removeItem(at: folder.appending(path: name))
        } catch CocoaError.fileNoSuchFile {
            return
        }
    }
}
