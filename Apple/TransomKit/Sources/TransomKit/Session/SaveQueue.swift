/// Every document being saved goes in one request, once all of them are ready for it.
struct SaveQueue {
    private struct Saving {
        var document: OpenDocument
        // What to save it in, until that has been asked for.
        var encoding: String?
        var tries = 0
    }

    // The first try, and saving again three times after the file had changed (§10 of the spec).
    private static let triesAtMost = 1 + 3

    private var saving: [Saving] = []
    private var isSaving = false

    mutating func add(_ documents: [(document: OpenDocument, encoding: String?)]) {
        for (document, encoding) in documents {
            document.saveRefusal = nil
            saving.append(Saving(document: document, encoding: encoding))
        }
    }

    /// A document that has just been given the encoding it's to be saved in, which has to be sent first.
    mutating func nextToEncode() throws -> OpenDocument? {
        guard !isSaving else {
            return nil
        }
        for index in saving.indices where saving[index].document.isSettled {
            let document = saving[index].document
            guard let encoding = saving[index].encoding.take(), encoding != document.state.encoding else {
                continue
            }
            try document.setEncoding(encoding, reread: false)
            return document
        }
        return nil
    }

    mutating func replace(_ old: OpenDocument, with new: OpenDocument) {
        for index in saving.indices where saving[index].document === old {
            saving[index].document = new
        }
    }

    mutating func next() -> DocumentSave? {
        guard !isSaving else {
            return nil
        }
        // A conflict has to be settled first, which the document's state already shows.
        saving.removeAll { entry in
            let document = entry.document
            return document.isClosed || document.step == .stopped
                || !document.state.conflicts.isEmpty || entry.tries == Self.triesAtMost
        }
        guard !saving.isEmpty, saving.allSatisfy(\.document.isSettled) else {
            return nil
        }
        for index in saving.indices {
            saving[index].tries += 1
        }
        isSaving = true
        return DocumentSave(documents: saving.map { VersionToSave($0.document.current) })
    }

    /// Whether the caller has to hear of the answer, because something was refused.
    mutating func answered(_ envelope: Envelope, sent: Int) throws -> Bool {
        isSaving = false
        let answered = Array(saving.prefix(sent))
        saving.removeFirst(answered.count)
        if envelope.isRefused {
            return true
        }
        let result = try envelope.answer(as: DocumentSaveResult.self)
        guard result.documents.count == answered.count else {
            throw SessionError.savedCountMismatch(sent: sent, answered: result.documents.count)
        }
        var refused = false
        for (saved, entry) in zip(result.documents, answered) {
            if let state = saved.state {
                entry.document.takeState(state)
            } else if saved.error?.code == .outOfDate, entry.tries < Self.triesAtMost {
                saving.append(entry)
            } else {
                entry.document.saveRefusal = saved.error
                refused = true
            }
        }
        return refused
    }
}
