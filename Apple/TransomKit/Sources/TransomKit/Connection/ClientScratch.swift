/// Scratch files, which are in no file until they're saved as one.
extension RunnerClient {
    /// Makes an empty one, and gives the path to open it at.
    public func makeScratch() async throws -> String {
        let made: PathReference = try await request("documents/makeScratch", Nothing())
        return made.path
    }

    /// Closes a scratch file, and throws it away as it is here. Only a person decides that.
    public func deleteScratch(_ link: DocumentLink) async throws {
        let current = try await settled(link).current
        close(link)
        do {
            let _: Nothing = try await request("documents/deleteScratch", current)
        } catch let error as RunnerError where error.code == .notFound {
            // An empty one goes away as it's closed.
        }
    }
}
