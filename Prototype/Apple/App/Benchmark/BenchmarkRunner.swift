import Foundation
import QuartzCore

/// An editor the benchmark can drive the way a person would.
protocol BenchmarkSubject: AnyObject {
    var name: String { get }
    var isWrapping: Bool { get set }
    func open(path: String) -> Bool
    func placeCaret(fraction: Double)
    func type(_ character: String)
    func scroll(rows: Double)
    func scrollToTop()
    /// Draws and hands the frame to the window server before returning.
    func flush()
    func makeDisplayLink(target: Any, selector: Selector) -> CADisplayLink
}

struct BenchmarkResult: Codable {
    var editor: String
    var file: String
    var isWrapping: Bool
    var openMilliseconds: Double
    var keystroke: Timing?
    var slowScroll: Timing?
    var fastScroll: Timing?
    var memoryMegabytes: Double

    struct Timing: Codable {
        var median: Double
        var p99: Double
        var worst: Double
        var framesOverBudget: Int
        var framesMissed: Int
        var frames: Int
        /// How often the system really asked for a frame, which can be less than the display can show.
        var framesPerSecond: Double
        /// From the start of a frame until the app heard about it, which grows when something holds up the main thread.
        var medianDelay: Double
        /// Which frame took longest, for finding what it was drawing.
        var worstFrame: Int?

        var summary: String {
            String(
                format: "%.2f / %.2f / %.2f ms, %d over 8.3, %d missed of %d, at %.0f Hz", median, p99, worst,
                framesOverBudget, framesMissed, frames, framesPerSecond)
        }
    }

    var summary: String {
        var text = "\(editor)  \(file)  \(isWrapping ? "wrapped" : "unwrapped")\n"
        text += String(format: "  open %.1f ms, memory %.0f MB\n", openMilliseconds, memoryMegabytes)
        for (name, timing) in [("key", keystroke), ("scroll", slowScroll), ("fling", fastScroll)] {
            if let timing {
                text += "  \(name) \(timing.summary)\n"
            }
        }
        return text
    }
}

enum BenchmarkRunner {
    static let files = ["functions-9k.php", "tcpdf-25k.php", "minified-1mb.js", "log-100mb.log"]

    static func measure(_ subject: BenchmarkSubject, path: String, isWrapping: Bool) async -> BenchmarkResult? {
        subject.isWrapping = isWrapping
        let start = CACurrentMediaTime()
        guard subject.open(path: path) else { return nil }
        subject.flush()
        let opened = (CACurrentMediaTime() - start) * 1000
        var result = BenchmarkResult(
            editor: subject.name, file: (path as NSString).lastPathComponent, isWrapping: isWrapping,
            openMilliseconds: opened, memoryMegabytes: 0)
        // A subject this slow would take minutes to measure any further.
        guard opened < 5_000 else { return result }
        try? await Task.sleep(for: .milliseconds(300))

        let characters = Array("$value = call(12, 'text'); ").map(String.init)
        subject.placeCaret(fraction: 0.5)
        subject.flush()
        result.keystroke = await perFrame(subject, frames: 120, giveUpAfter: 4) { index in
            subject.type(characters[index % characters.count])
        }
        subject.scrollToTop()
        subject.flush()
        result.slowScroll = await perFrame(subject, frames: 120, giveUpAfter: 4) { _ in subject.scroll(rows: 0.7) }
        result.fastScroll = await perFrame(subject, frames: 120, giveUpAfter: 4) { _ in subject.scroll(rows: 23.3) }
        result.memoryMegabytes = memoryFootprint()
        return result
    }

    static func perFrame(
        _ subject: BenchmarkSubject, frames: Int, giveUpAfter seconds: Double, flushes: Bool = true,
        work: @escaping (Int) -> Void
    ) async -> BenchmarkResult.Timing {
        await withCheckedContinuation { continuation in
            let clock = FrameClock(frames: frames, giveUpAfter: seconds) { index in
                work(index)
                if flushes {
                    subject.flush()
                }
            } onFinish: {
                continuation.resume(returning: $0)
            }
            clock.start(on: subject)
        }
    }

    private static func memoryFootprint() -> Double {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let status = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return status == KERN_SUCCESS ? Double(info.phys_footprint) / 1_048_576 : 0
    }
}

/// Does one piece of work in each frame, and notes how long it took and which frames never came.
private final class FrameClock: NSObject {
    private let frames: Int
    private let giveUpAfter: Double
    private let work: (Int) -> Void
    private let onFinish: (BenchmarkResult.Timing) -> Void
    private var durations: [Double] = []
    private var delays: [Double] = []
    private var missed = 0
    private var firstTimestamp: Double?
    private var lastTimestamp: Double?
    private var expectedInterval = 1.0 / 60
    private var startTime = 0.0

    init(
        frames: Int, giveUpAfter: Double, work: @escaping (Int) -> Void,
        onFinish: @escaping (BenchmarkResult.Timing) -> Void
    ) {
        self.frames = frames
        self.giveUpAfter = giveUpAfter
        self.work = work
        self.onFinish = onFinish
    }

    func start(on subject: BenchmarkSubject) {
        startTime = CACurrentMediaTime()
        let link = subject.makeDisplayLink(target: self, selector: #selector(tick))
        link.add(to: .main, forMode: .common)
    }

    @objc private func tick(_ link: CADisplayLink) {
        if let lastTimestamp {
            missed += max(Int(((link.timestamp - lastTimestamp) / expectedInterval).rounded()) - 1, 0)
        }
        firstTimestamp = firstTimestamp ?? link.timestamp
        lastTimestamp = link.timestamp
        // What the system promised for the next frame, not the shortest its display can do.
        expectedInterval = max(link.targetTimestamp - link.timestamp, 1.0 / 240)
        let start = CACurrentMediaTime()
        delays.append((start - link.timestamp) * 1000)
        work(durations.count)
        durations.append((CACurrentMediaTime() - start) * 1000)
        if durations.count == frames || CACurrentMediaTime() - startTime > giveUpAfter {
            link.invalidate()
            finish()
        }
    }

    private func finish() {
        let sorted = durations.sorted()
        let elapsed = (lastTimestamp ?? 0) - (firstTimestamp ?? 0)
        onFinish(
            BenchmarkResult.Timing(
                median: sorted[sorted.count / 2], p99: sorted[sorted.count * 99 / 100], worst: sorted[sorted.count - 1],
                framesOverBudget: sorted.count { $0 > 1000.0 / 120 }, framesMissed: missed, frames: sorted.count,
                framesPerSecond: elapsed > 0 ? Double(sorted.count - 1) / elapsed : 0,
                medianDelay: delays.sorted()[delays.count / 2],
                worstFrame: durations.firstIndex(of: sorted[sorted.count - 1])))
    }
}
