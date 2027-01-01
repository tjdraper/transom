#if os(macOS)
import Foundation
import TransomCore
import TransomKit

/// Saves an open file by itself, while the settings say to.
final class AutomaticSaving {
    /// When it saves. A later one does all that those before it do.
    private enum Moment: Int {
        /// After a pause in typing.
        case pause
        /// Another window or app is in front, with the cursor still where it was.
        case elsewhere
        /// Another tab is in front, or the file is closing.
        case left

        var reason: transom.SaveReason {
            self == .left ? .Left : .Paused
        }
    }

    /// Saving writes the whole file, so a larger one waits until someone goes elsewhere.
    private static let largestAfterPause = 32 << 20

    var pause = Duration.seconds(1)
    private weak var file: OpenFile?
    /// Whether anything was changed here that no save has had since.
    private var hasChange = false
    private var lastChange = ContinuousClock.now
    private var waiting: Task<Void, Never>?
    private var due: Moment?
    private var isSaving = false
    private var saving: Task<Void, Never>?
    private var isClosed = false
    /// What was said about the last save that failed, which isn't said again until one works.
    private var told: String?
    var onFailure: (any Error, OpenFile) -> Void = { error, file in
        FailureAlert.show(
            String(localized: "“\(file.path.lastPathComponent)” couldn’t be saved"), error, on: file.runner,
            over: file.tabs.first(where: \.isInFront)?.window
        )
    }

    init(of file: OpenFile) {
        self.file = file
    }

    /// Whether the file can be saved without asking, now that it may have something to save.
    var isPossible: Bool {
        guard let file, Settings.shared.display[.savesAutomatically] else {
            return false
        }
        return file.isReady && !file.isScratch && file.settling == nil && !file.isDeleted
            && !file.document.isComposing() && file.runner.isConnected
    }

    private func canSave(_ moment: Moment) -> Bool {
        guard isPossible, let file else {
            return false
        }
        return switch moment {
        case .pause: hasChange && file.isUnsaved && file.size <= Self.largestAfterPause
        case .elsewhere: hasChange || file.isUnsaved
        case .left: hasChange || file.isUnsaved || file.isUntidy
        }
    }

    // MARK: What happens to the file

    func changed() {
        guard Settings.shared.display[.savesAutomatically] else {
            return
        }
        hasChange = true
        lastChange = .now
        resume()
    }

    /// Goes on with what's left to save, if whatever was in the way is gone.
    func resume() {
        if let file, !file.isUnsaved {
            told = nil
        }
        guard waiting == nil, !isSaving, !isClosed, canSave(.pause) else {
            return
        }
        waiting = Task { [weak self] in
            while let next = self?.nextPause, next > .now {
                try? await Task.sleep(until: next, clock: .continuous)
                if Task.isCancelled {
                    return
                }
            }
            self?.waiting = nil
            self?.save(.pause)
        }
    }

    private var nextPause: ContinuousClock.Instant {
        lastChange + pause
    }

    func wentElsewhere() {
        save(.elsewhere)
    }

    func left() {
        save(.left)
    }

    /// Returns once the file is saved, or can't be.
    func finish() async {
        left()
        await saving?.value
    }

    /// The same, for a file that nothing shows any more.
    func close() async {
        isClosed = true
        await finish()
    }

    /// Saves what it can before the app quits. What a runner is too slow for stays as unsaved edits.
    static func finishBeforeQuitting(_ files: [OpenFile]) async {
        let longest = Duration.seconds(3)
        let (finished, finishing) = AsyncStream.makeStream(of: Void.self)
        for file in files {
            file.automaticSaving.left()
        }
        Task {
            for file in files {
                await file.automaticSaving.saving?.value
            }
            finishing.finish()
        }
        Task {
            try? await Task.sleep(for: longest)
            finishing.finish()
        }
        var iterator = finished.makeAsyncIterator()
        _ = await iterator.next()
    }

    // MARK: Saving

    private func save(_ moment: Moment) {
        guard let file, canSave(moment) else {
            return
        }
        waiting?.cancel()
        waiting = nil
        if moment.rawValue > due?.rawValue ?? -1 {
            due = moment
        }
        guard !isSaving else {
            return
        }
        isSaving = true
        saving = Task.immediate {
            while let moment = due.take(), canSave(moment) {
                await save(file, for: moment.reason)
            }
            isSaving = false
            resume()
        }
    }

    private func save(_ file: OpenFile, for reason: transom.SaveReason) async {
        guard let save = await file.prepareToSave(for: reason) else {
            return
        }
        hasChange = false
        do {
            try await file.runner.client.saveNow(save)
            told = nil
        } catch is NotConnected {
            hasChange = true
        } catch let error as RunnerError where Self.isForAPerson(error, save.link.status) {
            hasChange = true
        } catch {
            tell(error, about: file)
        }
    }

    /// Whether it waits for someone to choose, which the bar over the editor asks about.
    private static func isForAPerson(_ error: RunnerError, _ status: DocumentStatus) -> Bool {
        error.code == .hasConflicts || !status.state.conflicts.isEmpty
            || (error.code == .outOfDate && status.state.file == "missing")
    }

    private func tell(_ error: any Error, about file: OpenFile) {
        let text = FailureText.text(for: error, on: file.runner)
        guard text != told else {
            return
        }
        told = text
        onFailure(error, file)
    }
}
#endif
