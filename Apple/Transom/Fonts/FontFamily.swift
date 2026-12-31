#if os(macOS)
import AppKit
import CoreText

/// A font's family, installed or from a file, with the faces it has.
///
/// It's safe to send, since Core Text never changes a descriptor once it's made.
nonisolated struct FontFamily: @unchecked Sendable {
    /// Nil for the system's own.
    let name: String?
    let faces: [CTFontDescriptor]

    /// The system's monospaced font, which every Mac has.
    static let system = FontFamily(name: nil, faces: [])

    init(name: String?, faces: [CTFontDescriptor]) {
        self.name = name
        self.faces = faces
    }

    /// Nil when the family has no such face, and always for the plain one of a family with no faces.
    func font(size: CGFloat, isBold: Bool = false, isItalic: Bool = false, hasLigatures: Bool = false) -> CTFont? {
        let face = name == nil
            ? Self.systemFace(size: size, isBold: isBold, isItalic: isItalic)
            : self.face(isBold: isBold, isItalic: isItalic)
        return face.map { face in
            CTFontCreateWithFontDescriptor(hasLigatures ? face : Self.withoutLigatures(face), size, nil)
        }
    }

    private static func systemFace(size: CGFloat, isBold: Bool, isItalic: Bool) -> CTFontDescriptor? {
        let descriptor = NSFont.monospacedSystemFont(ofSize: size, weight: isBold ? .bold : .regular).fontDescriptor
        return isItalic ? descriptor.withSymbolicTraits(descriptor.symbolicTraits.union(.italic)) : descriptor
    }

    private func face(isBold: Bool, isItalic: Bool) -> CTFontDescriptor? {
        let weight: NSFont.Weight = isBold ? .bold : .regular
        let suited = faces.filter { face in
            face.isItalic == isItalic && (!isBold || face.trait(kCTFontWeightTrait) > NSFont.Weight.medium.rawValue)
        }
        // A plain face is needed, even from a family that's all italic.
        return (suited.isEmpty && !isBold && !isItalic ? faces : suited).min { one, other in
            one.distance(from: weight) < other.distance(from: weight)
        }
    }

    /// Fonts for code make most of theirs from what's around a character, and not as ligatures.
    private static func withoutLigatures(_ face: CTFontDescriptor) -> CTFontDescriptor {
        let features = ["liga", "clig", "calt"].map { tag in
            [kCTFontOpenTypeFeatureTag: tag, kCTFontOpenTypeFeatureValue: 0] as [CFString: Any]
        }
        return CTFontDescriptorCreateCopyWithAttributes(
            face, [kCTFontFeatureSettingsAttribute: features] as CFDictionary
        )
    }

    /// Whether every letter, digit, and sign that code is made of is there, and as wide as the others. It's
    /// measured, since some fonts for code don't say that they're monospaced.
    var isMonospaced: Bool {
        guard let widths = widths else {
            return false
        }
        return widths.allSatisfy { abs($0 - widths[0]) < 0.01 }
    }

    /// Whether it can be drawn with at all.
    var isUsable: Bool {
        widths != nil
    }

    private var widths: [CGFloat]? {
        guard let font = font(size: 13) else {
            return nil
        }
        let characters = Array(UniChar(0x20) ... 0x7E)
        var glyphs = [CGGlyph](repeating: 0, count: characters.count)
        guard CTFontGetGlyphsForCharacters(font, characters, &glyphs, characters.count),
              // A damaged file can have every glyph's number, and none of their shapes.
              CTFontCreatePathForGlyph(font, glyphs[Int(UInt8(ascii: "W")) - 0x20], nil) != nil else {
            return nil
        }
        var sizes = [CGSize](repeating: .zero, count: glyphs.count)
        CTFontGetAdvancesForGlyphs(font, .horizontal, glyphs, &sizes, glyphs.count)
        return sizes[0].width > 0 ? sizes.map(\.width) : nil
    }
}

nonisolated private extension CTFontDescriptor {
    func trait(_ key: CFString) -> CGFloat {
        let traits = CTFontDescriptorCopyAttribute(self, kCTFontTraitsAttribute) as? [String: Any]
        return traits?[key as String] as? CGFloat ?? 0
    }

    var isItalic: Bool {
        trait(kCTFontSlantTrait) != 0
    }

    /// How far it is from the weight, and from being neither condensed nor expanded, which matters more.
    func distance(from weight: NSFont.Weight) -> CGFloat {
        abs(trait(kCTFontWidthTrait)) * 10 + abs(trait(kCTFontWeightTrait) - weight.rawValue)
    }
}
#endif
