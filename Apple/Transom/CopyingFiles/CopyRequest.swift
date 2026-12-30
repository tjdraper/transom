#if os(macOS)
import Foundation

/// One thing to copy, and where to.
nonisolated struct CopyRequest: Equatable, Sendable {
    let source: String
    let folder: String
    let name: String
    /// Whether a person has already said that what's there can be replaced, as in a save panel.
    var replaces = false
}

/// Something is where a copy is to go.
nonisolated struct CopyConflict: Equatable, Sendable {
    let name: String
    let folder: String
    /// Whether what's there has unsaved edits, and so can't be replaced.
    let hasUnsavedEdits: Bool
    /// Whether replacing it would delete it for good.
    let isPermanent: Bool
    let canReplace: Bool
    /// How many are still to be copied after it.
    let others: Int
}

nonisolated enum CopyAnswer: Sendable {
    case replace, keepBoth, skip
}

nonisolated struct CopyDecision: Sendable {
    let answer: CopyAnswer
    let isForAll: Bool
}

nonisolated struct CopyProgress: Equatable, Sendable {
    var files = 0
    var filesInAll = 0
    var bytes = 0
    var bytesInAll = 0
    /// Whether what there is to copy is still being looked at.
    var isPreparing = true
}

nonisolated struct CopyFailure: Sendable {
    let path: String
    let error: any Error
}

nonisolated struct CopyOutcome: Sendable {
    /// Where each thing that was asked for is now, without those that didn't make it.
    var placed: [String] = []
    var failures: [CopyFailure] = []
    var wasCancelled = false
    var canBeUndone = false
}
#endif
