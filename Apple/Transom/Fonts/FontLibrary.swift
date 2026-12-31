#if os(macOS)
import CoreText
import Foundation
import Observation
import os

/// The fonts there are for code, and for the text of previews: those installed on this Mac, and the files in the
/// settings folder's `Fonts` folder, which only Transom sees.
@Observable
final class FontLibrary {
    /// Why a file in the folder can't be used.
    enum Problem {
        case notAFont, notMonospaced
    }

    static let shared = FontLibrary(folder: Settings.shared.filesInUse.appending(path: "Fonts"))

    private static let logger = Logger(subsystem: "transom.app", category: "fonts")

    private let folder: URL
    @ObservationIgnored private var stamps: [FileStamp] = []
    /// By the family's name, in lowercase.
    private var fromFiles: [String: FontFamily] = [:]
    private(set) var problems: [(file: String, problem: Problem)] = []
    @ObservationIgnored private var known: [String: FontFamily?] = [:]
    /// Has whoever shows fonts ask again, since `known` says nothing of its changes.
    private var timesForgotten = 0

    init(folder: URL) {
        self.folder = folder
        readAgain()
    }

    /// The font with a name, or nil when it isn't here, or isn't one for code. An installed one goes before a file.
    func family(_ name: String) -> FontFamily? {
        _ = timesForgotten
        let key = name.lowercased()
        if let family = known[key] {
            return family
        }
        let family = Self.installed(name) ?? fromFiles[key]
        let usable = family?.isMonospaced == true ? family : nil
        known[key] = .some(usable)
        return usable
    }

    /// Every font that can be added, by name.
    func all() -> [FontFamily] {
        proseNames.compactMap(family)
    }

    /// Every font there is, monospaced or not, by name.
    var proseNames: [String] {
        _ = timesForgotten
        let installed = (CTFontManagerCopyAvailableFontFamilyNames() as? [String] ?? [])
            // The system's own, which it hides from every list of fonts.
            .filter { !$0.hasPrefix(".") }
        return Dictionary((installed + fromFiles.values.compactMap(\.name)).map { ($0.lowercased(), $0) }) { $1 }
            .values.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    /// A font for text that isn't code, or nil when it isn't here.
    func proseFamily(_ name: String) -> FontFamily? {
        let family = Self.installed(name) ?? fromFiles[name.lowercased()]
        return family?.isUsable == true ? family : nil
    }

    /// For when fonts were installed or removed.
    func forget() {
        known = [:]
        timesForgotten += 1
    }

    /// Reads the folder, and says whether anything in it had changed.
    @discardableResult
    func readAgain() -> Bool {
        let found = FileStamp.files(in: folder) ?? []
        guard found != stamps else {
            return false
        }
        stamps = found
        forget()
        problems = []
        var faces: [String: [CTFontDescriptor]] = [:]
        var names: [String: String] = [:]
        for file in found {
            let families = Self.families(in: file.url)
            if families.isEmpty {
                problems.append((file.url.lastPathComponent, .notAFont))
            } else if !families.values.contains(where: \.isMonospaced) {
                problems.append((file.url.lastPathComponent, .notMonospaced))
            }
            for (name, family) in families {
                // A family often has a file for each of its faces.
                faces[name.lowercased(), default: []] += family.faces
                names[name.lowercased()] = name
            }
        }
        fromFiles = Dictionary(uniqueKeysWithValues: faces.map { ($0, FontFamily(name: names[$0], faces: $1)) })
        if !problems.isEmpty {
            Self.logger.error("\(self.problems.count, privacy: .public) font files can't be used")
        }
        return true
    }

    /// None when it isn't a font, or is too damaged to draw with. Nothing is registered with the system.
    private static func families(in file: URL) -> [String: FontFamily] {
        let faces = CTFontManagerCreateFontDescriptorsFromURL(file as CFURL) as? [CTFontDescriptor] ?? []
        return Dictionary(grouping: faces) { face in
            CTFontDescriptorCopyAttribute(face, kCTFontFamilyNameAttribute) as? String ?? ""
        }
        .filter { !$0.key.isEmpty }
        .reduce(into: [:]) { families, found in
            let family = FontFamily(name: found.key, faces: found.value)
            families[found.key] = family.isUsable ? family : nil
        }
    }

    private static func installed(_ name: String) -> FontFamily? {
        let wanted = CTFontDescriptorCreateWithAttributes([kCTFontFamilyNameAttribute: name] as CFDictionary)
        let faces = CTFontDescriptorCreateMatchingFontDescriptors(
            wanted, [kCTFontFamilyNameAttribute] as Set<CFString> as CFSet
        ) as? [CTFontDescriptor] ?? []
        return faces.isEmpty ? nil : FontFamily(name: name, faces: faces)
    }
}
#endif
