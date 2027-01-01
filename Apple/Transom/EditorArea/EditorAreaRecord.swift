#if os(macOS)
/// How a window's editors were left: its splits, and the tabs in each part.
indirect enum EditorAreaRecord: Codable, Equatable {
    case part(PartRecord)
    case split(SplitRecord)

    struct TabRecord: Codable, Equatable {
        var path: String
        var position: EditorPosition?
        var isPinned = false
        /// Nil for a file that only has code.
        var preview: PreviewMode?
        /// Nil for a file on disk.
        var scratch: ScratchRecord?
    }

    struct ScratchRecord: Codable, Equatable {
        /// Its name says nothing of its language, so one chosen by hand comes back.
        var language: String?
    }

    struct PartRecord: Codable, Equatable {
        var tabs: [TabRecord] = []
        /// Which tab it shows.
        var front: Int?
        /// Whether it's the one being used.
        var isActive = false
    }

    struct SplitRecord: Codable, Equatable {
        /// Side by side, and not one above the other.
        var isSideBySide: Bool
        /// How much of the room each has, which add up to 1.
        var shares: [Double]
        var parts: [EditorAreaRecord]
    }

    var paths: [String] {
        switch self {
        case let .part(part): part.tabs.map(\.path)
        case let .split(split): split.parts.flatMap(\.paths)
        }
    }
}

extension FileTab {
    var record: EditorAreaRecord.TabRecord {
        .init(
            path: path, position: position, isPinned: isPinned, preview: previewMode == .code ? nil : previewMode,
            scratch: isScratch ? scratchRecord : nil
        )
    }
}
#endif
