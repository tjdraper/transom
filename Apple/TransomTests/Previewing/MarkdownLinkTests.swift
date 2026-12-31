import Foundation
import Testing
@testable import Transom

struct MarkdownLinkTests {
    private func link(_ address: String, root: String? = "/code/app") -> MarkdownLink {
        MarkdownLink(address, inFile: "/code/app/docs/guide.md", root: root)
    }

    @Test func aFileIsFoundFromTheOneThatNamesIt() {
        #expect(link("other.md") == .file("/code/app/docs/other.md", nil))
        #expect(link("./a%20b.md#Some%20part") == .file("/code/app/docs/a b.md", "Some part"))
        #expect(link("../src/main.go#L20") == .file("/code/app/src/main.go", "L20"))
        #expect(link("/README.md?raw=1") == .file("/code/app/README.md", nil))
        #expect(link("#heading") == .here("heading"))
        #expect(link("c:x.md") == .refused)
    }

    @Test func nothingLeadsOutOfTheProject() {
        for address in [
            "../../other/x", "../../../etc/passwd", "%2e%2e/%2e%2e/x", "/../x", "../../app2/x", "", "a\0b",
        ] {
            #expect(link(address) == .refused, "\(address)")
        }
        // Without a project, a file's own folder is as far as it goes.
        #expect(link("x.md", root: nil) == .file("/code/app/docs/x.md", nil))
        #expect(link("../x.md", root: nil) == .refused)
    }

    @Test func onlyWebPagesAndMailAreForOtherApps() throws {
        for address in [
            "https://example.com/a?b#c", "http://example.com", "HTTPS://example.com", "mailto:me@example.com",
        ] {
            #expect(try link(address) == .elsewhere(#require(URL(string: address))), "\(address)")
        }
        #expect(try link("//example.com/x") == .elsewhere(#require(URL(string: "https://example.com/x"))))
        for address in [
            "file:///etc/passwd", "javascript:alert(1)", "data:text/html,x", "ssh://host", "x-apple.systempreferences:",
            "https:", "https:///x", " javascript:alert(1)", "vscode://file/x", "smb://host/share",
        ] {
            #expect(link(address) == .refused, "\(address)")
        }
    }

    @Test func aNameCanBeALine() {
        #expect(MarkdownLink.line("L20") == 19)
        #expect(MarkdownLink.line("L20-L30") == 19)
        #expect(MarkdownLink.line("L20C3-L30C1") == 19)
        #expect(MarkdownLink.line("list") == nil && MarkdownLink.line("L") == nil && MarkdownLink.line("20") == nil)
    }
}
