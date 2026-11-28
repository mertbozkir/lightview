// Measures cold open time, memory and idle CPU of a viewer app opening one file, the same way for
// Lightview and Preview, without activating the app or stealing focus.
//
//   swiftc -O scripts/measure.swift -o build/measure
//   build/measure <App.app> <file> [--runs N] [--screenshot out.png]
//
// "Open time" is from the open request to the first on-screen document window owned by the new
// process. The app must not be running beforehand; the tool refuses rather than quitting it.
import AppKit
import CoreGraphics

struct Options {
    var app: URL
    var file: URL
    var runs = 5
    var screenshot: String?
}

func parseOptions() -> Options {
    var args = Array(CommandLine.arguments.dropFirst())
    guard args.count >= 2 else {
        FileHandle.standardError.write(Data("usage: measure <App.app> <file> [--runs N] [--screenshot out.png]\n".utf8))
        exit(2)
    }
    var options = Options(app: URL(fileURLWithPath: args.removeFirst()), file: URL(fileURLWithPath: args.removeFirst()))
    while !args.isEmpty {
        switch args.removeFirst() {
        case "--runs": options.runs = Int(args.removeFirst()) ?? 5
        case "--screenshot": options.screenshot = args.removeFirst()
        default: break
        }
    }
    return options
}

func spin(_ seconds: TimeInterval) {
    RunLoop.main.run(until: Date(timeIntervalSinceNow: seconds))
}

func documentWindow(pid: pid_t) -> CGWindowID? {
    guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return nil }
    for info in list where (info[kCGWindowOwnerPID as String] as? pid_t) == pid && (info[kCGWindowLayer as String] as? Int) == 0 {
        if let bounds = info[kCGWindowBounds as String] as? [String: CGFloat], (bounds["Height"] ?? 0) > 200 {
            return info[kCGWindowNumber as String] as? CGWindowID
        }
    }
    return nil
}

func shell(_ path: String, _ arguments: [String]) -> String {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: path)
    process.arguments = arguments
    let pipe = Pipe()
    process.standardOutput = pipe
    process.standardError = Pipe()
    try? process.run()
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    return String(decoding: data, as: UTF8.self)
}

/// phys_footprint as `footprint` reports it, in MB (what Activity Monitor calls Memory).
func footprintMB(pid: pid_t) -> Double? {
    let output = shell("/usr/bin/footprint", ["-p", "\(pid)"])
    for line in output.split(separator: "\n") where line.contains("phys_footprint:") {
        let parts = line.split(separator: " ").map(String.init)
        if let index = parts.firstIndex(of: "phys_footprint:"), index + 2 < parts.count, let value = Double(parts[index + 1]) {
            switch parts[index + 2] {
            case "KB": return value / 1024
            case "GB": return value * 1024
            default: return value
            }
        }
    }
    return nil
}

func rssMB(pid: pid_t) -> Double? {
    Double(shell("/bin/ps", ["-o", "rss=", "-p", "\(pid)"]).trimmingCharacters(in: .whitespacesAndNewlines)).map { $0 / 1024 }
}

/// Average CPU % over `seconds` one-second samples (the first `top` sample is discarded: it has no
/// interval to measure).
func idleCPU(pid: pid_t, seconds: Int) -> Double {
    let output = shell("/usr/bin/top", ["-l", "\(seconds + 1)", "-s", "1", "-pid", "\(pid)", "-stats", "cpu"])
    let samples = output.split(separator: "\n").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
    let measured = samples.dropFirst()
    return measured.isEmpty ? 0 : measured.reduce(0, +) / Double(measured.count)
}

let options = parseOptions()
guard let bundleID = Bundle(url: options.app)?.bundleIdentifier else {
    print("not an app bundle: \(options.app.path)")
    exit(2)
}
if !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty {
    print("\(bundleID) is already running; quit it first so the measurement is a cold open.")
    exit(3)
}

var openTimes: [Double] = []
for run in 1...options.runs {
    let configuration = NSWorkspace.OpenConfiguration()
    configuration.activates = false
    configuration.addsToRecentItems = false
    let start = DispatchTime.now()
    NSWorkspace.shared.open([options.file], withApplicationAt: options.app, configuration: configuration) { _, error in
        if let error { print("open failed: \(error)") }
    }

    var pid: pid_t?
    var window: CGWindowID?
    let deadline = Date(timeIntervalSinceNow: 15)
    while window == nil, Date() < deadline {
        spin(0.002)
        if pid == nil { pid = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first?.processIdentifier }
        if let pid { window = documentWindow(pid: pid) }
    }
    guard let pid, let window else {
        print("run \(run): no window within 15 s")
        exit(1)
    }
    let elapsed = Double(DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds) / 1_000_000
    openTimes.append(elapsed)
    print(String(format: "run %d: window after %.0f ms", run, elapsed))

    let isLast = run == options.runs
    if isLast {
        spin(3)  // let rendering, thumbnails and Quick Look settle
        if let path = options.screenshot {
            _ = shell("/usr/sbin/screencapture", ["-x", "-o", "-l", "\(window)", path])
        }
        let footprint = footprintMB(pid: pid).map { String(format: "%.1f", $0) } ?? "?"
        let rss = rssMB(pid: pid).map { String(format: "%.1f", $0) } ?? "?"
        print("footprint_mb=\(footprint) rss_mb=\(rss)")
        spin(7)  // background work after open (e.g. PDF thumbnails) is not idle
        print(String(format: "idle_cpu_pct=%.2f", idleCPU(pid: pid, seconds: 5)))
    }

    NSRunningApplication(processIdentifier: pid)?.terminate()
    let quitDeadline = Date(timeIntervalSinceNow: 10)
    while NSRunningApplication(processIdentifier: pid) != nil, !(NSRunningApplication(processIdentifier: pid)?.isTerminated ?? true), Date() < quitDeadline {
        spin(0.05)
    }
    spin(0.5)
}

let sorted = openTimes.sorted()
print(String(format: "open_ms median=%.0f min=%.0f max=%.0f", sorted[sorted.count / 2], sorted.first!, sorted.last!))
