#if os(macOS)
import AppKit

/// Finds how often each screen asks for frames, both idle and scrolling.
final class MacFrameRateCheck {
    private let path: String
    private var report = ""

    init(path: String) {
        self.path = path
    }

    /// Tests every screen, and leaves the fastest as the one to measure on.
    func run() async -> String {
        describeComputer()
        var fastest = 0.0
        for (index, screen) in NSScreen.screens.enumerated() {
            let subject = CoreTextSubject()
            let window = MacBenchmark.open(subject, title: "Checking screen \(index + 1)", on: screen)
            guard subject.open(path: path) else { return report }
            subject.flush()
            let landed = window.screen.flatMap { NSScreen.screens.firstIndex(of: $0) }.map { "\($0 + 1)" } ?? "none"
            report += "Window meant for screen \(index + 1), and on screen \(landed):\n"
            await measure("nothing at all", subject, flushes: false) { _ in }
            let rate = await measure("scrolling, flushed", subject, flushes: true) { _ in subject.scroll(rows: 0.7) }
            if rate > fastest * 1.1 {
                fastest = rate
                MacBenchmark.screen = screen
            }
            window.close()
        }
        return report
    }

    private func describeComputer() {
        var isTranslated: Int32 = 0
        var size = MemoryLayout<Int32>.size
        sysctlbyname("sysctl.proc_translated", &isTranslated, &size, nil, 0)
        report += "Low Power Mode is \(ProcessInfo.processInfo.isLowPowerModeEnabled ? "on" : "off")"
        report += ", Rosetta is \(isTranslated == 1 ? "on" : "off")\n"
        for (index, screen) in NSScreen.screens.enumerated() {
            report += String(
                format: "Screen %d: up to %d Hz, frames %.1f to %.1f ms apart, in steps of %.1f\n", index + 1,
                screen.maximumFramesPerSecond, screen.minimumRefreshInterval * 1000,
                screen.maximumRefreshInterval * 1000, screen.displayUpdateGranularity * 1000)
        }
    }

    @discardableResult
    private func measure(
        _ name: String, _ subject: CoreTextSubject, flushes: Bool, work: @escaping (Int) -> Void
    ) async -> Double {
        let timing = await BenchmarkRunner.perFrame(
            subject, frames: 120, giveUpAfter: 3, flushes: flushes, work: work)
        report += String(
            format: "  %@: %.0f Hz, work %.2f ms, heard of each frame after %.1f ms\n", name, timing.framesPerSecond,
            timing.median, timing.medianDelay)
        return timing.framesPerSecond
    }
}
#endif
