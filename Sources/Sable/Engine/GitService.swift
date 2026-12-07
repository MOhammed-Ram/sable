import Foundation

public enum GitLineStatus: Equatable, Sendable {
    case added
    case modified
    case deleted
}

public enum GitFileBadge: String, Equatable, Sendable {
    case modified = "M"
    case added = "A"
    case untracked = "U"
    case deleted = "D"
}

public struct GitWorkspaceSnapshot: Equatable, Sendable {
    public let branch: String?
    public let branches: [String]
    public let fileBadges: [String: GitFileBadge] // standardized path -> badge

    public static let empty = GitWorkspaceSnapshot(branch: nil, branches: [], fileBadges: [:])
}

public struct GitCommandOutcome: Equatable, Sendable {
    public let success: Bool
    public let message: String
}

public enum GitService {

    public static func fetchWorkspaceSnapshot(in rootURL: URL) async -> GitWorkspaceSnapshot {
        await Task.detached(priority: .utility) {
            guard let branchRaw = runGit(["rev-parse", "--abbrev-ref", "HEAD"], cwd: rootURL) else {
                return .empty
            }
            let branch = branchRaw.trimmingCharacters(in: .whitespacesAndNewlines)

            var branches: [String] = []
            if let branchListRaw = runGit(["for-each-ref", "--format=%(refname:short)", "refs/heads/"], cwd: rootURL) {
                branches = branchListRaw
                    .components(separatedBy: "\n")
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { !$0.isEmpty }
                    .sorted()
            }

            var badges: [String: GitFileBadge] = [:]

            if let statusOut = runGit(["status", "--porcelain"], cwd: rootURL) {
                for line in statusOut.components(separatedBy: "\n") where line.count >= 4 {
                    let code = String(line.prefix(2))
                    let relPath = String(line.dropFirst(3)).trimmingCharacters(in: CharacterSet(charactersIn: "\""))
                    let fullPath = rootURL.appendingPathComponent(relPath).standardizedFileURL.path
                    if code == "??" {
                        badges[fullPath] = .untracked
                    } else if code.contains("A") {
                        badges[fullPath] = .added
                    } else if code.contains("D") {
                        badges[fullPath] = .deleted
                    } else if code.contains("M") || code.contains("R") {
                        badges[fullPath] = .modified
                    }
                }
            }
            return GitWorkspaceSnapshot(branch: branch.isEmpty ? nil : branch, branches: branches, fileBadges: badges)
        }.value
    }

    public static func checkoutBranch(_ name: String, in rootURL: URL) async -> GitCommandOutcome {
        await Task.detached(priority: .userInitiated) {
            runGitWithStatus(["checkout", name], cwd: rootURL)
        }.value
    }

    public static func createAndCheckoutBranch(_ name: String, in rootURL: URL) async -> GitCommandOutcome {
        await Task.detached(priority: .userInitiated) {
            runGitWithStatus(["checkout", "-b", name], cwd: rootURL)
        }.value
    }

    public static func fetchRemote(in rootURL: URL) async -> GitCommandOutcome {
        await Task.detached(priority: .userInitiated) {
            runGitWithStatus(["fetch", "--all", "--prune"], cwd: rootURL)
        }.value
    }

    public static func pullCurrentBranch(in rootURL: URL) async -> GitCommandOutcome {
        await Task.detached(priority: .userInitiated) {
            runGitWithStatus(["pull", "--ff-only"], cwd: rootURL)
        }.value
    }

    public static func fetchLineDiff(for fileURL: URL) async -> [Int: GitLineStatus] {
        await Task.detached(priority: .utility) {
            let dir = fileURL.deletingLastPathComponent()
            guard let diffOut = runGit(["diff", "-U0", "--no-color", "HEAD", "--", fileURL.lastPathComponent], cwd: dir) else {
                return [:]
            }
            return parseUnifiedZeroDiff(diffOut)
        }.value
    }

    /// Parses `git diff -U0` hunk headers (`@@ -oldStart,oldCount +newStart,newCount @@`)
    /// into 1-based line numbers for gutter diff indicators.
    public static func parseUnifiedZeroDiff(_ diffOutput: String) -> [Int: GitLineStatus] {
        guard !diffOutput.isEmpty else { return [:] }
        guard let regex = try? NSRegularExpression(pattern: "^@@ -(\\d+)(?:,(\\d+))? \\+(\\d+)(?:,(\\d+))? @@", options: [.anchorsMatchLines]) else {
            return [:]
        }

        var result: [Int: GitLineStatus] = [:]
        let ns = diffOutput as NSString
        let matches = regex.matches(in: diffOutput, range: NSRange(location: 0, length: ns.length))

        for m in matches {
            let oldCount: Int = {
                let r = m.range(at: 2)
                return r.location != NSNotFound ? (Int(ns.substring(with: r)) ?? 1) : 1
            }()
            let newStart = Int(ns.substring(with: m.range(at: 3))) ?? 1
            let newCount: Int = {
                let r = m.range(at: 4)
                return r.location != NSNotFound ? (Int(ns.substring(with: r)) ?? 1) : 1
            }()

            if newCount == 0 {
                // Pure deletion right after newStart
                result[max(1, newStart)] = .deleted
            } else if oldCount == 0 {
                for line in newStart..<(newStart + newCount) {
                    result[line] = .added
                }
            } else {
                for line in newStart..<(newStart + newCount) {
                    result[line] = .modified
                }
            }
        }
        return result
    }

    private static func runGitWithStatus(_ args: [String], cwd: URL) -> GitCommandOutcome {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        process.arguments = args
        process.currentDirectoryURL = cwd

        let stdout = Pipe()
        let stderr = Pipe()
        process.standardOutput = stdout
        process.standardError = stderr

        do {
            try process.run()
            process.waitUntilExit()
            let outStr = String(data: stdout.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            let errStr = String(data: stderr.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            let combined = (errStr.isEmpty ? outStr : errStr).trimmingCharacters(in: .whitespacesAndNewlines)
            return GitCommandOutcome(success: process.terminationStatus == 0, message: combined)
        } catch {
            return GitCommandOutcome(success: false, message: error.localizedDescription)
        }
    }

    private static func runGit(_ args: [String], cwd: URL) -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        process.arguments = args
        process.currentDirectoryURL = cwd

        let stdout = Pipe()
        let stderr = Pipe()
        process.standardOutput = stdout
        process.standardError = stderr

        do {
            try process.run()
            process.waitUntilExit()
            guard process.terminationStatus == 0 else { return nil }
            let data = stdout.fileHandleForReading.readDataToEndOfFile()
            return String(data: data, encoding: .utf8)
        } catch {
            return nil
        }
    }
}
