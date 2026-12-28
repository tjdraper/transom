import Foundation

struct LaunchOptions {
    var benchmarkFolder: String?
    var output: String?
    var usesTextKit = false
    var checksInput = false
    var measuresLaunch = false
    var files: [String] = []

    init(arguments: [String]) {
        var remaining = arguments.dropFirst()
        while let argument = remaining.popFirst() {
            switch argument {
            case "--benchmark": benchmarkFolder = remaining.popFirst()
            case "--output": output = remaining.popFirst()
            case "--textkit": usesTextKit = true
            case "--check-input": checksInput = true
            case "--measure-launch": measuresLaunch = true
            // The system passes its own defaults, such as -NSDocumentRevisionsDebugMode YES.
            case let option where option.hasPrefix("-"): _ = remaining.popFirst()
            default: files.append(argument)
            }
        }
    }
}
