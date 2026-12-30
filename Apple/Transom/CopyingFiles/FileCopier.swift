#if os(macOS)
import Foundation
import TransomKit

/// Copies files and folders from one place to another, whichever computers those are on. Each file is put in
/// place only once all of it is there, and what's in the way is asked about.
actor FileCopier {
    /// One of the things that were asked for.
    private struct Top {
        let request: CopyRequest
        var placement: Placement
        var keepsBoth = false
        /// Where it is, once it's there.
        var path: String?
    }

    private struct SourceChanged: Error {}
    private struct Skipped: Error {}

    // For a file that keeps being written to, such as a log.
    private static let attempts = 5
    static let atOnce = 8

    private let source: any CopyEnd
    private let destination: any CopyEnd
    private let groupID: String?
    private let pieceSize: Int
    private let ask: @Sendable (CopyConflict) async -> CopyDecision
    private let report: @Sendable (CopyProgress) -> Void

    private var tops: [Top] = []
    private var levels: [[CopyNode]] = []
    /// The folders that couldn't be made, whose contents have nowhere to go.
    private var missing: Set<String> = []
    private var answerForAll: CopyAnswer?
    private var isLost = false
    /// How much of each file has been written.
    private var written: [String: Int] = [:]
    private var outcome = CopyOutcome()
    private var progress = CopyProgress() {
        didSet { report(progress) }
    }

    /// `ask` decides about each thing that's in the way.
    init(
        from source: any CopyEnd, to destination: any CopyEnd, groupID: String? = nil,
        pieceSize: Int = RunnerClient.largestPiece,
        ask: @escaping @Sendable (CopyConflict) async -> CopyDecision,
        report: @escaping @Sendable (CopyProgress) -> Void
    ) {
        self.source = source
        self.destination = destination
        self.groupID = groupID
        self.pieceSize = pieceSize
        self.ask = ask
        self.report = report
    }

    /// Copies what it can. Cancelling the task it runs in leaves what's already in place.
    func run(_ requests: [CopyRequest]) async -> CopyOutcome {
        tops = requests.map { Top(request: $0, placement: Placement(groupID: groupID)) }
        await look(isWhole: true)
        await decideAll()
        progress.isPreparing = false
        for level in levels {
            await each(of: level.filter { $0.details.kind == "folder" }) { await $0.makeFolder($1) }
        }
        await each(of: levels.joined().filter { $0.details.kind != "folder" }) { await $0.copy($1) }
        return finished()
    }

    /// Copies things on one runner's own disk, where nothing has to be sent.
    func runOnOneDisk(_ requests: [CopyRequest]) async -> CopyOutcome {
        tops = requests.map { Top(request: $0, placement: Placement(groupID: groupID)) }
        await look(isWhole: false)
        await decideAll()
        progress.isPreparing = false
        for node in levels.first ?? [] where !Task.isCancelled {
            await attempt(node) {
                try await place(node) { try await destination.duplicate(node.source, to: $0, $1) }
            }
            progress.files += 1
        }
        return finished()
    }

    private func look(isWhole: Bool) async {
        let survey = CopySurvey(source: source)
        let found = await isWhole ? survey.everything(in: tops.map(\.request)) : survey.outermost(tops.map(\.request))
        levels = found.levels
        outcome.failures += found.failures
        for node in levels.joined() where node.details.kind != "folder" || !isWhole {
            progress.filesInAll += 1
            progress.bytesInAll += node.details.size ?? 0
        }
    }

    private func finished() -> CopyOutcome {
        outcome.placed = tops.compactMap(\.path)
        outcome.wasCancelled = Task.isCancelled
        outcome.canBeUndone = groupID != nil && tops.contains { $0.path != nil && !$0.placement.permanently }
        return outcome
    }

    private func each(
        of nodes: some Sequence<CopyNode>, _ work: @escaping @Sendable (FileCopier, CopyNode) async -> Void
    ) async {
        await withTaskGroup(of: Void.self) { group in
            var running = 0
            for node in nodes {
                if Task.isCancelled {
                    break
                }
                if running == Self.atOnce {
                    await group.next()
                    running -= 1
                }
                group.addTask { await work(self, node) }
                running += 1
            }
        }
    }

    // MARK: What's in the way

    private func decideAll() async {
        for node in levels.first ?? [] where !Task.isCancelled {
            do {
                try await decide(about: node)
            } catch {
                leaveOut(node, error)
            }
        }
    }

    /// Works out how something is placed, now that something may be there. Throws when it isn't to be.
    private func decide(about node: CopyNode) async throws {
        let request = tops[node.top].request
        let path = request.folder.appendingPathComponent(request.name)
        var holdsSource = false
        if source.computer == destination.computer {
            let from = source.resolved(request.source), folder = destination.resolved(request.folder)
            if node.details.kind == "folder", folder == from || folder.isInside(from) {
                throw RunnerError(
                    code: .invalidParams, message: String(localized: "A folder can’t be copied into itself.")
                )
            }
            let target = folder.appendingPathComponent(request.name)
            if target == from {
                tops[node.top].keepsBoth = true
                return
            }
            holdsSource = from.isInside(target)
        }
        let there: FileDetails
        do {
            there = try await destination.look(at: path)
        } catch let error as RunnerError where error.code == .notFound {
            tops[node.top].placement = Placement(groupID: groupID)
            return
        }
        try await take(there, for: node, holdsSource: holdsSource)
    }

    private func take(_ there: FileDetails, for node: CopyNode, holdsSource: Bool) async throws {
        let request = tops[node.top].request
        let isPermanent = !destination.hasTrash
        // A copy of a folder that stops halfway would leave neither, if the old one were gone for good.
        let losesFolder = isPermanent && (there.kind == "folder" || node.details.kind == "folder")
        let canReplace = there.unsaved != true && !holdsSource && !losesFolder
        let answer: CopyAnswer
        if request.replaces, canReplace {
            answer = .replace
        } else if let known = answerForAll, known != .replace || canReplace {
            answer = known
        } else {
            let decision = await ask(CopyConflict(
                name: request.name, folder: request.folder, hasUnsavedEdits: there.unsaved == true,
                isPermanent: isPermanent, canReplace: canReplace,
                others: (levels.first ?? []).count { $0.top > node.top }
            ))
            answer = decision.answer
            answerForAll = decision.isForAll ? answer : answerForAll
        }
        switch answer {
        case .replace where canReplace:
            tops[node.top].placement = Placement(replace: there.revision, permanently: isPermanent, groupID: groupID)
        case .keepBoth:
            tops[node.top].keepsBoth = true
            tops[node.top].placement = Placement(groupID: groupID)
        case .skip, .replace:
            throw Skipped()
        }
    }
}

// MARK: - Copying

extension FileCopier {
    private func makeFolder(_ node: CopyNode) async {
        await attempt(node) {
            try await place(node) { try await destination.makeFolder(at: $0, $1) }
        }
    }

    private func copy(_ node: CopyNode) async {
        await attempt(node) {
            if node.details.kind == "link" {
                let target = node.details.target ?? ""
                try await place(node) { try await destination.makeLink(at: $0, to: target, $1) }
            } else {
                try await copyFile(node)
            }
        }
        progress.files += 1
        // One that's left out is as done as it's going to be.
        progress.bytes += (node.details.size ?? 0) - (written.removeValue(forKey: node.source) ?? 0)
    }

    private func copyFile(_ node: CopyNode) async throws {
        let folder = folder(of: node)
        let copyID = UUID().uuidString
        var details = node.details
        for _ in 0 ..< Self.attempts {
            do {
                try await send(details, from: node.source, as: copyID, to: folder)
                let sent = details
                try await place(node) { try await destination.put(copyID, at: $0, as: sent, $1) }
                return
            } catch is SourceChanged {
                // Its bytes are of two versions now, so it starts over with the newer one.
                let newer = try await source.look(at: node.source)
                guard newer.kind == "file" else {
                    break
                }
                progress.bytes -= written.removeValue(forKey: node.source) ?? 0
                details = newer
            }
        }
        throw RunnerError(code: .outOfDate, message: String(localized: "It kept changing while it was copied."))
    }

    private func send(_ details: FileDetails, from path: String, as copyID: String, to folder: String) async throws {
        let size = details.size ?? 0, revision = details.revision ?? ""
        var offset = 0
        var piece = try await read(path, from: 0, of: size, revision)
        while true {
            try Task.checkCancellation()
            let start = offset, end = offset + piece.count
            // The next is read while this one is written.
            async let following = read(path, from: end, of: size, revision)
            try await destination.write(piece, of: copyID, in: folder, at: start)
            progress.bytes += piece.count
            written[path, default: 0] += piece.count
            offset = end
            if offset == size {
                return
            }
            piece = try await following
        }
    }

    private func read(_ path: String, from offset: Int, of size: Int, _ revision: String) async throws -> Data {
        guard offset < size else {
            return Data()
        }
        do {
            let length = min(pieceSize, size - offset)
            let piece = try await source.read(path, from: offset, length: length, revision: revision)
            guard piece.count == length else {
                throw SourceChanged()
            }
            return piece
        } catch let error as RunnerError where error.code == .outOfDate {
            throw SourceChanged()
        }
    }

    /// Puts something where it goes. What was asked for can have something in its way by now, which is
    /// asked about once more. What's in a new folder never replaces anything.
    private func place(_ node: CopyNode, _ put: (String, Placement) async throws -> Void) async throws {
        guard node.relative.isEmpty else {
            let name = node.relative.lastPathComponent
            try await put(folder(of: node).appendingPathComponent(name), Placement(groupID: groupID))
            return
        }
        let request = tops[node.top].request
        var number = 1
        for _ in 0 ..< CopyName.numbers {
            let top = tops[node.top]
            let name = top.keepsBoth ? CopyName.name(for: request.name, number: number) : request.name
            let path = request.folder.appendingPathComponent(name)
            do {
                try await put(path, top.placement)
                tops[node.top].path = path
                return
            } catch let error as RunnerError where error.code == .alreadyExists && top.keepsBoth {
                number += 1
            } catch let error as RunnerError where error.code == .alreadyExists || error.code == .outOfDate {
                try await decide(about: node)
                let decided = tops[node.top]
                if error.code == .alreadyExists, decided.placement.replace == nil, !decided.keepsBoth {
                    // Nothing is there but the unsaved edits of a file that's gone.
                    throw RunnerError(
                        code: .hasUnsavedEdits, message: String(localized: "A missing file there has unsaved edits.")
                    )
                }
            }
        }
        throw CopyName.allTaken
    }
}

// MARK: - What didn't make it

extension FileCopier {
    private func attempt(_ node: CopyNode, _ work: () async throws -> Void) async {
        let parent = node.source.parentPath
        if !node.relative.isEmpty, missing.contains(parent) {
            missing.insert(node.source)
            return
        }
        if node.relative.isEmpty, missing.contains(node.source) {
            return
        }
        do {
            try Task.checkCancellation()
            if isLost {
                throw NotConnected()
            }
            try await work()
        } catch {
            leaveOut(node, error)
        }
    }

    private func leaveOut(_ node: CopyNode, _ error: any Error) {
        // A listing can name a link the same as a folder, whose own contents are still to be copied.
        if node.relative.isEmpty || node.details.kind == "folder" {
            missing.insert(node.source)
        }
        isLost = isLost || error is NotConnected
        if !(error is Skipped), !Task.isCancelled {
            fail(node.shown(in: tops.map(\.request)), error)
        }
    }

    private func fail(_ path: String, _ error: any Error) {
        outcome.failures.append(CopyFailure(path: path, error: error))
    }

    /// Where something goes, once the thing it's in has its place.
    private func folder(of node: CopyNode) -> String {
        let top = tops[node.top]
        guard !node.relative.isEmpty, let path = top.path else {
            return top.request.folder
        }
        let inside = node.relative.split(separator: "/").dropLast()
        return inside.reduce(path) { $0.appendingPathComponent(String($1)) }
    }
}
#endif
