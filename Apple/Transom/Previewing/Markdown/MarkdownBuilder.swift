#if os(macOS)
import AppKit
import TransomCore

/// Makes the text of one part of a preview, in the look it's given. It can be done on any thread.
nonisolated final class MarkdownBuilder {
    private var indentStep: CGFloat { look.scaled(26) }
    private var spacing: CGFloat { look.scaled(11) }
    private var tightSpacing: CGFloat { look.scaled(3) }

    /// What a block passes on to those inside it.
    private struct Context {
        var boxes: [NSTextBlock] = []
        var indent: CGFloat = 0
        var listDepth = 0
        /// What goes in front of the next paragraph, which is where an item starts.
        var marker: NSAttributedString?
        /// The item that's of, and the quote whose first line comes next, when they're to be edited.
        var item: transom.PreviewBlock?
        var quote: transom.PreviewBlock?
        var isQuiet = false
    }

    private let preview: transom.MarkdownPreview
    private let look: MarkdownLook
    private let marks: MarkdownMarks
    private let draft: MarkdownDraft
    /// The `<details>` that aren't as the file has them, by how many come before each in the part.
    private let toggled: Set<Int>
    private var detailsCount = 0

    static func part(
        _ index: Int32, of preview: transom.MarkdownPreview, look: MarkdownLook, toggled: Set<Int>, cursors: [Int] = []
    ) -> MarkdownPart {
        let part = preview.part(index)
        let builder = MarkdownBuilder(part, of: preview, look: look, toggled: toggled, cursors: cursors)
        var context = Context()
        builder.add(part.block, &context)
        return MarkdownPart(
            part, text: builder.draft.text, pieces: builder.draft.pieces, leaves: builder.draft.leaves,
            written: builder.draft.written
        )
    }

    private init(
        _ part: transom.PreviewPart, of preview: transom.MarkdownPreview, look: MarkdownLook, toggled: Set<Int>,
        cursors: [Int]
    ) {
        self.preview = preview
        self.look = look
        self.toggled = toggled
        marks = MarkdownMarks(look: look)
        draft = MarkdownDraft(of: part, runs: MarkdownRuns(preview: preview, look: look), cursors: cursors)
    }

    private func block(_ index: Int32) -> transom.PreviewBlock {
        preview.blocks()[Int(index)]
    }

    private func inside(_ index: Int32) -> [Int32] {
        var found: [Int32] = []
        var child = index + 1
        while child < block(index).end {
            found.append(child)
            child = block(child).end
        }
        return found
    }

    private func addInside(_ index: Int32, _ context: inout Context) {
        for child in inside(index) {
            add(child, &context)
        }
    }

    // MARK: Blocks

    private func add(_ index: Int32, _ context: inout Context) {
        switch block(index).kind {
        case .Paragraph, .Heading: addParagraph(index, &context)
        case .Code, .FrontMatter: addCode(index, &context)
        case .Rule: addRule(index, context)
        case .Quote, .Alert: addQuote(index, &context)
        case .List: addList(index, &context)
        case .Item, .Footnote: addItem(index, &context)
        case .Table: addTable(index, &context)
        case .Written: addWritten(index, &context)
        default: addGroup(index, &context)
        }
    }

    private func addGroup(_ index: Int32, _ context: inout Context) {
        switch block(index).kind {
        case .Details:
            addDetails(index, &context)
        case .Description:
            context.indent += indentStep
            addInside(index, &context)
            context.indent -= indentStep
            leaveSpace(in: context)
        case .Footnotes:
            addRule(index, context)
            context.isQuiet = true
            addInside(index, &context)
            context.isQuiet = false
        default:
            addInside(index, &context)
        }
    }

    private func addList(_ index: Int32, _ context: inout Context) {
        context.listDepth += 1
        context.indent += indentStep
        addInside(index, &context)
        context.indent -= indentStep
        context.listDepth -= 1
        if context.listDepth == 0 {
            leaveSpace(in: context)
        }
    }

    private func addItem(_ index: Int32, _ context: inout Context) {
        // Footnotes have no list around them.
        let indent = context.listDepth == 0 ? indentStep : 0
        context.marker = marks.marker(for: block(index), depth: context.listDepth)
        context.item = look.isEditing ? block(index) : nil
        if look.isEditing, block(index).task != .None {
            let box = NSMutableAttributedString(attributedString: context.marker ?? NSAttributedString())
            let target = MarkdownTarget(.task(draft.inPart(block(index).taskSource.start)))
            box.addAttribute(.link, value: target, range: NSRange(location: 0, length: box.length))
            context.marker = box
        }
        let isQuiet = context.isQuiet
        context.isQuiet = isQuiet || block(index).kind == .Footnote
        context.indent += indent
        addInside(index, &context)
        context.indent -= indent
        context.isQuiet = isQuiet
        context.marker = nil
    }

    private func addQuote(_ index: Int32, _ context: inout Context) {
        let alert = block(index).alert
        let isAlert = block(index).kind == .Alert
        let box = NSTextBlock.quote(color: isAlert ? look.color(of: alert) : look.border)
        addInside(box, &context) { inside in
            if isAlert {
                addLine(marks.title(of: alert), in: &inside, spacing: spacing / 2)
            } else {
                inside.isQuiet = true
                inside.quote = look.isEditing && block(index).markLength > 0 ? inside.quote ?? block(index) : nil
            }
            addInside(index, &inside)
            inside.quote = nil
        }
    }

    private func addDetails(_ index: Int32, _ context: inout Context) {
        let ordinal = detailsCount
        detailsCount += 1
        let isOpen = block(index).isOpen != toggled.contains(ordinal)
        var children = inside(index)[...]
        let from = draft.length
        let marker = NSMutableAttributedString(attributedString: context.marker ?? NSAttributedString())
        marker.append(marks.arrow(isOpen: isOpen))
        context.marker = nil
        if let first = children.first, block(first).kind == .Summary {
            addInside(first, &context)
            children = children.dropFirst()
        } else {
            addLine(marks.summary, in: &context, spacing: spacing)
        }
        draft.insert(marker, at: from)
        let target = MarkdownTarget(.details(ordinal))
        // Anywhere else, a click puts the cursor there when it can be edited.
        let summary = NSRange(location: from, length: look.isEditing ? marker.length : draft.length - from)
        draft.text.enumerateAttribute(.link, in: summary) { link, range, _ in
            if link == nil {
                draft.text.addAttributes([.link: target, .toolTip: ""], range: range)
            }
        }
        if isOpen {
            children.forEach { add($0, &context) }
        } else {
            // Those inside it still count, so that opening one never changes which the others are.
            detailsCount += (index + 1 ..< block(index).end).count { block($0).kind == .Details }
        }
        leaveSpace(in: context)
    }

    // MARK: Boxes

    /// A box that starts where the text around it does.
    private func place(_ box: NSTextBlock, in context: Context) {
        // Without this, only its first paragraph is inside it.
        box.setContentWidth(100, type: .percentageValueType)
        box.setWidth(context.indent, type: .absoluteValueType, for: .margin, edge: .minX)
        box.setWidth(spacing, type: .absoluteValueType, for: .margin, edge: .maxY)
    }

    /// Adds what goes in a box, whose text starts at its own left edge.
    private func addInside(_ box: NSTextBlock, _ context: inout Context, _ add: (inout Context) -> Void) {
        place(box, in: context)
        addMarkerLine(&context)
        var inside = context
        inside.boxes.append(box)
        inside.indent = 0
        add(&inside)
        draft.setLastSpacing(0, atDepth: inside.boxes.count)
    }

    /// A box can't have an item's bullet beside it, so that goes above.
    private func addMarkerLine(_ context: inout Context) {
        if context.marker != nil {
            addLine(NSAttributedString(), in: &context, spacing: tightSpacing)
        }
    }

    private func addTable(_ index: Int32, _ context: inout Context) {
        let table = MarkdownTable(columns: Int(block(index).columns))
        addInside(NSTextBlock(), &context) { outer in
            for row in inside(index) {
                let from = draft.length
                for cell in inside(row) {
                    let start = draft.length
                    let box = table.makeBox(for: block(cell), look: look)
                    var inside = Context(boxes: outer.boxes + [box], isQuiet: outer.isQuiet)
                    addInside(cell, &inside)
                    draft.setLastSpacing(0, atDepth: inside.boxes.count)
                    let range = NSRange(location: start, length: draft.length - start)
                    table.add(box, with: draft.text.attributedSubstring(from: range))
                }
                // A row's cells are side by side, so they move as one.
                draft.dropLeaves(from: from)
                draft.addLeaf(row, block(row), from: from)
            }
        }
        // AppKit takes some of the room below a table for the table itself.
        draft.addSpacer(spacing / 2, in: context.boxes)
    }

    private func addLineAcross(_ context: Context) {
        let box = NSTextBlock.rule(color: look.border)
        place(box, in: context)
        let style = NSMutableParagraphStyle()
        style.textBlocks = context.boxes + [box]
        style.maximumLineHeight = 4
        draft.addNewline([.font: NSFont.systemFont(ofSize: 2), .paragraphStyle: style])
    }

    private func addRule(_ index: Int32, _ context: Context) {
        let from = draft.length
        addLineAcross(context)
        draft.addPlace(for: block(index), at: from)
        draft.addLeaf(index, block(index), from: from)
    }

    /// The code of something while the cursor is in it, and otherwise what it looks like. When there's nothing to see
    /// of it, that's a line that says what it is.
    private func addWritten(_ index: Int32, _ context: inout Context) {
        let block = block(index)
        if draft.showsWritten(block) {
            addCode(index, &context)
            // Those inside it still count, so that showing it never changes which the others are.
            detailsCount += (index + 1 ..< block.end).count { self.block($0).kind == .Details }
        } else if block.hidden == .None {
            addInside(index, &context)
        } else {
            let from = draft.length
            addLine(marks.hidden(block), in: &context, spacing: spacing)
            draft.addPiece(for: block, from: from, to: draft.length - 1)
            draft.addLeaf(index, block, from: from)
        }
    }

    private func addCode(_ index: Int32, _ context: inout Context) {
        let isWritten = [.Written, .FrontMatter].contains(block(index).kind)
        addInside(MarkdownCodeBox(color: look.codeBackground, isWritten: isWritten), &context) { inside in
            let from = draft.length
            var attributes = look.code.attributes(color: look.text.cgColor)
            let paragraph = attributes[.paragraphStyle] as? NSParagraphStyle
            if let style = paragraph?.mutableCopy() as? NSMutableParagraphStyle {
                style.textBlocks = inside.boxes
                attributes[.paragraphStyle] = style
            }
            draft.addRuns(of: block(index), size: nil, base: attributes)
            draft.addNewline(attributes)
            draft.addLeaf(index, block(index), from: from)
        }
    }
}

// MARK: - Paragraphs

nonisolated extension MarkdownBuilder {
    private func addParagraph(_ index: Int32, _ context: inout Context) {
        let block = block(index)
        let isHeading = block.kind == .Heading
        let size = isHeading ? look.size(ofHeading: Int(block.level)) : look.textSize
        var inside = context
        let before: CGFloat = isHeading && draft.length > 0 ? 8 : 0
        // The two largest have a line below them, as on GitHub.
        let hasLine = isHeading && block.level <= 2 && context.marker == nil && context.boxes.isEmpty
        if hasLine {
            let box = NSTextBlock.underline(color: look.border)
            place(box, in: context)
            inside.boxes.append(box)
            inside.indent = 0
        }
        let isLoose = block.hasSpacing || context.listDepth == 0
        let style = paragraphStyle(in: inside, spacing: isLoose ? spacing : tightSpacing, size: size)
        if hasLine {
            style.paragraphSpacing = 0
        }
        style.paragraphSpacingBefore = hasLine ? 0 : before
        style.alignment = switch block.alignment {
        case .Left: .left
        case .Center: .center
        case .Right: .right
        default: .natural
        }
        let from = draft.length
        addMarker(&inside, before: block)
        if let quote = inside.quote {
            draft.addMark(of: quote, before: block, size: size)
        }
        draft.noteBlockMarks(from: from)
        context.marker = nil
        context.quote = nil
        let textStart = draft.length
        draft.addRuns(
            of: block, size: size, base: [.foregroundColor: context.isQuiet ? look.secondary : look.text],
            isBold: isHeading
        )
        draft.addNewline([.font: look.prose(size: size, isBold: isHeading, isItalic: false)])
        draft.style(style, from: from)
        if isHeading {
            draft.noteHeadingMark(at: textStart)
        }
        draft.addLeaf(index, block, from: from)
    }

    private func paragraphStyle(in context: Context, spacing: CGFloat, size: CGFloat) -> NSMutableParagraphStyle {
        let style = NSMutableParagraphStyle()
        style.textBlocks = context.boxes
        style.lineSpacing = look.roomBetweenLines(size: size)
        style.paragraphSpacing = spacing
        style.headIndent = context.indent
        style.firstLineHeadIndent = context.indent
        if context.marker != nil {
            // The marker ends just before the text, however wide it is.
            style.firstLineHeadIndent = max(context.indent - indentStep, 0)
            style.tabStops = [
                NSTextTab(textAlignment: .right, location: context.indent - look.scaled(7)),
                NSTextTab(textAlignment: .left, location: context.indent),
            ]
        }
        if context.item?.kind == .Footnote {
            // What it's written with is wider than the room there is, and moves the text over.
            style.defaultTabInterval = look.scaled(7)
        }
        return style
    }

    /// `block` is the text that comes after it, when that can be edited.
    private func addMarker(_ context: inout Context, before block: transom.PreviewBlock? = nil) {
        guard let marker = context.marker else {
            return
        }
        draft.addMarker(marker, of: context.item, before: block)
        context.marker = nil
        context.item = nil
        context.quote = nil
    }

    private var plainFont: NSFont {
        look.prose(size: look.textSize, isBold: false, isItalic: false)
    }

    /// A line that isn't in the file.
    private func addLine(_ line: NSAttributedString, in context: inout Context, spacing: CGFloat) {
        let style = paragraphStyle(in: context, spacing: spacing, size: look.textSize)
        let from = draft.length
        addMarker(&context)
        draft.text.append(line)
        draft.addNewline([.font: plainFont])
        draft.style(style, from: from)
    }

    /// Leaves as much room after what was last added as after any paragraph.
    private func leaveSpace(in context: Context) {
        draft.setLastSpacing(spacing, atDepth: context.boxes.count)
    }
}
#endif
