import AppKit
import Testing
@testable import Transom

struct PreviewSettingsTests {
    @Test func whatWasChosenComesBack() {
        // Arrange
        var settings = DisplaySettings()
        settings.preview.fontName = "Georgia"
        settings.preview.size = 18
        settings.preview.width = .full
        settings.preview.lineSpacing = 1.6
        settings.preview.imageDomains.add("img.shields.io")
        settings.preview.opensAs = .editing
        settings.preview.curlsQuotes = true

        // Act and assert
        #expect(DisplaySettings(settings.values).preview == settings.preview)
        #expect(Set(settings.changes(since: DisplaySettings()).keys) == [
            "previewFont", "previewFontSize", "previewWidth", "previewImageDomains",
            "previewLineSpacing", "markdownOpensAs", "markdownCurlyQuotes",
        ])
        #expect(DisplaySettings(DisplaySettings().values).preview == PreviewSettings())
    }

    @Test func aValueThatIsntOneIsAsAtFirst() {
        let settings = PreviewSettings([
            "previewFont": 3, "previewFontSize": 400.0, "previewLineSpacing": 0.2,
            "previewWidth": "huge", "previewImageDomains": ["com", "a.b"],
            "markdownOpensAs": "html", "markdownCurlyQuotes": "yes",
        ])
        #expect(settings.fontName == nil && settings.size == 14 && settings.width == .medium)
        #expect(settings.lineSpacing == 1.25 && settings.opensAs == .code && !settings.curlsQuotes)
        #expect(settings.imageDomains.names == ["a.b"])
    }

    @Test func aDomainLetsInThoseInsideOfIt() {
        let domains = ImageDomains(["example.com"])
        for host in ["example.com", "EXAMPLE.com", "img.example.com", "a.b.example.com"] {
            #expect(domains.allows(host), "\(host)")
        }
        for host in ["notexample.com", "example.com.evil.net", "example.org", "com", ""] {
            #expect(!domains.allows(host), "\(host)")
        }
        #expect(!ImageDomains().allows("example.com"))
    }

    @Test func aDomainIsTakenFromWhatIsTyped() {
        #expect(ImageDomains.domain(in: " https://Img.Shields.io/badge/x.svg ") == "img.shields.io")
        #expect(ImageDomains.domain(in: "*.example.com") == "example.com")
        #expect(ImageDomains.domain(in: "example.com/a") == "example.com")
        for wrong in ["", "com", "a..b", ".com", "*", "*.com", "a b.com", "exa*mple.com"] {
            #expect(ImageDomains.domain(in: wrong) == nil, "\(wrong)")
        }
    }

    @Test func anImageIsOnlySentOnToADomainThatIsAllowed() throws {
        // Arrange
        let redirects = ImageRedirects(onlyTo: ImageDomains(["example.com"]))
        let inside = URLRequest(url: try #require(URL(string: "https://img.example.com/a")))
        let outside = URLRequest(url: try #require(URL(string: "https://tracker.net/a")))

        // Act and assert
        #expect(redirects.next(inside) == inside && redirects.refusedHost == nil)
        #expect(redirects.next(outside) == nil && redirects.refusedHost == "tracker.net")
        #expect(ImageRedirects(onlyTo: nil).next(outside) == outside)
    }
}
