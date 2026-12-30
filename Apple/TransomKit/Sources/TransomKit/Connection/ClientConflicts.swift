/// The conflicts to settle next: all of those with one other side, apart from any that cover the same lines
/// as another. Those from the file come first. Settling them brings up the rest.
public struct ConflictsToSettle: Equatable, Sendable {
    public let from: Source
    /// In order, and never overlapping.
    public let conflicts: [Conflict]

    /// Nil when there are none.
    public init?(in all: [Conflict]) {
        guard let first = all.first(where: { $0.from.kind == "file" }) ?? all.first else {
            return nil
        }
        from = first.from
        var end: ByteOffset = 0
        var chosen: [Conflict] = []
        let inOrder = all.filter { $0.from == first.from }.sorted { ($0.start, $0.end) < ($1.start, $1.end) }
        for conflict in inOrder where conflict.start >= end {
            chosen.append(conflict)
            end = conflict.end
        }
        conflicts = chosen
    }

    public var ids: [String] {
        conflicts.map(\.conflictID)
    }

    /// Whether every other text has arrived.
    public var isComplete: Bool {
        conflicts.allSatisfy { $0.other.text != nil }
    }
}

/// A document's conflicts, with the text that their positions count in.
public struct ConflictedText: Equatable, Sendable {
    public let text: DocumentText
    /// Nil when there's nothing to settle any more.
    public let conflicts: ConflictsToSettle?
}

/// Settling the conflicts of an open document.
extension RunnerClient {
    /// The text and its conflicts, once everything typed has been answered.
    public func conflicts(of link: DocumentLink) async throws -> ConflictedText {
        let document = try await settled(link)
        return ConflictedText(text: document.text, conflicts: ConflictsToSettle(in: document.state.conflicts))
    }

    /// Settles conflicts with the changes a person chose while looking at `text`. It's refused as out of date
    /// when the text or any of the conflicts is another one by now.
    public func settle(
        _ conflictIDs: [String], in link: DocumentLink, with changes: [Change] = [], madeTo text: DocumentText? = nil
    ) async throws {
        let document = try await settled(link)
        guard document.has(conflictIDs), text == nil || document.text == text else {
            throw RunnerError(code: .outOfDate, message: "The file has changed again.")
        }
        try await resolve(conflictIDs, changes, in: document, of: link)
    }

    /// Settles conflicts by taking the other side's lines.
    public func useOther(_ conflictIDs: [String], in link: DocumentLink) async throws {
        let document = try await settled(link)
        guard document.has(conflictIDs) else {
            throw RunnerError(code: .outOfDate, message: "The file has changed again.")
        }
        let changes = try document.state.conflicts.filter { conflictIDs.contains($0.conflictID) }.map { conflict in
            guard let other = conflict.other.text else {
                throw DocumentNotReady()
            }
            return Change(start: conflict.start, end: conflict.end, text: other)
        }
        let inOrder = changes.sorted { ($0.start, $0.end) < ($1.start, $1.end) }
        try await resolve(conflictIDs, inOrder, in: document, of: link)
    }

    private func resolve(
        _ conflictIDs: [String], _ changes: [Change], in document: OpenDocument, of link: DocumentLink
    ) async throws {
        try document.resolve(conflictIDs, changes: changes)
        _ = try await settled(link)
        if let refusal = document.refusal.take() {
            // Whoever asked shows it, so the document has nothing wrong with it.
            updateLinks()
            throw refusal
        }
    }
}

private extension OpenDocument {
    func has(_ conflictIDs: [String]) -> Bool {
        Set(conflictIDs).isSubset(of: state.conflicts.map(\.conflictID))
    }
}
