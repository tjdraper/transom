#if os(macOS)
import AppKit
import Observation

/// Takes the next keys that are pressed, before any menu or field gets them.
@Observable
final class KeyRecording {
    /// What the keys are for, or nil when nobody waits for any.
    private(set) var purpose: String?
    /// The modifiers held so far.
    private(set) var held = ""
    @ObservationIgnored private var monitor: Any?
    @ObservationIgnored private var take: ((Shortcut) -> Void)?

    func start(for purpose: String, _ take: @escaping (Shortcut) -> Void) {
        stop()
        self.purpose = purpose
        self.take = take
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged, .leftMouseDown]) { [weak self] in
            self?.hear($0) ?? $0
        }
    }

    func stop() {
        monitor.map(NSEvent.removeMonitor)
        monitor = nil
        take = nil
        purpose = nil
        held = ""
    }

    private func hear(_ event: NSEvent) -> NSEvent? {
        switch event.type {
        case .flagsChanged:
            held = Shortcut.symbols(of: event.modifierFlags)
            return event
        case .leftMouseDown:
            stop()
            return event
        default:
            if event.modifierFlags.isDisjoint(with: [.command, .option, .control]), event.keyCode == Self.escape {
                stop()
            } else if let shortcut = Shortcut(pressed: event) {
                let take = take
                stop()
                take?(shortcut)
            } else {
                // Without a modifier, it couldn't be typed any more.
                NSSound.beep()
            }
            return nil
        }
    }

    private static let escape: UInt16 = 53
}
#endif
