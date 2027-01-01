#if os(macOS)
import Foundation
import TransomKit

/// A file or folder in the tree. The outline view knows an item by its identity, so one stays the same
/// object for as long as its file is there.
final class TreeItem: NSObject {
    let path: String
    let name: String
    let isFolder: Bool
    /// Neither a file nor a folder, or one whose name can't be sent back to the runner.
    let isUsable: Bool
    let isLink: Bool
    fileprivate(set) var isIgnored: Bool
    /// How it differs from the last commit, and for a folder, how what's in it does.
    fileprivate(set) var mark: GitMark?
    /// What its children's marks are from, for those that are listed later.
    private var marks: [String: GitMark] = [:]
    /// Nil until the folder has been listed.
    fileprivate(set) var children: [TreeItem]?
    fileprivate(set) var revision: String?
    /// Why the folder can't be listed.
    fileprivate(set) var failure: RunnerError?

    init(rootPath: String, name: String) {
        path = rootPath
        self.name = name
        isFolder = true
        isUsable = true
        isLink = false
        isIgnored = false
    }

    fileprivate init(_ entry: FolderEntry, in folder: String) {
        path = folder.appendingPathComponent(entry.name)
        name = entry.name
        isFolder = entry.kind == "folder"
        isUsable = entry.kind != "other" && entry.unusable != true
        isLink = entry.link == true
        isIgnored = entry.ignored
    }

    fileprivate func isSameThing(as entry: FolderEntry) -> Bool {
        isFolder == (entry.kind == "folder") && isLink == (entry.link == true)
            && isUsable == (entry.kind != "other" && entry.unusable != true)
    }
}

/// How a file differs from the last commit.
enum GitMark {
    /// It isn't there. A folder has nothing else that differs.
    case new
    case changed
}

extension TreeItem {
    /// Takes the marks of what's in the folder, and gives the items whose own is another one now.
    func take(_ marked: MarkedFolder) -> [TreeItem] {
        marks = Dictionary(
            marked.new.map { ($0, .new) } + marked.changed.map { ($0, .changed) }, uniquingKeysWith: { _, last in last }
        )
        return (children ?? []).filter { item in
            let before = item.mark
            item.mark = marks[item.name]
            return item.mark != before
        }
    }

    func child(named name: Substring) -> TreeItem? {
        children?.first { $0.name.utf8.elementsEqual(name.utf8) }
    }

    /// Takes what a runner listed. False when nothing on screen has to change.
    func take(_ listed: ListedFolder) -> Bool {
        if listed.unchanged == true, failure == nil {
            return false
        }
        failure = listed.error
        revision = listed.revision
        guard let entries = listed.entries else {
            if listed.error != nil {
                children = []
            }
            return true
        }
        let before = Dictionary((children ?? []).map { ($0.name, $0) }, uniquingKeysWith: { first, _ in first })
        children = entries.filter { !Self.hiddenNames.contains($0.name) }
            .map { entry in
                guard let item = before[entry.name], item.isSameThing(as: entry) else {
                    let item = TreeItem(entry, in: path)
                    item.mark = marks[entry.name]
                    return item
                }
                item.isIgnored = entry.ignored
                return item
            }
            .sorted(by: Self.isInOrder)
        return true
    }

    // Nobody edits these from a tree, and PHPStorm leaves them out too.
    private static let hiddenNames: Set<String> = [".git", ".DS_Store"]

    private static func isInOrder(_ first: TreeItem, _ second: TreeItem) -> Bool {
        if first.isFolder != second.isFolder {
            return first.isFolder
        }
        return first.name.localizedStandardCompare(second.name) == .orderedAscending
    }
}

/// Runners' paths are text, and may be on another computer, so none of this looks at the disk.
nonisolated extension String {
    func appendingPathComponent(_ name: String) -> String {
        hasSuffix("/") ? self + name : self + "/" + name
    }

    var lastPathComponent: String {
        split(separator: "/").last.map(String.init) ?? self
    }

    /// The folder it's in, or itself at the top.
    var parentPath: String {
        guard let slash = lastIndex(of: "/"), slash != startIndex else {
            return "/"
        }
        return String(self[..<slash])
    }

    func isInside(_ folder: String) -> Bool {
        utf8.starts(with: (folder.hasSuffix("/") ? folder : folder + "/").utf8)
    }

    /// Where a path is once `source` has been moved to `destination`, or nil when it hasn't moved.
    func moved(from source: String, to destination: String) -> String? {
        if utf8.elementsEqual(source.utf8) {
            return destination
        }
        return isInside(source) ? destination + dropFirst(source.count) : nil
    }

    func relative(to folder: String) -> String {
        isInside(folder) ? String(dropFirst(folder.hasSuffix("/") ? folder.count : folder.count + 1)) : self
    }
}
#endif
