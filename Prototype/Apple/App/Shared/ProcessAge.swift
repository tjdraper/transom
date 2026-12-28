import Foundation

/// Milliseconds since the system started this process, which includes loading its libraries.
func processAge() -> Double {
    var info = kinfo_proc()
    var size = MemoryLayout<kinfo_proc>.size
    var name = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
    guard sysctl(&name, u_int(name.count), &info, &size, nil, 0) == 0 else { return .nan }
    let started = info.kp_proc.p_starttime
    return (Date().timeIntervalSince1970 - Double(started.tv_sec) - Double(started.tv_usec) / 1e6) * 1000
}
