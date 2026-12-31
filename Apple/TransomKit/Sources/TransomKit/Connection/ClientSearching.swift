public enum TextSearchStep: Equatable, Sendable {
    case found([FoundText])
    /// Always the last.
    case finished(TextSearchResult)
}

/// Finding text in a project's files.
extension RunnerClient {
    /// Gives the matches as they're found. The search stops when nobody is going through them any more.
    public nonisolated func search(_ search: TextSearch) -> AsyncThrowingStream<TextSearchStep, any Error> {
        let (steps, giving) = AsyncThrowingStream<TextSearchStep, any Error>.makeStream()
        let asking = Task { await self.ask(search, giving) }
        giving.onTermination = { _ in asking.cancel() }
        return steps
    }

    private func ask(
        _ search: TextSearch, _ giving: AsyncThrowingStream<TextSearchStep, any Error>.Continuation
    ) async {
        do {
            let result = try await answer(to: "search/text", search) { self.searches[$0] = giving }
            giving.yield(.finished(try result.decode(as: TextSearchResult.self)))
            giving.finish()
        } catch {
            giving.finish(throwing: error)
        }
    }

    func passOnFound(_ params: JSONValue) throws {
        let found = try params.decode(as: SearchFound.self)
        searches[found.id]?.yield(.found(found.files))
    }
}
