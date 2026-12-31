#if os(macOS)
import Foundation

/// What a click on a part of a Markdown preview does.
nonisolated final class MarkdownTarget: NSObject, Sendable {
    enum Kind: Equatable, Sendable {
        /// As it's written in the file.
        case address(String)
        /// An image on the internet that isn't loaded until someone asks for it.
        case loadImage(String)
        /// One that shows or hides what's in it, by how many come before it in its part.
        case details(Int)
        /// A task's box, by where it is in the file, in bytes from where its part starts.
        case task(Int)
    }

    let kind: Kind

    init(_ kind: Kind) {
        self.kind = kind
    }

    override func isEqual(_ other: Any?) -> Bool {
        (other as? MarkdownTarget)?.kind == kind
    }

    override var hash: Int {
        switch kind {
        case let .address(address), let .loadImage(address): address.hashValue
        case let .details(index), let .task(index): index
        }
    }
}
#endif
