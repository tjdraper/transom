import Foundation
import Testing
@testable import Transom

struct AppUpdaterTests {
    @Test(arguments: [
        ["SUPublicEDKey": "key", "SUFeedURL": "https:///appcast.xml"],
        ["SUPublicEDKey": "", "SUFeedURL": "https://example.com/appcast.xml"],
        [:],
    ])
    func aCopyBuiltWithoutTheSettingsForUpdatesHasNoFeed(_ info: [String: String]) {
        #expect(!AppUpdater.hasFeed(info))
    }

    @Test func aReleaseHasAFeed() {
        #expect(AppUpdater.hasFeed(["SUPublicEDKey": "key", "SUFeedURL": "https://example.com/appcast.xml"]))
    }

    /// Sparkle then refuses a list of releases that the key didn't sign, and a download before it's opened.
    @Test func everyUpdateHasToBeSigned() {
        #expect(Bundle.main.object(forInfoDictionaryKey: "SURequireSignedFeed") as? Bool == true)
        #expect(Bundle.main.object(forInfoDictionaryKey: "SUVerifyUpdateBeforeExtraction") as? Bool == true)
        #expect(Bundle.main.object(forInfoDictionaryKey: "SUSignedFeedFailureExpirationInterval") as? Int == 0)
    }

    @Test func aDebugBuildDoesNotUpdateItself() {
        #expect(!AppUpdater().updatesItself)
    }

    @Test func theAppHasTheLicensesOfWhatIsInIt() throws {
        let notices = try #require(AboutPanel.notices)
        for name in ["Sparkle", "RE2", "Tree-sitter", "golang.org/x/crypto"] {
            #expect(notices.contains(name), "\(name)")
        }
    }
}
