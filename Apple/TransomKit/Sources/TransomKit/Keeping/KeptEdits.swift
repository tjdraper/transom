import Foundation

/// Everything about a document's unanswered edits but the text they start from.
private struct KeptRecord: Codable, Equatable {
    private enum CodingKeys: String, CodingKey {
        case text, sinceKept, path, version, state, waiting, typed
        case documentID = "documentId"
    }

    let text: String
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
final class KeptEdits {
    private struct Kept {
        let name: String
        var text: String
        var record: KeptRecord?
    }

    // Past this, writing the whole text again costs less than writing the changes with every edit.
    private static let heaviestChanges = 256 << 10
    private static let recordSuffix = ".edits"
    private static let textSuffix = ".text"

    private let folder: URL
    private var kept: [ObjectIdentifier: Kept] = [:]
    private var found: [Kept] = []
    /// Whether something here couldn't be read, so what was typed may be missing.
    private(set) var hasUnreadable = false

    init(folder: URL) {
        self.folder = folder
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

    /// Makes the disk hold every document's unanswered edits, and no others.
    func keep(_ documents: [OpenDocument]) throws {
        var gone = Set(kept.keys)
        for document in documents {
            let id = ObjectIdentifier(document)
            gone.remove(id)
            if document.hasUnanswered {
                try keep(document, id)
            } else if let entry = kept[id], entry.record != nil {
                try remove(entry.name + Self.recordSuffix)
                kept[id]?.record = nil
            }
        }
        for id in gone {
            if let entry = kept[id] {
                try remove(entry.name + Self.recordSuffix)
                try remove(entry.text)
                kept[id] = nil
            }
        }
    }

    /// Goes on keeping the documents made from what `read()` returned, in the same order, and clears
    /// away texts that nothing needs.
    func adopt(_ documents: [OpenDocument]) throws {
        for (document, entry) in zip(documents, found) {
            document.sinceKept = entry.record?.sinceKept
            kept[ObjectIdentifier(document)] = entry
        }
        let needed = Set(found.map(\.text))
        found = []
        // A record that can't be read may need any of them.
        guard !hasUnreadable else {
            return
        }
        for name in names() where name.hasSuffix(Self.textSuffix) && !needed.contains(name) {
            try remove(name)
        }
    }

    private func keep(_ document: OpenDocument, _ id: ObjectIdentifier) throws {
        var entry = kept[id] ?? Kept(name: UUID().uuidString, text: "")
        var replaced: String?
        let weight = document.sinceKept?.reduce(0) { $0 + $1.text.utf8.count + 32 } ?? .max
        if entry.text.isEmpty || weight > Self.heaviestChanges {
            replaced = entry.text.isEmpty ? nil : entry.text
            entry.text = UUID().uuidString + Self.textSuffix
            try write(Data(document.shared.text.utf8), to: entry.text)
            document.sinceKept = []
        }
        let record = KeptRecord(
            text: entry.text, sinceKept: document.sinceKept ?? [], path: document.path,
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
        let data = try Data(contentsOf: folder.appending(path: record.text))
        guard let text = String(validating: data, as: UTF8.self) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let shared = SharedText(
            documentID: record.documentID, version: record.version,
            text: try Change.apply(record.sinceKept, to: text), state: record.state
        )
        let document = KeptDocument(path: record.path, shared: shared, waiting: record.waiting, typed: record.typed)
        _ = try document.text()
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
