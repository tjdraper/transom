#if os(macOS)
import CxxStdlib
import TransomCore

/// The Format menu's commands, by the names that the list of commands has for them.
enum MarkdownFormatName: String {
    case bold, italic, strikethrough, code, link
    case paragraph, heading1, heading2, heading3, heading4, heading5, heading6
    case numberedList, bulletedList, taskList, checkTask, quote, codeBlock

    var format: transom.MarkdownFormat {
        switch self {
        case .bold: .Bold
        case .italic: .Italic
        case .strikethrough: .Strikethrough
        case .code: .Code
        case .link: .Link
        case .paragraph: .Paragraph
        case .heading1: .Heading1
        case .heading2: .Heading2
        case .heading3: .Heading3
        case .heading4: .Heading4
        case .heading5: .Heading5
        case .heading6: .Heading6
        case .numberedList: .NumberedList
        case .bulletedList: .BulletedList
        case .taskList: .TaskList
        case .checkTask: .CheckTask
        case .quote: .Quote
        case .codeBlock: .CodeBlock
        }
    }
}

extension transom.Document {
    var isMarkdown: Bool {
        language().id() == std.string("markdown")
    }
}
#endif
