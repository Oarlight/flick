import Foundation
import OSLog

/// Runs short-lived child processes (zsh / osascript / shortcuts) off the main thread.
/// Nothing stays resident: each run is a fresh process that exits.
public enum ScriptRunner {
    public struct Output: Sendable {
        public let status: Int32
        public let stdout: String
        public let stderr: String
        public var succeeded: Bool { status == 0 }
    }

    private static let logger = Logger(subsystem: "com.nidhogg.quickpad", category: "ScriptRunner")
    private static let timeout: TimeInterval = 60

    public static func shell(_ script: String, environment: [String: String]) async -> Output {
        await run("/bin/zsh", arguments: ["-lc", script], stdin: nil, environment: environment)
    }

    public static func appleScript(_ script: String, environment: [String: String]) async -> Output {
        await run("/usr/bin/osascript", arguments: ["-"], stdin: script, environment: environment)
    }

    public static func shortcut(named name: String) async -> Output {
        await run("/usr/bin/shortcuts", arguments: ["run", name], stdin: nil, environment: [:])
    }

    public static func run(
        _ executable: String,
        arguments: [String],
        stdin: String?,
        environment: [String: String]
    ) async -> Output {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: executable)
                process.arguments = arguments
                process.environment = ProcessInfo.processInfo.environment.merging(environment) { $1 }
                let out = Pipe()
                let err = Pipe()
                process.standardOutput = out
                process.standardError = err
                let input = Pipe()
                process.standardInput = input

                do {
                    try process.run()
                } catch {
                    logger.error("Failed to launch \(executable, privacy: .public): \(error.localizedDescription, privacy: .public)")
                    continuation.resume(returning: Output(status: -1, stdout: "", stderr: error.localizedDescription))
                    return
                }
                if let stdin, let data = stdin.data(using: .utf8) {
                    input.fileHandleForWriting.write(data)
                }
                try? input.fileHandleForWriting.close()

                // Accumulate output via handlers instead of reading to EOF: a backgrounded
                // grandchild (`open`, `&`) can inherit the pipe and keep it open forever.
                let buffer = OutputBuffer()
                out.fileHandleForReading.readabilityHandler = { buffer.append($0.availableData, error: false) }
                err.fileHandleForReading.readabilityHandler = { buffer.append($0.availableData, error: true) }

                let killer = DispatchWorkItem { if process.isRunning { process.terminate() } }
                DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: killer)
                process.waitUntilExit()
                killer.cancel()
                // Give the handlers a moment to deliver the final chunk, then detach.
                Thread.sleep(forTimeInterval: 0.05)
                out.fileHandleForReading.readabilityHandler = nil
                err.fileHandleForReading.readabilityHandler = nil
                let (stdoutData, stderrData) = buffer.snapshot()

                continuation.resume(returning: Output(
                    status: process.terminationStatus,
                    stdout: String(decoding: stdoutData, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines),
                    stderr: String(decoding: stderrData, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
                ))
            }
        }
    }
}

private final class OutputBuffer: @unchecked Sendable {
    private let lock = NSLock()
    private var out = Data()
    private var err = Data()

    func append(_ data: Data, error: Bool) {
        guard !data.isEmpty else { return }
        lock.lock(); defer { lock.unlock() }
        if error { err.append(data) } else { out.append(data) }
    }

    func snapshot() -> (Data, Data) {
        lock.lock(); defer { lock.unlock() }
        return (out, err)
    }
}

/// Reads Finder state through AppleScript (asks for Automation permission on first use).
public enum FinderBridge {
    public static func currentFolder() async -> String {
        let script = """
        tell application "Finder"
            if (count of Finder windows) is 0 then return POSIX path of (desktop as alias)
            return POSIX path of (target of front Finder window as alias)
        end tell
        """
        return await ScriptRunner.appleScript(script, environment: [:]).stdout
    }

    public static func selectedPaths() async -> String {
        let script = """
        tell application "Finder"
            set out to ""
            repeat with i in (get selection)
                set out to out & POSIX path of (i as alias) & linefeed
            end repeat
            return out
        end tell
        """
        return await ScriptRunner.appleScript(script, environment: [:]).stdout
    }
}
