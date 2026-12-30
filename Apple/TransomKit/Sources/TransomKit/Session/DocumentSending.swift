import TransomCore

extension OpenDocument {
    private static let pieceSize = ByteOffset(1 << 20)

    /// The next request for this document, if one is due.
    func next(canClose: Bool) throws -> DueRequest? {
        switch step {
        case .open: try nextOpen()
        case .upload: try nextUpload()
        case .follow: try nextWhileFollowing(canClose: canClose)
        case .stopped: closeWhileStopped()
        case .opening: nil
        }
    }

    // The runner isn't following a stopped document, so there's nothing to ask of it.
    private func closeWhileStopped() -> DueRequest? {
        isClosed = isClosing && !hasUnanswered
        return nil
    }

    private func nextWhileFollowing(canClose: Bool) throws -> DueRequest? {
        let isLeft = isClosing && canClose && !hasUnanswered
        if !isLeft {
            for text in [reading, unread.first] {
                if let text, let piece = text.next() {
                    return try read(piece, of: text)
                }
            }
        }
        if let edit = try nextEdit() {
            return edit
        }
        if let chosen = choice {
            choice = nil
            return try DueRequest(chosen.method, chosen.params, .choice)
        }
        if isLeft {
            isClosing = false
            isLeaving = true
            return try DueRequest("document/close", DocumentReference(documentID: followedID), .close)
        }
        return nil
    }

    private func nextEdit() throws -> DueRequest? {
        if waiting == nil, isLoaded, reading == nil, !typed.isEmpty || (isBehind && !isScreenAhead) {
            let (first, rest) = ChangeSplitting.split(typed, limit: ChangeSplitting.editWeightLimit)
            waiting = WaitingEdit(editID: newID(), changes: first)
            typed = rest
        }
        guard let waiting, !isSent else {
            return nil
        }
        isSent = true
        let edit = DocumentEdit(
            documentID: shared.documentID, version: shared.version,
            editID: waiting.editID, changes: waiting.changes
        )
        return try DueRequest("document/edit", edit, .edit)
    }

    private func nextOpen() throws -> DueRequest {
        step = .opening
        var have: HeldText?
        if isLoaded {
            if missingText == nil, sharedHash == nil {
                sharedHash = shared.text.hash()
            }
            have = HeldText(
                documentID: shared.documentID, version: shared.version, hash: sharedHash, size: missingText
            )
        }
        let request = DocumentOpenRequest(path: path, have: have, largest: isLoaded ? nil : largest)
        return try DueRequest("document/open", request, .open)
    }

    private func nextUpload() throws -> DueRequest? {
        guard var upload, !upload.isAsked else {
            return nil
        }
        upload.isAsked = true
        let start = upload.offset
        let end = shared.text.boundary(min(start + Self.pieceSize, shared.text.end))
        var params = DocumentUpload(
            documentID: upload.documentID, uploadID: upload.uploadID,
            text: shared.text.string(from: start, to: end)
        )
        upload.offset = end
        self.upload = upload
        if end == shared.text.end {
            params.done = true
            if upload.keep {
                params.keep = true
                params.unsaved = shared.state.unsaved ? true : nil
                params.conflicts = shared.state.conflicts.isEmpty ? nil : shared.state.conflicts
            }
        }
        return try DueRequest("document/upload", params, .upload)
    }

    private func read(_ piece: transom.TextPiece, of text: ArrivingText) throws -> DueRequest {
        let params = DocumentReadRequest(
            documentID: followedID, version: text.version, conflictID: text.conflictID,
            offset: piece.isByLine ? nil : ByteOffset(Int(piece.start.value)),
            line: piece.isByLine ? piece.line.value : nil,
            length: ByteOffset(Int(piece.length))
        )
        return try DueRequest("document/read", params, .read(text, piece))
    }
}
