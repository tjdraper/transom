import CryptoKit
import Foundation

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
        if let reading, !reading.isAsked {
            return try nextPiece(of: reading)
        }
        if let first = unread.first, !first.isAsked {
            return try nextPiece(of: first)
        }
        if let edit = try nextEdit() {
            return edit
        }
        if let chosen = choice {
            choice = nil
            return try DueRequest(chosen.method, chosen.params, .choice)
        }
        if isClosing, canClose, !hasUnanswered {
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
            let hash = Data(SHA256.hash(data: Data(shared.text.utf8))).base64EncodedString()
            have = HeldText(documentID: shared.documentID, version: shared.version, hash: hash)
        }
        return try DueRequest("document/open", DocumentOpenRequest(path: path, have: have), .open)
    }

    private func nextUpload() throws -> DueRequest? {
        guard var upload, !upload.isAsked else {
            return nil
        }
        upload.isAsked = true
        let start = upload.offset
        let end = pieceEnd(of: shared.text, from: start)
        let bytes = shared.text.utf8
        let lower = bytes.index(bytes.startIndex, offsetBy: start.bytes)
        let upper = bytes.index(lower, offsetBy: (end - start).bytes)
        var params = DocumentUpload(
            documentID: upload.documentID, uploadID: upload.uploadID,
            text: String(Substring(bytes[lower ..< upper]))
        )
        upload.offset = end
        self.upload = upload
        if end == ByteOffset(endOf: shared.text) {
            params.done = true
            if upload.keep {
                params.keep = true
                params.unsaved = shared.state.unsaved ? true : nil
                params.conflicts = shared.state.conflicts.isEmpty ? nil : shared.state.conflicts
            }
        }
        return try DueRequest("document/upload", params, .upload)
    }

    private func pieceEnd(of text: String, from start: ByteOffset) -> ByteOffset {
        let bytes = text.utf8
        var end = min(start + Self.pieceSize, ByteOffset(endOf: text)).bytes
        var index = bytes.index(bytes.startIndex, offsetBy: end)
        while index < bytes.endIndex, UTF8.isContinuation(bytes[index]) {
            bytes.formIndex(before: &index)
            end -= 1
        }
        return ByteOffset(end)
    }

    private func nextPiece(of piece: ArrivingText) throws -> DueRequest {
        piece.isAsked = true
        let params = DocumentReadRequest(
            documentID: followedID, version: piece.version, conflictID: piece.conflictID,
            offset: ByteOffset(endOf: piece.text), length: Self.pieceSize
        )
        return try DueRequest("document/read", params, .read(piece))
    }
}
