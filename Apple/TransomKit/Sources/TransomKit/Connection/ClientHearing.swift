/// Passing on what the runner says without having been asked just then.
extension RunnerClient {
    /// What only a client on the runner's own computer hears.
    func passOnLocal(_ method: String?, _ params: JSONValue) throws {
        switch method {
        case "pairing/completed":
            report.yield(.paired(try params.decode(as: PairingCompleted.self)))
        case "open/requested":
            report.yield(.openRequested(try params.decode(as: OpenRequested.self)))
        default:
            break
        }
    }

    func passOnProjectChange(_ method: String?, _ params: JSONValue) throws {
        if let id = try params.decode(as: ProjectReference.self).id {
            let isCommit = method == "git/changed"
            report.yield(isCommit ? .lastCommitChanged(projectID: id) : .editorConfigChanged(projectID: id))
        }
    }
}
