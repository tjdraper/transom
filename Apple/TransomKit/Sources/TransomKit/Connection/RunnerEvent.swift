/// Something a runner said, or how the connection to it stands.
public enum RunnerEvent: Equatable, Sendable {
    case state(ConnectionState)
    case projects([Project])
    case foldersChanged([String])
    case editorConfigChanged(projectID: String)
    /// The last commit of a repository in the project may be a different one.
    case lastCommitChanged(projectID: String)
    /// What differs from the last commit in followed folders, in place of what was said of each before.
    case marked([MarkedFolder])
    case unsaved(UnsavedDocuments)
    /// A device paired in the window that this connection opened.
    case paired(PairingCompleted)
    /// The command wants a file shown. The first app to take it does.
    case openRequested(OpenRequested)
    /// Whether this computer's disk takes the edits the runner hasn't answered.
    case keepingEdits(Bool)
}

public enum ConnectionState: Equatable, Sendable {
    case connecting
    case connected(RunnerInfo)
    case offline
    /// It can be reached, but trying again wouldn't help until a person does something.
    case refused(ConnectionRefusal)
}

public enum ConnectionRefusal: Equatable, Sendable {
    case wrongKey
    case notPaired
    case updateApp
    case updateRunner
}

/// Returned for a request made while there's no connection, or whose connection was lost.
public struct NotConnected: Error, Equatable, Sendable {
    public init() {}
}

extension ConnectionState {
    var isRefused: Bool {
        if case .refused = self {
            return true
        }
        return false
    }
}
