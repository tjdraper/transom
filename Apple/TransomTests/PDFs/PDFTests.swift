import AppKit
import PDFKit
import Testing
@testable import Transom

struct PDFTests {
    private func file(_ pages: [String]) throws -> PDFFile {
        let data = NSMutableData()
        let consumer = try #require(CGDataConsumer(data: data))
        var box = CGRect(x: 0, y: 0, width: 300, height: 300)
        let context = try #require(CGContext(consumer: consumer, mediaBox: &box, nil))
        for page in pages {
            context.beginPDFPage(nil)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
            NSAttributedString(string: page).draw(at: NSPoint(x: 20, y: 200))
            NSGraphicsContext.restoreGraphicsState()
            context.endPDFPage()
        }
        context.closePDF()
        return try #require(PDFFile(data as Data))
    }

    @Test func everyPageIsThere() throws {
        // Arrange
        let view = PDFTabView(try file(["one", "two", "three"]))
        view.frame = NSRect(x: 0, y: 0, width: 400, height: 300)
        view.layoutSubtreeIfNeeded()

        // Act and assert
        #expect(view.pages.document?.pageCount == 3 && view.place == "Page 1 of 3")
        view.showActualSize()
        #expect(view.percent == 100)
        view.zoom(isIn: true)
        #expect(view.percent == 125)
    }

    @Test func whatIsNotAPDFIsRefused() {
        #expect(PDFFile(Data("%PDF-1.4\n\0".utf8)) == nil)
        #expect(PDFFile(Data()) == nil)
    }

    @Test func onlyLinksToWebPagesCanBeOpened() throws {
        for link in ["https://example.com/a", "HTTP://example.com"] {
            let url = try #require(URL(string: link))
            #expect(PDFLinks.isWebPage(url), "\(link)")
        }
        for link in ["file:///etc/passwd", "ssh://example.com", "javascript:alert(1)", "tel:123", "https:", "a.pdf"] {
            let url = try #require(URL(string: link))
            #expect(!PDFLinks.isWebPage(url), "\(link)")
        }
    }

    @Test func aFormCannotBeFilledIn() throws {
        // Arrange
        let document = try #require(try file(["form"]).makeDocument())
        let field = PDFAnnotation(
            bounds: CGRect(x: 10, y: 10, width: 100, height: 20), forType: .widget, withProperties: nil
        )
        field.widgetFieldType = .text
        document.page(at: 0)?.addAnnotation(field)
        let data = try #require(document.dataRepresentation())
        let view = PDFTabView(try #require(PDFFile(data)))
        view.frame = NSRect(x: 0, y: 0, width: 400, height: 400)
        view.layoutSubtreeIfNeeded()

        // Act
        view.pages.lockForms()

        // Assert
        let shown = try #require(view.pages.document?.page(at: 0)?.annotations.first { $0.widgetFieldType == .text })
        #expect(shown.isReadOnly)
    }

    @Test func textIsFoundOnEveryPage() async throws {
        // Arrange
        let view = PDFTabView(try file(["a cart", "nothing", "Cart and cart"]))
        view.frame = NSRect(x: 0, y: 0, width: 400, height: 300)
        view.layoutSubtreeIfNeeded()
        LastSearch.shared.options = []

        // Act
        view.finding.setText("cart")
        for _ in 0 ..< 200 where view.pages.highlightedSelections == nil {
            try await Task.sleep(for: .milliseconds(10))
        }

        // Assert
        #expect(view.pages.highlightedSelections?.count == 3)
        #expect(view.pages.currentSelection?.string == "cart")
        LastSearch.shared.text = ""
    }
}
