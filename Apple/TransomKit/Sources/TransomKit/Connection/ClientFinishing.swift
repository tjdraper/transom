/// What's done to one document at a time, where whoever asks has to know how it went.
extension RunnerClient {
    /// Saves an open document, and returns once its file has the text.
    public func saveNow(_ save: DocumentToSave) async throws {
        var tries = 0
        while true {
            let document = try await readyToSave(save)
            if save.isAutomatic, document.state.file == "missing" {
                throw RunnerError(code: .outOfDate, message: "The file was deleted.")
            }
            let request = DocumentSave(
                documents: [VersionToSave(document.current, ifPresent: save.isAutomatic)]
            )
            tries += 1
            let result: DocumentSaveResult = try await self.request("documents/save", request)
            guard let saved = result.documents.first else {
                throw MalformedMessage()
            }
            if let state = saved.state {
                document.takeState(state)
                updateLinks()
                return
            }
            if let error = saved.error, error.code != .outOfDate || tries == Self.triesAtMost {
                throw error
            }
        }
    }

    /// Throws away a document's unsaved edits, which only a person decides.
    public func revert(_ link: DocumentLink) async throws {
        let document = try await settled(link)
        try document.revert()
        _ = try await settled(link)
        if let refusal = document.refusal.take() {
            // Whoever asked shows it, so the document has nothing wrong with it.
            updateLinks()
            throw refusal
        }
    }
}
