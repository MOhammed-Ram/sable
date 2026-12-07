import Darwin
import Foundation
import Observation

/// Manages a live interactive macOS shell inside a real POSIX pseudo-terminal (`forkpty`).
@MainActor
@Observable
public final class TerminalSession: Identifiable {
    public let id = UUID()
    public var title: String
    public var workingDirectory: URL
    public var isRunning: Bool = false
    public var outputRevision: Int = 0

    @ObservationIgnored
    public let buffer = ANSITerminalBuffer()

    @ObservationIgnored
    private var masterFD: Int32 = -1
    @ObservationIgnored
    private var childPID: pid_t = 0
    @ObservationIgnored
    private var readSource: DispatchSourceRead?
    @ObservationIgnored
    private let ioQueue = DispatchQueue(label: "com.sable.pty", qos: .userInitiated)

    public init(title: String = "zsh", workingDirectory: URL) {
        self.title = title
        self.workingDirectory = workingDirectory
    }

    deinit {
        // Ensure PTY resources are closed cleanly
        if let src = readSource {
            src.cancel()
        } else if masterFD >= 0 {
            Darwin.close(masterFD)
        }
        if childPID > 0 {
            Darwin.kill(childPID, SIGHUP)
        }
    }

    public func start(cols: UInt16 = 100, rows: UInt16 = 24) {
        guard !isRunning else { return }

        // Snapshot mode uses a clean, config-free zsh so screenshots never show personal prompts
        let cleanShell = SnapshotDirector.isActive
        let shellPath = cleanShell ? "/bin/zsh" : (ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/zsh")
        let shellName = URL(fileURLWithPath: shellPath).lastPathComponent
        self.title = shellName

        // Prepare C strings BEFORE forkpty so child only executes async-signal-safe calls
        let cShell = strdup(shellPath)
        let cArg0 = strdup(cleanShell ? shellName : "-" + shellName) // login interactive shell so PATH/zshrc load cleanly
        let cArg1: UnsafeMutablePointer<CChar>? = cleanShell ? strdup("-f") : nil
        let cPS1: UnsafeMutablePointer<CChar>? = cleanShell ? strdup("PS1=%F{cyan}%1~%f %F{magenta}>%f ") : nil
        let cCwd = strdup(workingDirectory.path)
        let cTerm = strdup("TERM=xterm-256color")
        let cColorTerm = strdup("COLORTERM=truecolor")
        let cLang = strdup("LANG=en_US.UTF-8")

        var win = winsize(ws_row: rows, ws_col: cols, ws_xpixel: 0, ws_ypixel: 0)
        var fd: Int32 = -1
        let pid = forkpty(&fd, nil, nil, &win)

        if pid == 0 {
            // Child process — async-signal-safe C calls only
            if let cCwd { _ = Darwin.chdir(cCwd) }
            if let cTerm { _ = Darwin.putenv(cTerm) }
            if let cColorTerm { _ = Darwin.putenv(cColorTerm) }
            if let cLang { _ = Darwin.putenv(cLang) }
            if let cPS1 { _ = Darwin.putenv(cPS1) }

            var argv: [UnsafeMutablePointer<CChar>?] = cArg1 != nil ? [cArg0, cArg1, nil] : [cArg0, nil]
            if let cShell {
                Darwin.execv(cShell, &argv)
            }
            Darwin._exit(127)
        }

        // Parent cleanup of C copies
        free(cShell)
        free(cArg0)
        free(cArg1)
        free(cPS1)
        free(cCwd)
        free(cTerm)
        free(cColorTerm)
        free(cLang)

        guard pid > 0, fd >= 0 else {
            buffer.feed("Failed to launch shell (\(shellPath)).\r\n")
            outputRevision += 1
            return
        }

        // Non-blocking reads on master PTY
        let flags = fcntl(fd, F_GETFL)
        _ = fcntl(fd, F_SETFL, flags | O_NONBLOCK)

        self.masterFD = fd
        self.childPID = pid
        self.isRunning = true

        let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: ioQueue)
        source.setEventHandler { [weak self] in
            var chunk = [UInt8](repeating: 0, count: 8192)
            let count = Darwin.read(fd, &chunk, chunk.count)
            if count > 0 {
                let data = Data(chunk[0..<count])
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.buffer.feed(data)
                    if let dir = self.buffer.reportedDirectory {
                        self.workingDirectory = URL(fileURLWithPath: dir)
                    }
                    self.outputRevision += 1
                }
            } else if count == 0 || (count < 0 && errno != EAGAIN && errno != EINTR) {
                source.cancel()
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.isRunning = false
                    self.buffer.feed("\r\n[Process exited]\r\n")
                    self.outputRevision += 1
                }
            }
        }
        source.setCancelHandler {
            Darwin.close(fd)
        }
        self.readSource = source
        source.resume()
    }

    public func stop() {
        if let src = readSource {
            src.cancel()
            readSource = nil
        } else if masterFD >= 0 {
            Darwin.close(masterFD)
        }
        masterFD = -1
        if childPID > 0 {
            Darwin.kill(childPID, SIGHUP)
            var status: Int32 = 0
            _ = Darwin.waitpid(childPID, &status, WNOHANG)
            childPID = 0
        }
        isRunning = false
    }

    public func restart() {
        stop()
        buffer.clear()
        outputRevision += 1
        start()
    }

    public func clear() {
        buffer.clear()
        outputRevision += 1
        if isRunning {
            sendBytes([0x0C]) // Ctrl+L to redraw prompt cleanly
        }
    }

    public func sendText(_ text: String) {
        guard isRunning, masterFD >= 0, let data = text.data(using: .utf8) else { return }
        let fd = masterFD
        ioQueue.async {
            data.withUnsafeBytes { rawBuf in
                guard let base = rawBuf.baseAddress else { return }
                var written = 0
                while written < data.count {
                    let n = Darwin.write(fd, base.advanced(by: written), data.count - written)
                    if n <= 0 { break }
                    written += n
                }
            }
        }
    }

    public func sendBytes(_ bytes: [UInt8]) {
        guard isRunning, masterFD >= 0, !bytes.isEmpty else { return }
        let fd = masterFD
        ioQueue.async {
            bytes.withUnsafeBufferPointer { buf in
                guard let base = buf.baseAddress else { return }
                _ = Darwin.write(fd, base, buf.count)
            }
        }
    }

    public func runCommand(_ command: String) {
        if !isRunning {
            start()
        }
        sendText(command + "\n")
    }

    public func resize(cols: Int, rows: Int) {
        guard isRunning, masterFD >= 0 else { return }
        var win = winsize(
            ws_row: UInt16(max(4, min(500, rows))),
            ws_col: UInt16(max(20, min(500, cols))),
            ws_xpixel: 0,
            ws_ypixel: 0
        )
        _ = ioctl(masterFD, TIOCSWINSZ, &win)
    }

    /// Computes a ready-to-run shell command for common script & code file types (`⌘B`).
    public static func runCommandForFile(at url: URL) -> String? {
        let escaped = shellQuote(url.path)
        switch url.pathExtension.lowercased() {
        case "py":
            return "python3 \(escaped)"
        case "js", "mjs", "cjs":
            return "node \(escaped)"
        case "ts", "mts":
            return "npx tsx \(escaped)"
        case "sh", "bash":
            return "bash \(escaped)"
        case "zsh":
            return "zsh \(escaped)"
        case "swift":
            return "swift \(escaped)"
        case "go":
            return "go run \(escaped)"
        case "rs":
            return "rustc \(escaped) -o /tmp/sable_rs_bin && /tmp/sable_rs_bin"
        case "rb":
            return "ruby \(escaped)"
        case "c":
            return "clang \(escaped) -o /tmp/sable_c_bin && /tmp/sable_c_bin"
        case "cpp", "cc", "cxx":
            return "clang++ -std=c++20 \(escaped) -o /tmp/sable_cpp_bin && /tmp/sable_cpp_bin"
        default:
            // If file is executable on disk, run it directly
            if FileManager.default.isExecutableFile(atPath: url.path) {
                return escaped
            }
            return nil
        }
    }

    public static func runnerLabel(for url: URL?, language: SyntaxLanguage) -> String? {
        if let url {
            switch url.pathExtension.lowercased() {
            case "py": return "Run Python"
            case "js", "mjs", "cjs": return "Run Node"
            case "ts", "mts": return "Run TypeScript"
            case "sh", "bash": return "Run Bash"
            case "zsh": return "Run Zsh"
            case "swift": return "Run Swift"
            case "go": return "Run Go"
            case "rs": return "Run Rust"
            case "rb": return "Run Ruby"
            case "c": return "Run C"
            case "cpp", "cc", "cxx": return "Run C++"
            default:
                if FileManager.default.isExecutableFile(atPath: url.path) {
                    return "Run Executable"
                }
                return nil
            }
        }
        switch language {
        case .python: return "Run Python"
        case .javascript: return "Run Node"
        case .typescript: return "Run TypeScript"
        case .shell: return "Run Shell"
        case .swift: return "Run Swift"
        case .go: return "Run Go"
        case .rust: return "Run Rust"
        case .c: return "Run C"
        default: return nil
        }
    }

    public static func shellQuote(_ path: String) -> String {
        "'" + path.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}
