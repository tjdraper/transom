#if os(macOS)
import CoreGraphics
import Foundation

/// How Markdown files open and are typed in, how their previews look, and which images those load by themselves.
struct PreviewSettings: Equatable {
    /// How wide the text can be. The names and the widths are the same on every platform.
    enum Width: String, CaseIterable {
        case narrow, medium, wide, full

        /// In points, or nil for all the room there is.
        var points: CGFloat? {
            switch self {
            case .narrow: 640
            case .medium: 860
            case .wide: 1100
            case .full: nil
            }
        }
    }

    static let sizes: ClosedRange<CGFloat> = 8 ... 40

    /// The name of the font's family, or nil for the system's own.
    var fontName: String?
    /// Of ordinary text. Headings and code are larger or smaller by as much as they always are.
    var size: CGFloat = 14
    /// How many times the font's own height a line of text is. Blocks of code have the editor's.
    var lineSpacing: CGFloat = 1.25
    var width = Width.medium
    var imageDomains = ImageDomains()
    /// What a Markdown file opens as. One that's open already stays as it is.
    var opensAs = PreviewMode.code
    /// Whether straight quotes become curly ones while a Markdown file is typed in.
    var curlsQuotes = false
}

extension PreviewSettings {
    static let fontName = "previewFont"
    static let sizeName = "previewFontSize"
    static let lineSpacingName = "previewLineSpacing"
    static let widthName = "previewWidth"
    static let imageDomainsName = "previewImageDomains"
    static let opensAsName = "markdownOpensAs"
    static let curlsQuotesName = "markdownCurlyQuotes"

    /// A value that's missing, or isn't one, is as it is at first.
    init(_ values: [String: Any]) {
        fontName = (values[Self.fontName] as? String).flatMap { $0.isEmpty ? nil : $0 }
        if let size = values[Self.sizeName] as? Double, Self.sizes.contains(size) {
            self.size = size
        }
        if let spacing = values[Self.lineSpacingName] as? Double,
           FontSettings.Choice.lineSpacings.contains(spacing) {
            lineSpacing = spacing
        }
        width = (values[Self.widthName] as? String).flatMap(Width.init) ?? width
        imageDomains = ImageDomains(values[Self.imageDomainsName] as? [String] ?? [])
        opensAs = (values[Self.opensAsName] as? String).flatMap(PreviewMode.init) ?? opensAs
        curlsQuotes = values[Self.curlsQuotesName] as? Bool ?? curlsQuotes
    }

    var values: [String: Any] {
        [
            // Empty for the system's, since a missing one says nothing to a device that has another.
            Self.fontName: fontName ?? "", Self.sizeName: Double(size), Self.widthName: width.rawValue,
            Self.imageDomainsName: imageDomains.names, Self.lineSpacingName: Double(lineSpacing),
            Self.opensAsName: opensAs.rawValue, Self.curlsQuotesName: curlsQuotes,
        ]
    }
}
#endif
