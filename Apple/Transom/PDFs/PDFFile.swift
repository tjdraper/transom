#if os(macOS)
import PDFKit

/// A PDF that was read. Each tab makes a document of its own from it, since a document can be searched for only one
/// thing at a time.
nonisolated final class PDFFile: Sendable {
    let data: Data

    /// Nil when it isn't one after all.
    init?(_ data: Data) {
        guard let document = PDFDocument(data: data), document.isLocked || document.pageCount > 0 else {
            return nil
        }
        self.data = data
    }

    func makeDocument() -> PDFDocument? {
        PDFDocument(data: data)
    }
}
#endif
