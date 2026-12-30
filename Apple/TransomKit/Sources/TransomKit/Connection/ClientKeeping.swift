import Foundation

/// Edits on this computer's disk, until the runner has them.
extension RunnerClient {
    func keepEdits() {
        if isStopped {
            return
        }
        do {
            for text in try edits.keep(session.documents, isConnected: transport != nil) {
                write(text)
            }
            setKeepingEdits(!edits.hasUnreadable)
        } catch {
            setKeepingEdits(false)
        }
    }

    private func write(_ text: KeptEdits.TextToKeep) {
        let id = UUID()
        writingTexts[id] = Task { [weak self] in
            let isWritten = await Task.detached(priority: .utility) { (try? text.write()) != nil }.value
            await self?.finished(text, id, isWritten: isWritten)
        }
    }

    private func finished(_ text: KeptEdits.TextToKeep, _ id: UUID, isWritten: Bool) {
        writingTexts[id] = nil
        guard !isStopped else {
            return
        }
        do {
            try edits.finish(text, isWritten: isWritten, for: session.documents)
            if !isWritten {
                // The edits are on disk, and what they were made to isn't.
                setKeepingEdits(false)
            }
        } catch {
            setKeepingEdits(false)
        }
    }

    func setKeepingEdits(_ isKeeping: Bool) {
        if isKeepingEdits != isKeeping {
            isKeepingEdits = isKeeping
            report.yield(.keepingEdits(isKeeping))
        }
    }
}
