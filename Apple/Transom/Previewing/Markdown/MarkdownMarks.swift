#if os(macOS)
import AppKit
import TransomCore

/// What's put in front of an item or an alert, which isn't in the file.
nonisolated struct MarkdownMarks {
    private static let bullets = ["•", "◦", "▪"]

    let look: MarkdownLook

    /// In front of the summary of a `<details>`.
    func arrow(isOpen: Bool) -> NSAttributedString {
        let name = isOpen ? String(localized: "Hide") : String(localized: "Show")
        let arrow = NSMutableAttributedString(
            attributedString: symbol(
                isOpen ? "chevron.down" : "chevron.right", name: name, color: look.secondary, size: look.textSize * 0.7
            )
        )
        arrow.append(NSAttributedString(string: "  ", attributes: [
            .font: look.prose(size: look.textSize, isBold: false, isItalic: false),
        ]))
        return arrow
    }

    /// For one that has no summary.
    var summary: NSAttributedString {
        NSAttributedString(string: String(localized: "Details"), attributes: [
            .font: look.prose(size: look.textSize, isBold: false, isItalic: false),
            .foregroundColor: look.text,
        ])
    }

    /// What stands for something that doesn't show.
    func hidden(_ block: transom.PreviewBlock) -> NSAttributedString {
        let count = Int(block.hiddenCount), isOne = count == 1
        let name: String
        switch block.hidden {
        case .Links where isOne: name = String(localized: "Link address")
        case .Links: name = String(localized: "\(count) link addresses")
        case .Comment where isOne: name = String(localized: "Comment")
        case .Comment: name = String(localized: "\(count) comments")
        case .Footnote where isOne: name = String(localized: "Unused footnote")
        case .Footnote: name = String(localized: "\(count) unused footnotes")
        case .Html: name = String(localized: "HTML")
        default: name = String(localized: "\(count) hidden parts")
        }
        let size = look.textSize * 0.8
        let symbol = symbol(
            "chevron.left.forwardslash.chevron.right", name: "", color: look.secondary, size: size, isLowered: true
        )
        let line = NSMutableAttributedString(attributedString: symbol)
        line.append(NSAttributedString(string: " " + name, attributes: [
            .font: look.prose(size: size, isBold: false, isItalic: false), .foregroundColor: look.secondary,
        ]))
        return line
    }

    func title(of alert: transom.PreviewAlert) -> NSAttributedString {
        let (name, symbol) = switch alert {
        case .Tip: (String(localized: "Tip"), "lightbulb")
        case .Important: (String(localized: "Important"), "exclamationmark.bubble")
        case .Warning: (String(localized: "Warning"), "exclamationmark.triangle")
        case .Caution: (String(localized: "Caution"), "exclamationmark.octagon")
        default: (String(localized: "Note"), "info.circle")
        }
        let color = look.color(of: alert)
        let title = NSMutableAttributedString(attributedString: self.symbol(symbol, name: "", color: color))
        let font = look.prose(size: look.textSize, isBold: true, isItalic: false)
        title.append(NSAttributedString(string: "  " + name, attributes: [.font: font, .foregroundColor: color]))
        return title
    }

    private func symbol(
        _ symbol: String, name: String, color: NSColor, behind: NSColor? = nil, size: CGFloat? = nil,
        isLowered: Bool = false
    ) -> NSAttributedString {
        let configuration = NSImage.SymbolConfiguration(pointSize: size ?? look.textSize, weight: .medium)
            .applying(.init(paletteColors: [color] + [behind].compactMap(\.self)))
        let attachment = NSTextAttachment()
        attachment.image = NSImage(systemSymbolName: symbol, accessibilityDescription: name)?
            .withSymbolConfiguration(configuration)
        if let bounds = attachment.image?.size {
            let drop = size == nil ? look.scaled(3) : isLowered ? look.scaled(2) : 0
            attachment.bounds = CGRect(x: 0, y: -drop, width: bounds.width, height: bounds.height)
        }
        return NSAttributedString(attachment: attachment)
    }

    func marker(for block: transom.PreviewBlock, depth: Int) -> NSAttributedString {
        let font = NSFont.monospacedDigitSystemFont(ofSize: look.textSize, weight: .regular)
        let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: look.secondary]
        switch block.task {
        case .Open:
            return symbol("square", name: String(localized: "To do"), color: look.secondary)
        case .Done:
            return symbol(
                "checkmark.square.fill", name: String(localized: "Done"), color: look.background,
                behind: look.link
            )
        default:
            let isNumbered = block.isNumbered || block.kind == .Footnote
            let bullet = Self.bullets[min(max(depth, 1), Self.bullets.count) - 1]
            return NSAttributedString(string: isNumbered ? "\(block.number)." : bullet, attributes: attributes)
        }
    }
}
#endif
