/// Saving a document as another file.
extension RunnerClient {
    /// Someone waiting for everything typed in a document to be answered.
    struct Settling {
        let document: OpenDocument
        let continuation: CheckedContinuation<Void, Never>
    }

    // The first try, and again three times after it had changed, as for a save (§10 of the spec).
    static let triesAtMost = 1 + 3

    /// Writes an open document to another path, once what's typed in it has been answered. The document is
    /// that file's from then on, which its link hears of. `replacing` is the revision of the file there, when
    /// a person chose to replace it.
    public func save(_ save: DocumentToSave, as path: String, replacing revision: String? = nil) async throws {
        var tries = 0
        while true {
            let document = try await readyToSave(save)
            let request = DocumentSaveAs(
                documentID: document.current.documentID, version: document.current.version, path: path,
                replace: revision
            )
            tries += 1
            do {
                let _: Nothing = try await self.request("document/saveAs", request)
                return
            } catch let error as RunnerError where error.code == .outOfDate && tries < Self.triesAtMost {
                // When that's still the document's version, it's the file to replace that has changed.
                let isSame = document.isSettled && document.current.version == request.version
                if isSame, revision != nil {
                    throw error
                }
            }
        }
    }

    /// The document, once everything typed in it has been answered, and it's in the encoding to save it in.
    func readyToSave(_ save: DocumentToSave) async throws -> OpenDocument {
        while true {
            let document = try await settled(save.link)
            if let encoding = save.encoding, encoding != document.state.encoding {
                try document.setEncoding(encoding, reread: false)
                continue
            }
            guard document.state.conflicts.isEmpty else {
                throw RunnerError(code: .hasConflicts, message: "A conflict has to be settled first.")
            }
            return document
        }
    }

    func settled(_ link: DocumentLink) async throws -> OpenDocument {
        pump()
        guard let document = document(of: link), session.isReady else {
            throw NotConnected()
        }
        if !document.isSettled, !document.cannotSettle {
            await withCheckedContinuation { continuation in
                settling.append(Settling(document: document, continuation: continuation))
            }
        }
        guard document.isSettled else {
            throw document.refusal ?? NotConnected()
        }
        return document
    }

    func resumeSettled() {
        let done = settling.filter { $0.document.isSettled || $0.document.cannotSettle }
        settling.removeAll { $0.document.isSettled || $0.document.cannotSettle }
        for waiting in done {
            waiting.continuation.resume()
        }
    }

    func stopSettling() {
        let left = settling
        settling = []
        for waiting in left {
            waiting.continuation.resume()
        }
    }
}

private extension OpenDocument {
    var cannotSettle: Bool {
        isClosed || step == .stopped
    }
}
