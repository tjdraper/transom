#if os(macOS)
import Foundation
import TransomKit

/// What the two sides of a conflict are called.
///
/// Between two devices, the text here can be the other one's, since the latest that arrived stays in the file. So
/// neither is called mine.
struct ConflictNames: Equatable {
    let mine: String
    let theirs: String
    let keepMine: String
    let useTheirs: String
    let explanation: String

    init(_ settling: ConflictsToSettle) {
        let count = settling.conflicts.count
        if settling.from.kind == "file" {
            mine = String(localized: "Mine")
            theirs = String(localized: "The File’s")
            keepMine = String(localized: "Keep Mine")
            useTheirs = String(localized: "Use the File’s")
            explanation = count == 1
                ? String(localized: "Another program changed the same lines as you.")
                : String(localized: "Another program changed the same lines as you, in \(count) places.")
        } else {
            let device = settling.from.name ?? String(localized: "Another Device")
            mine = String(localized: "Shown Here")
            theirs = String(localized: "From \(device)")
            keepMine = String(localized: "Keep What’s Here")
            useTheirs = String(localized: "Use \(device)’s")
            explanation = count == 1
                ? String(localized: "The same lines were also changed on \(device).")
                : String(localized: "The same lines were also changed on \(device), in \(count) places.")
        }
    }
}
#endif
