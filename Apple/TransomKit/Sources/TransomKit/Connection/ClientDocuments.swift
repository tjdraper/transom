/// Opening, editing, and saving documents through a client.
extension RunnerClient {
    /// Follows a file. Its text comes through the link, now or once there's a connection.
    ///
    /// A file with more bytes than `largest` is refused, if there's a limit, and its size is in the refusal.
    public func open(_ path: String, largest: Int? = nil) -> DocumentLink {
        takeTyped()
        let document = session.open(path, largest: largest)
        followers.removeAll { follower in
            if follower.document === document {
                follower.link.finish()
                return true
            }
            return false
        }
        let link = DocumentLink(path: path) { [weak self] in
            Task { await self?.pump() }
        }
        document.screen = link
        followers.append(Follower(document: document, link: link))
        if document.isReady {
            _ = link.show(.start(document.text))
            _ = link.show(.finish)
        }
        pump()
        return link
    }

    /// Stops following a file. Anything typed in it still reaches the runner.
    public func close(_ link: DocumentLink) {
        takeTyped()
        guard let index = followers.firstIndex(where: { $0.link === link }) else {
            return
        }
        let follower = followers.remove(at: index)
        follower.document.screen = nil
        follower.document.close()
        link.finish()
        pump()
    }

    /// Tries again to open a file that was refused.
    public func openAgain(_ link: DocumentLink, largest: Int? = nil) {
        takeTyped()
        if let document = document(of: link) {
            _ = session.open(document.path, largest: largest)
        }
        pump()
    }

    /// Saves open documents once what's typed in them has been answered. One that's refused says why
    /// in its status.
    public func save(_ saves: [DocumentToSave]) {
        takeTyped()
        session.save(saves.compactMap { save in document(of: save.link).map { ($0, save.encoding) } })
        pump()
    }

    /// Every file with unsaved edits, whether the runner has them all yet or not.
    public func unsavedPaths() async throws -> Set<String> {
        takeTyped()
        let waiting = session.documents.filter(\.hasUnanswered).map(\.path)
        let listed: DocumentList = try await request("documents/listUnsaved", ProjectReference(id: nil))
        return Set(waiting + listed.documents.map(\.path))
    }

    /// The files with unsaved edits that are in no project, and every scratch file.
    public func looseUnsaved() async throws -> [UnsavedDocument] {
        let listed: DocumentList = try await request("documents/listUnsaved", ProjectReference(id: nil))
        return listed.documents
    }

    /// Saves a project's unsaved files, or those in none, apart from those `links` follow, and gives those that were
    /// refused.
    public func saveOthers(
        inProject projectID: String?, except links: [DocumentLink]
    ) async throws -> [(path: String, error: RunnerError)] {
        // As the spec has it, for a file that changed on disk just before.
        let triesAtMost = 4
        let open = Set(links.compactMap { document(of: $0)?.documentID })
        var refused: [(path: String, error: RunnerError)] = []
        for _ in 0 ..< triesAtMost {
            let listed: DocumentList = try await request("documents/listUnsaved", ProjectReference(id: projectID))
            let retried = Set(refused.map(\.path))
            let unsaved = listed.documents.filter {
                // A scratch file has nowhere to be saved.
                !$0.isScratch && !open.contains($0.id) && (retried.isEmpty || retried.contains($0.path))
            }
            guard !unsaved.isEmpty else {
                return []
            }
            let versions = unsaved.map { VersionToSave(DocumentVersion(documentID: $0.id, version: $0.version)) }
            let saved: DocumentSaveResult = try await request("documents/save", DocumentSave(documents: versions))
            refused = zip(unsaved, saved.documents).compactMap { document, outcome in
                outcome.error.map { (document.path, $0) }
            }
            guard refused.contains(where: { $0.error.code == .outOfDate }) else {
                return refused
            }
        }
        return refused
    }

    /// Changes the encoding a file is saved in, or reads it again as that one.
    public func setEncoding(_ encoding: String, reread: Bool, of link: DocumentLink) throws {
        takeTyped()
        guard session.isReady else {
            throw NotConnected()
        }
        try document(of: link)?.setEncoding(encoding, reread: reread)
        pump()
    }

    func takeTyped() {
        for follower in followers {
            if let line = follower.link.takeWanted() {
                follower.document.want(line: line)
            }
            let changes = follower.link.takeTyped()
            if !changes.isEmpty {
                do {
                    try follower.document.type(changes)
                } catch {
                    // The link never lets anything be typed before the text is all here, so this means a
                    // mistake in the app, and going on would lose what's typed from now on.
                    preconditionFailure("An edit didn't fit its text")
                }
            }
        }
    }

    func updateLinks() {
        followers.removeAll { follower in
            follower.link.update(status(of: follower.document))
            return follower.document.sameAs != nil
        }
    }

    func document(of link: DocumentLink) -> OpenDocument? {
        followers.first { $0.link === link }?.document
    }

    private func status(of document: OpenDocument) -> DocumentStatus {
        var status = DocumentStatus(path: document.path)
        status.state = document.state
        status.refusal = document.refusal
        status.saveRefusal = document.saveRefusal
        status.isWaiting = document.hasUnanswered
        status.progress = document.progress
        if let same = document.sameAs {
            status.sameAs = followers.first { $0.document === same }?.link
        }
        return status
    }
}

/// An open document, and the encoding to save it in when its file should have another one.
public struct DocumentToSave: Sendable {
    public let link: DocumentLink
    public let encoding: String?
    /// Whether nobody asked for it, so that a deleted file isn't made again. Only `saveNow` goes by it.
    public let isAutomatic: Bool

    public init(_ link: DocumentLink, encoding: String? = nil, isAutomatic: Bool = false) {
        self.link = link
        self.encoding = encoding
        self.isAutomatic = isAutomatic
    }
}

struct DocumentList: Codable {
    let documents: [UnsavedDocument]
}
