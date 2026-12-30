#if os(macOS)
import AppKit
import Observation
import os
import TransomKit

/// Where files are copied from or to.
enum CopyPlace: Equatable {
    /// This Mac's own disk, as the app reaches it.
    case thisMac
    /// Through a runner, which can be this Mac's.
    case runner(Runner)

    static func == (first: CopyPlace, second: CopyPlace) -> Bool {
        switch (first, second) {
        case (.thisMac, .thisMac): true
        case let (.runner(first), .runner(second)): first === second
        default: false
        }
    }

    /// Opens what's needed to copy, which has to be finished with.
    fileprivate func open() async throws -> any CopyEnd {
        switch self {
        case .thisMac:
            return MacFiles()
        case let .runner(runner):
            let client = try await runner.client.connectForCopying()
            return RunnerFiles(computer: runner.id, hasTrash: runner.setup?.hasTrash ?? false, client: client)
        }
    }
}

@Observable
private final class RunningCopy {
    @ObservationIgnored var task: Task<CopyOutcome, Never>?
    var progress = CopyProgress()
    var isSlow = false
}

/// The copying that's going on for a project, into it or out of it.
@Observable
final class FileCopies {
    private static let logger = Logger(subsystem: "transom.app", category: "copying")
    /// Files that are dragged out can come as many copies of one file each.
    private static let atOnce = 3
    private static let moment = Duration.milliseconds(500)

    private var copies: [ObjectIdentifier: RunningCopy] = [:]
    @ObservationIgnored private var failures: [CopyFailure] = []
    @ObservationIgnored private let turns = Turns(atOnce)

    var isCopying: Bool {
        !copies.isEmpty
    }

    /// How far all of it is together, once any has taken more than a moment.
    var progress: CopyProgress? {
        guard copies.values.contains(where: \.isSlow) else {
            return nil
        }
        var sum = CopyProgress(isPreparing: false)
        for copy in copies.values {
            sum.files += copy.progress.files
            sum.filesInAll += copy.progress.filesInAll
            sum.bytes += copy.progress.bytes
            sum.bytesInAll += copy.progress.bytesInAll
            sum.isPreparing = sum.isPreparing || copy.progress.isPreparing
        }
        return sum
    }

    func stop() {
        for copy in copies.values {
            copy.task?.cancel()
        }
    }

    /// Stops, and waits until nothing half-written is left on this Mac.
    func stopped() async {
        stop()
        for copy in copies.values {
            _ = await copy.task?.value
        }
    }

    /// Copies files, and says over `window` what's in the way and what didn't make it.
    @discardableResult
    func copy(
        _ requests: [CopyRequest], from source: CopyPlace, to destination: CopyPlace, groupID: String? = nil,
        over window: NSWindow?
    ) async -> CopyOutcome {
        let copy = RunningCopy()
        copies[ObjectIdentifier(copy)] = copy
        let (reports, report) = AsyncStream.makeStream(of: CopyProgress.self, bufferingPolicy: .bufferingNewest(1))
        let ask: @Sendable (CopyConflict) async -> CopyDecision = { [weak window] conflict in
            await CopyQuestion.ask(about: conflict, over: window)
        }
        let task = Task { [turns] in
            await turns.take { @concurrent in
                await Self.run(requests, from: source, to: destination) { source, destination in
                    FileCopier(from: source, to: destination, groupID: groupID, ask: ask) { report.yield($0) }
                }
            }
        }
        copy.task = task
        let showing = Task {
            for await progress in reports {
                copy.progress = progress
                // Often enough to see it move.
                try? await Task.sleep(for: .milliseconds(100))
            }
        }
        let slowness = Task {
            try? await Task.sleep(for: Self.moment)
            copy.isSlow = !Task.isCancelled
        }
        let outcome = await task.value
        report.finish()
        showing.cancel()
        slowness.cancel()
        copies[ObjectIdentifier(copy)] = nil
        Self.logger.info("""
        copied files: \(outcome.placed.count, privacy: .public) placed, \
        \(outcome.failures.count, privacy: .public) failed, stopped: \(outcome.wasCancelled, privacy: .public)
        """)
        failures += outcome.failures
        if copies.isEmpty, !failures.isEmpty {
            CopyFailures.show(failures, over: window)
            failures = []
        }
        return outcome
    }

    @concurrent
    private nonisolated static func run(
        _ requests: [CopyRequest], from source: CopyPlace, to destination: CopyPlace,
        _ makeCopier: @Sendable (_ source: any CopyEnd, _ destination: any CopyEnd) -> FileCopier
    ) async -> CopyOutcome {
        guard !Task.isCancelled else {
            return CopyOutcome(wasCancelled: true)
        }
        var ends: [any CopyEnd] = []
        var outcome: CopyOutcome
        do {
            let last = try await destination.open()
            ends.append(last)
            let isOneDisk = await source == destination
            let first = isOneDisk ? last : try await source.open()
            ends.append(first)
            let copier = makeCopier(first, last)
            outcome = isOneDisk ? await copier.runOnOneDisk(requests) : await copier.run(requests)
        } catch {
            outcome = CopyOutcome(wasCancelled: Task.isCancelled)
            if !Task.isCancelled {
                outcome.failures = requests.map { CopyFailure(path: $0.name, error: error) }
            }
        }
        for end in ends {
            await end.finish()
        }
        return outcome
    }
}
#endif
