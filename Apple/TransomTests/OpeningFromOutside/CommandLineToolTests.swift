import Foundation
import Testing
@testable import Transom

struct CommandLineToolTests {
    @Test func onlyALinkToACopyOfTransomIsReplaced() throws {
        // Arrange
        let folder = FileManager.default.temporaryDirectory.appending(path: "TransomTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        func place(_ name: String) -> CommandLineTool.Place {
            CommandLineTool.Place.at(folder.appending(path: name).path)
        }
        func link(_ name: String, to target: String) throws {
            try FileManager.default.createSymbolicLink(
                atPath: folder.appending(path: name).path, withDestinationPath: target
            )
        }
        try Data().write(to: folder.appending(path: "file"))
        // The app was moved since, so it leads nowhere.
        try link("own", to: "/nowhere/Transom.app/Contents/Helpers/transom")
        try link("other", to: "/opt/homebrew/bin/transom")

        // Assert
        #expect(place("nothing") == .empty)
        #expect(place("file") == .taken)
        #expect(CommandLineTool.canReplace(place("nothing")))
        #expect(CommandLineTool.canReplace(place("own")))
        #expect(!CommandLineTool.canReplace(place("other")))
        #expect(!CommandLineTool.canReplace(place("file")))
    }

    @Test func aPathCannotRunAnythingElse() {
        let script = CommandLineTool.script(linking: #"/A "b" $(c) \d 'e'/transom"#, at: "/usr/local/bin/transom")
        #expect(script == #"do shell script "mkdir -p '/usr/local/bin' && ln -sfn "#
            + #"'/A \"b\" $(c) \\d '\\''e'\\''/transom' '/usr/local/bin/transom'" with administrator privileges"#)
    }
}
