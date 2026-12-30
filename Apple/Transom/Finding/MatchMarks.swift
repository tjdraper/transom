#if os(macOS)
import QuartzCore
import TransomCore

/// Marks what a search found on screen, and the part of the text it's looking in.
final class MatchMarks {
    let layer = CALayer()
    private let searched = CAShapeLayer()
    private let matches = CAShapeLayer()

    init() {
        layer.addSublayer(searched)
        layer.addSublayer(matches)
    }

    func show(on surface: EditorSurface) {
        layer.isHidden = !surface.showsMatches
        guard surface.showsMatches else {
            return
        }
        let matchPath = CGMutablePath()
        let textView = surface.textView
        let count = textView.matchCount()
        for fragment in surface.placed {
            var index = textView.firstMatchAfter(fragment.info.start)
            while index < count {
                let match = textView.match(index)
                guard match.start < fragment.info.end else {
                    break
                }
                if let rect = surface.rect(from: match.start, to: min(match.end, fragment.info.end), in: fragment) {
                    let shown = rect.offsetBy(dx: -surface.gutterWidth, dy: 0).insetBy(dx: 0, dy: 1)
                    let corner = min(3, shown.width / 2)
                    matchPath.addRoundedRect(in: shown, cornerWidth: corner, cornerHeight: corner)
                }
                index += 1
            }
        }
        matches.path = matchPath
        matches.fillColor = surface.theme.match

        let searchedPath = CGMutablePath()
        for span in textView.searchedSpans() {
            for rect in surface.rects(from: span.anchor, to: span.head) {
                searchedPath.addRect(rect.offsetBy(dx: -surface.gutterWidth, dy: 0))
            }
        }
        searched.path = searchedPath
        searched.fillColor = surface.theme.searched
    }
}
#endif
