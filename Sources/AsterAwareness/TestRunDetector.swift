import Darwin
import Foundation

/// Notices test runs by looking at **process names** (and, for a few generic
/// runtimes like `node` or `python`, their arguments) of your own processes.
/// Nothing is logged or stored; arguments are only pattern-matched in memory.
///
/// This can tell that tests *ran*, not whether they passed — for pass/fail,
/// use the shell hook (`scripts/aster-hook.zsh`) which reports the exit code.
public final class TestRunDetector {
    public var onEvent: ((AwarenessEvent) -> Void)?
    public private(set) var running: [String: Set<pid_t>] = [:]

    private var timer: Timer?
    private let queue = DispatchQueue(label: "dev.aster.testdetector", qos: .utility)
    private var classified: [pid_t: String?] = [:]
    private var missing: [String: Int] = [:]
    private var scanning = false

    public init() {}

    public func start(interval: TimeInterval = 4) {
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in self?.scan() }
        timer?.tolerance = 1
    }

    public func stop() {
        timer?.invalidate()
        timer = nil
        running.removeAll()
        classified.removeAll()
    }

    private func scan() {
        guard !scanning else { return }
        scanning = true
        let known = classified
        queue.async { [weak self] in
            let (found, cache) = Self.findTestProcesses(cache: known)
            DispatchQueue.main.async {
                guard let self else { return }
                self.scanning = false
                self.classified = cache
                self.apply(found)
            }
        }
    }

    private func apply(_ found: [String: Set<pid_t>]) {
        for (tool, pids) in found where running[tool] == nil {
            running[tool] = pids
            missing[tool] = 0
            onEvent?(.testsStarted(tool: tool))
        }
        for (tool, _) in running {
            if let pids = found[tool] {
                running[tool] = pids
                missing[tool] = 0
            } else {
                missing[tool, default: 0] += 1
                if missing[tool, default: 0] >= 2 { // one scan of grace
                    running[tool] = nil
                    missing[tool] = nil
                    onEvent?(.testsFinished(tool: tool, outcome: .unknown))
                }
            }
        }
    }

    // MARK: Process inspection

    static let argumentCandidates: Set<String> = ["xcodebuild", "dart", "node", "bun", "deno", "java", "cargo", "go", "ruby"]

    static func findTestProcesses(cache: [pid_t: String?]) -> ([String: Set<pid_t>], [pid_t: String?]) {
        let count = proc_listallpids(nil, 0)
        guard count > 0 else { return ([:], [:]) }
        var pids = [pid_t](repeating: 0, count: Int(count) + 32)
        let filled = pids.withUnsafeMutableBytes { proc_listallpids($0.baseAddress, Int32($0.count)) }
        guard filled > 0 else { return ([:], [:]) }

        var result: [String: Set<pid_t>] = [:]
        var newCache: [pid_t: String?] = [:]
        let me = getuid()
        for pid in pids.prefix(Int(filled)) where pid > 0 {
            if let cached = cache[pid] {
                newCache[pid] = cached
                if let tool = cached { result[tool, default: []].insert(pid) }
                continue
            }
            var info = proc_bsdshortinfo()
            let size = Int32(MemoryLayout<proc_bsdshortinfo>.size)
            guard proc_pidinfo(pid, PROC_PIDT_SHORTBSDINFO, 0, &info, size) == size, info.pbsi_uid == me else { continue }
            let name = processName(pid)
            let lower = name.lowercased()
            var args: [String] = []
            if argumentCandidates.contains(lower) || lower.hasPrefix("python") {
                args = arguments(of: pid) ?? []
            }
            let tool = classify(name: name, args: args)
            newCache[pid] = tool
            if let tool { result[tool, default: []].insert(pid) }
        }
        return (result, newCache)
    }

    static func processName(_ pid: pid_t) -> String {
        var buffer = [CChar](repeating: 0, count: 256)
        let len = proc_name(pid, &buffer, UInt32(buffer.count))
        guard len > 0 else { return "" }
        return String(cString: buffer)
    }

    static func arguments(of pid: pid_t) -> [String]? {
        var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
        var size = 0
        guard sysctl(&mib, 3, nil, &size, nil, 0) == 0, size > MemoryLayout<Int32>.size else { return nil }
        var buffer = [UInt8](repeating: 0, count: size)
        guard sysctl(&mib, 3, &buffer, &size, nil, 0) == 0 else { return nil }
        let argc = Int(buffer.withUnsafeBytes { $0.load(as: Int32.self) })
        var i = MemoryLayout<Int32>.size
        while i < size && buffer[i] != 0 { i += 1 } // exec path
        while i < size && buffer[i] == 0 { i += 1 } // padding
        var args: [String] = []
        while args.count < argc && i < size {
            let start = i
            while i < size && buffer[i] != 0 { i += 1 }
            args.append(String(decoding: buffer[start..<i], as: UTF8.self))
            i += 1
        }
        return args
    }

    /// Maps a process to the test tool it represents, or nil. Pure & tested.
    public static func classify(name: String, args: [String]) -> String? {
        let n = name.lowercased()
        switch n {
        case "flutter_tester": return "flutter"
        case "xctest", "swift-test", "swiftpm-testing-helper": return "swift"
        case "pytest", "py.test": return "pytest"
        case "rspec": return "rspec"
        case "jest": return "jest"
        case "vitest": return "vitest"
        default: break
        }
        let rest = args.dropFirst().map { $0.lowercased() }
        func has(_ arg: String) -> Bool { rest.contains(arg) }
        func mentions(_ s: String) -> Bool { rest.contains { $0.contains(s) } }

        switch n {
        case "xcodebuild":
            return has("test") || has("test-without-building") ? "xcodebuild" : nil
        case "dart":
            return has("test") ? (mentions("flutter_tools") ? "flutter" : "dart") : nil
        case "node", "bun", "deno":
            if mentions("jest") { return "jest" }
            if mentions("vitest") { return "vitest" }
            if mentions("mocha") { return "mocha" }
            if mentions("playwright") && has("test") { return "playwright" }
            if n != "node" && has("test") { return n }
            return nil
        case "java":
            return mentions("gradle test executor") ? "gradle" : nil
        case "cargo":
            return has("test") ? "cargo" : nil
        case "go":
            return has("test") ? "go" : nil
        case "ruby":
            return mentions("rspec") ? "rspec" : nil
        default:
            if n.hasPrefix("python") {
                if mentions("pytest") { return "pytest" }
                if has("-m") && has("unittest") { return "unittest" }
            }
            return nil
        }
    }
}
