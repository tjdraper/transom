import CoreText
import Foundation
import Testing
@testable import Transom

struct FontLibraryTests {
    private let folder = FileManager.default.temporaryDirectory.appending(path: "TransomTests-\(UUID().uuidString)")

    /// One that every Mac has, under a name of the same length that none has.
    private static let family = "Zndale Mono"
    private static let renamed: Data = {
        var bytes = [UInt8]((try? Data(contentsOf: systemFonts.appending(path: "Andale Mono.ttf"))) ?? Data())
        let name = Array("Andale".utf8)
        for step in [1, 2] {
            for start in 0 ..< max(bytes.count - name.count * step, 0)
                where name.indices.allSatisfy({ bytes[start + $0 * step] == name[$0] }) {
                bytes[start] = UInt8(ascii: "Z")
            }
        }
        return Data(bytes)
    }()

    private static let systemFonts = URL(filePath: "/System/Library/Fonts/Supplemental")

    private func write(_ name: String, _ data: Data) throws {
        let file = folder.appending(path: name)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: file)
    }

    @Test func aFontFileIsUsedWithoutInstallingIt() throws {
        // Arrange
        let library = FontLibrary(folder: folder)
        #expect(library.family(Self.family) == nil)

        // Act
        try write("Family/mine.ttf", Self.renamed)

        // Assert
        #expect(library.readAgain() && !library.readAgain())
        let font = try #require(library.family("zndale mono")?.font(size: 15))
        #expect(CTFontCopyFamilyName(font) as String == Self.family && CTFontGetSize(font) == 15)
        #expect(library.all().contains { $0.name == Self.family } && library.problems.isEmpty)
        let installed = CTFontManagerCopyAvailableFontFamilyNames() as? [String]
        #expect(installed?.contains(Self.family) == false)

        // Taking it away
        try FileManager.default.removeItem(at: folder.appending(path: "Family"))
        #expect(library.readAgain() && library.family(Self.family) == nil)
    }

    @Test func anInstalledFontGoesBeforeAFileOfTheSame() throws {
        // Arrange
        try write("Menlo.ttc", try Data(contentsOf: URL(filePath: "/System/Library/Fonts/Menlo.ttc")))

        // Act
        let font = try #require(FontLibrary(folder: folder).family("Menlo")?.font(size: 13))

        // Assert
        let url = CTFontCopyAttribute(font, kCTFontURLAttribute) as? URL
        #expect(url?.path == "/System/Library/Fonts/Menlo.ttc")
    }

    @Test func aFileThatCantBeUsedIsSaidToBe() throws {
        // Arrange
        try write("a.ttf", Data("Not a font".utf8))
        try write("b.ttf", Self.renamed.prefix(Self.renamed.count / 2))
        // As one that was damaged on its way here: its list of parts is whole, and the parts aren't.
        var damaged = Self.renamed
        for index in stride(from: 3000, to: damaged.count, by: 7) {
            damaged[index] = 0xFF
        }
        try write("c.ttf", damaged)
        try write("d.ttf", try Data(contentsOf: Self.systemFonts.appending(path: "Georgia.ttf")))
        try write(".hidden", Data())

        // Act
        let library = FontLibrary(folder: folder)

        // Assert
        #expect(library.problems.map(\.file) == ["a.ttf", "b.ttf", "c.ttf", "d.ttf"])
        #expect(library.problems.map(\.problem) == [.notAFont, .notAFont, .notAFont, .notMonospaced])
        #expect(library.family(Self.family) == nil && library.family("Georgia") == nil)
    }

    @Test func onlyMonospacedFontsAreOffered() {
        // Act
        let names = FontLibrary(folder: folder).all().compactMap(\.name)

        // Assert
        #expect(names.contains("Menlo") && names.contains("Courier New"))
        #expect(!names.contains("Helvetica") && !names.contains { $0.hasPrefix(".") })
        #expect(Set(names).count == names.count)
    }

    @Test func theNextFontIsUsedAtItsOwnSize() throws {
        // Arrange
        let library = FontLibrary(folder: folder)
        var fonts = FontSettings([
            "fonts": [["name": Self.family, "size": 20.0], ["name": "Menlo", "size": 14.0, "lineSpacing": 1.5]],
            "systemFont": ["size": 11.0],
        ])

        // Act and assert
        #expect(fonts.index(in: library) == 1)
        try write("mine.ttf", Self.renamed)
        library.readAgain()
        #expect(fonts.index(in: library) == 0)
        fonts.change(0) { $0.changeSize(by: 1) }
        #expect(fonts.chosen.map(\.size) == [21, 14] && fonts.system.size == 11)
        fonts.chosen = []
        #expect(fonts.index(in: library) == nil)
    }

    @Test(arguments: [1, 1.25, 1.6, 3.0])
    func textIsInTheMiddleOfItsRow(_ lineSpacing: CGFloat) throws {
        // Arrange
        let family = try #require(FontLibrary(folder: folder).family("Menlo"))
        var choice = FontSettings.Choice(name: "Menlo", size: 15)
        choice.lineSpacing = lineSpacing

        // Act
        let font = EditorFont(family, choice, tabColumns: 4)

        // Assert. The text sits on a whole point, so it can be half of one off.
        let above = font.baseline - CTFontGetAscent(font.font)
        let below = font.rowHeight - font.baseline - CTFontGetDescent(font.font)
        #expect(abs(above - below) <= 1.01 && above + below >= 0)
    }

    @Test func boldAndItalicAreAsWide() throws {
        // Arrange
        let menlo = try #require(FontLibrary(folder: folder).family("Menlo"))
        let fonts = [EditorFont(menlo, .init(), tabColumns: 4), EditorFont(.system, .init(), tabColumns: 4)]

        // Act and assert
        for font in fonts {
            let faces = [font.face(isBold: true, isItalic: false), font.face(isBold: false, isItalic: true)]
            #expect(faces.map { CTFontGetSymbolicTraits($0).intersection([.traitBold, .traitItalic]) }
                == [.traitBold, .traitItalic])
            #expect(faces.allSatisfy { CTFontCopyFamilyName($0) == CTFontCopyFamilyName(font.font) })
        }
    }
}
