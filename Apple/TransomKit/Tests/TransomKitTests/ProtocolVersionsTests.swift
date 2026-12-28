import Foundation
import Testing
import TransomKit

private struct VersionsFixture: Decodable {
    struct Case: Decodable {
        let name: String
        let app: ProtocolVersions
        let runner: ProtocolVersions
        let agreement: ProtocolAgreement
    }

    let current: ProtocolVersions
    let cases: [Case]
}

struct ProtocolVersionsTests {
    @Test func passesTheSharedFixture() throws {
        let file = URL(filePath: #filePath).appending(path: "../../../../../Protocol/fixtures/versions.json")
        let fixture = try JSONDecoder().decode(VersionsFixture.self, from: Data(contentsOf: file.standardized))

        #expect(ProtocolVersions.current == fixture.current)
        #expect(!fixture.cases.isEmpty)
        for test in fixture.cases {
            let agreement = ProtocolVersions.agreement(app: test.app, runner: test.runner)
            #expect(agreement == test.agreement, "\(test.name)")
        }
    }
}
