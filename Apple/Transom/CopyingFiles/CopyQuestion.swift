#if os(macOS)
import AppKit

/// Asks what to do about something that's where a copy is to go.
enum CopyQuestion {
    static func ask(about conflict: CopyConflict, over window: NSWindow?) async -> CopyDecision {
        let alert = NSAlert()
        alert.messageText = String(
            localized: "“\(conflict.name)” is already in “\(conflict.folder.lastPathComponent)”."
        )
        alert.informativeText = explanation(of: conflict)
        alert.addButton(withTitle: String(localized: "Keep Both"))
        let skip = alert.addButton(withTitle: String(localized: "Skip"))
        skip.keyEquivalent = "\u{1B}"
        if conflict.canReplace {
            alert.addButton(withTitle: String(localized: "Replace")).hasDestructiveAction = true
        }
        if conflict.others > 0 {
            alert.showsSuppressionButton = true
            alert.suppressionButton?.title = String(localized: "Do this for everything that’s already there")
        }
        let response = if let window, window.isVisible {
            await alert.beginSheetModal(for: window)
        } else {
            alert.runModal()
        }
        let answer: CopyAnswer = switch response {
        case .alertFirstButtonReturn: .keepBoth
        case .alertThirdButtonReturn: .replace
        default: .skip
        }
        return CopyDecision(answer: answer, isForAll: alert.suppressionButton?.state == .on)
    }

    private static func explanation(of conflict: CopyConflict) -> String {
        if conflict.hasUnsavedEdits {
            String(localized: "The one that’s there has unsaved edits, so it can’t be replaced.")
        } else if !conflict.canReplace {
            String(localized: "The one that’s there can’t be replaced.")
        } else if conflict.isPermanent {
            String(localized: "There’s no trash on that computer, so replacing it deletes it for good.")
        } else {
            String(localized: "Replacing it moves the one that’s there to the trash.")
        }
    }
}

enum StopCopyingAlert {
    static func make(_ question: String) -> NSAlert {
        let alert = NSAlert()
        alert.messageText = question
        alert.informativeText = String(localized: "The files that are done stay where they are.")
        alert.addButton(withTitle: String(localized: "Stop Copying"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        return alert
    }
}

/// Says what couldn't be copied, and why.
enum CopyFailures {
    // Past this, a list helps nobody, and takes long to lay out.
    private static let listed = 1000

    static func show(_ failures: [CopyFailure], over window: NSWindow?) {
        let alert = NSAlert()
        let reasons = failures.map { FailureText.text(for: $0.error) }
        if failures.count == 1 {
            alert.messageText = String(localized: "“\(failures[0].path)” wasn’t copied")
            alert.informativeText = reasons[0]
        } else {
            alert.messageText = String(localized: "\(failures.count) items weren’t copied")
            let isOneReason = Set(reasons).count == 1
            alert.informativeText = isOneReason ? reasons[0] : ""
            var lines = zip(failures, reasons).prefix(listed).map { failure, reason in
                isOneReason ? failure.path : "\(failure.path): \(reason)"
            }
            if failures.count > listed {
                lines.append(String(localized: "And \(failures.count - listed) more"))
            }
            alert.accessoryView = list(of: lines)
        }
        if let window, window.isVisible {
            alert.beginSheetModal(for: window)
        } else {
            alert.runModal()
        }
    }

    private static func list(of lines: [String]) -> NSView {
        let scrollView = NSTextView.scrollableTextView()
        scrollView.frame = NSRect(x: 0, y: 0, width: 360, height: 140)
        scrollView.borderType = .bezelBorder
        if let text = scrollView.documentView as? NSTextView {
            text.string = lines.joined(separator: "\n")
            text.isEditable = false
            text.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
            text.setAccessibilityLabel(String(localized: "What wasn’t copied"))
        }
        return scrollView
    }
}
#endif
