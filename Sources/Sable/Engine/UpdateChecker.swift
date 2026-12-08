import AppKit
import CryptoKit
import Foundation
import Observation

public struct ReleaseUpdateInfo: Equatable, Sendable {
    public let version: String          // e.g. "1.1.0"
    public let tagName: String          // e.g. "v1.1.0"
    public let title: String
    public let notes: String
    public let releasePageURL: URL
    public let zipAssetURL: URL?
    public let zipAssetName: String?
    public let checksumAssetURL: URL?
}

public enum UpdateCheckStatus: Equatable, Sendable {
    case idle
    case checking
    case upToDate(currentVersion: String)
    case available(ReleaseUpdateInfo)
    case downloading(progress: Double, message: String)
    case readyToRelaunch
    case failed(String)
}

@MainActor
@Observable
public final class UpdateChecker {
    public static let shared = UpdateChecker()

    public static let repoSlug = "MOhammed-Ram/sable"
    private static let lastCheckKey = "sable.lastUpdateCheckTimestamp"
    private static let autoCheckKey = "sable.autoCheckUpdates"
    private static let checkIntervalSeconds: TimeInterval = 24 * 60 * 60

    public var status: UpdateCheckStatus = .idle
    public var availableUpdate: ReleaseUpdateInfo? = nil
    public var showUpdateSheet: Bool = false
    public var dismissedBannerVersion: String? = nil

    public var autoCheckEnabled: Bool = true {
        didSet { UserDefaults.standard.set(autoCheckEnabled, forKey: Self.autoCheckKey) }
    }

    public var currentVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.1.1"
    }

    public var currentBuildNumber: String {
        Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
    }

    public var shouldShowBanner: Bool {
        guard let update = availableUpdate else { return false }
        return dismissedBannerVersion != update.version
    }

    private init() {
        let ud = UserDefaults.standard
        if ud.object(forKey: Self.autoCheckKey) != nil {
            self.autoCheckEnabled = ud.bool(forKey: Self.autoCheckKey)
        }
    }

    // MARK: - SemVer & Checksum Helpers (Pure & Unit-Tested)

    public static func normalizedVersion(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("v") || s.hasPrefix("V") {
            s.removeFirst()
        }
        // Strip pre-release/build suffix for core numeric comparison
        if let dash = s.firstIndex(of: "-") { s = String(s[..<dash]) }
        if let plus = s.firstIndex(of: "+") { s = String(s[..<plus]) }
        return s
    }

    public static func isVersion(_ candidate: String, newerThan current: String) -> Bool {
        let a = normalizedVersion(candidate).split(separator: ".").map { Int($0) ?? 0 }
        let b = normalizedVersion(current).split(separator: ".").map { Int($0) ?? 0 }
        let count = max(a.count, b.count)
        for i in 0..<count {
            let av = i < a.count ? a[i] : 0
            let bv = i < b.count ? b[i] : 0
            if av != bv { return av > bv }
        }
        return false
    }

    public static func expectedSHA256(forFileName fileName: String, in checksumText: String) -> String? {
        for rawLine in checksumText.components(separatedBy: .newlines) {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { continue }
            let parts = trimmed.split(whereSeparator: { $0 == " " || $0 == "\t" })
            guard parts.count >= 2 else { continue }
            let hash = String(parts[0]).lowercased()
            let name = String(parts[1]).trimmingCharacters(in: CharacterSet(charactersIn: "*"))
            if name == fileName && hash.count == 64 {
                return hash
            }
        }
        return nil
    }

    public static func sha256Hex(of data: Data) -> String {
        let digest = SHA256.hash(data: data)
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    // MARK: - GitHub Releases API Check

    public func checkAutomaticallyIfDue() {
        guard autoCheckEnabled else { return }
        let last = UserDefaults.standard.double(forKey: Self.lastCheckKey)
        if last > 0 && Date().timeIntervalSince1970 - last < Self.checkIntervalSeconds {
            return
        }
        Task {
            await checkForUpdates(userInitiated: false)
        }
    }

    public func checkForUpdates(userInitiated: Bool) async {
        status = .checking
        if userInitiated {
            showUpdateSheet = true
        }

        guard let url = URL(string: "https://api.github.com/repos/\(Self.repoSlug)/releases/latest") else {
            status = .failed("Invalid releases URL.")
            return
        }

        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("Sable/\(currentVersion)", forHTTPHeaderField: "User-Agent")

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            if let http = response as? HTTPURLResponse, http.statusCode != 200 {
                if userInitiated {
                    status = .failed("GitHub API returned HTTP \(http.statusCode).")
                } else {
                    status = .idle
                }
                return
            }

            let decoded = try JSONDecoder().decode(GitHubReleaseResponse.self, from: data)
            UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: Self.lastCheckKey)

            let latestVersion = Self.normalizedVersion(decoded.tagName)
            let zipAsset = decoded.assets.first(where: { $0.name.hasSuffix(".zip") })
            let checksumAsset = decoded.assets.first(where: { $0.name.lowercased().contains("sha256") })

            let info = ReleaseUpdateInfo(
                version: latestVersion,
                tagName: decoded.tagName,
                title: decoded.name.isEmpty ? "Sable \(decoded.tagName)" : decoded.name,
                notes: decoded.body,
                releasePageURL: URL(string: decoded.htmlUrl) ?? URL(string: "https://github.com/\(Self.repoSlug)/releases/latest")!,
                zipAssetURL: zipAsset.flatMap { URL(string: $0.browserDownloadUrl) },
                zipAssetName: zipAsset?.name,
                checksumAssetURL: checksumAsset.flatMap { URL(string: $0.browserDownloadUrl) }
            )

            if Self.isVersion(latestVersion, newerThan: currentVersion) {
                availableUpdate = info
                status = .available(info)
            } else {
                availableUpdate = nil
                status = .upToDate(currentVersion: currentVersion)
            }
        } catch {
            if userInitiated {
                status = .failed(error.localizedDescription)
            } else {
                status = .idle
            }
        }
    }

    // MARK: - Download, Verify SHA-256, Install & Relaunch

    public func downloadAndInstall(_ update: ReleaseUpdateInfo) async {
        guard let zipURL = update.zipAssetURL, let zipName = update.zipAssetName else {
            NSWorkspace.shared.open(update.releasePageURL)
            return
        }

        status = .downloading(progress: 0.15, message: "Downloading \(zipName)…")

        do {
            let (zipData, response) = try await URLSession.shared.data(from: zipURL)
            if let http = response as? HTTPURLResponse, http.statusCode != 200 {
                status = .failed("Download failed (HTTP \(http.statusCode)).")
                return
            }

            // Verify SHA-256 checksum if SHA256SUMS.txt is attached to the release
            if let checksumURL = update.checksumAssetURL {
                status = .downloading(progress: 0.65, message: "Verifying SHA-256 checksum…")
                if let (sumData, _) = try? await URLSession.shared.data(from: checksumURL),
                   let sumText = String(data: sumData, encoding: .utf8),
                   let expected = Self.expectedSHA256(forFileName: zipName, in: sumText) {
                    let actual = Self.sha256Hex(of: zipData)
                    guard actual == expected else {
                        status = .failed("SHA-256 verification failed. Update aborted.")
                        return
                    }
                }
            }

            status = .downloading(progress: 0.82, message: "Extracting Sable.app…")

            let stageDir = URL(fileURLWithPath: NSTemporaryDirectory())
                .appendingPathComponent("sable-update-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: stageDir, withIntermediateDirectories: true)

            let zipFile = stageDir.appendingPathComponent(zipName)
            try zipData.write(to: zipFile)

            let extractDir = stageDir.appendingPathComponent("extracted", isDirectory: true)
            try FileManager.default.createDirectory(at: extractDir, withIntermediateDirectories: true)

            let ditto = Process()
            ditto.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
            ditto.arguments = ["-xk", zipFile.path, extractDir.path]
            try ditto.run()
            ditto.waitUntilExit()

            let extractedApp = extractDir.appendingPathComponent("Sable.app")
            guard ditto.terminationStatus == 0, FileManager.default.fileExists(atPath: extractedApp.path) else {
                status = .failed("Could not extract Sable.app from update archive.")
                return
            }

            // Target install path: current .app bundle if running from .app, otherwise /Applications/Sable.app
            let targetAppURL: URL = {
                let bundleURL = Bundle.main.bundleURL
                if bundleURL.pathExtension == "app" && FileManager.default.isWritableFile(atPath: bundleURL.deletingLastPathComponent().path) {
                    return bundleURL
                }
                return URL(fileURLWithPath: "/Applications/Sable.app")
            }()

            status = .downloading(progress: 0.95, message: "Installing and relaunching…")

            // Launch detached helper script that waits for this PID to exit, swaps the bundle, and reopens Sable
            let pid = ProcessInfo.processInfo.processIdentifier
            let helperScript = stageDir.appendingPathComponent("apply_update.sh")
            let scriptBody = """
            #!/usr/bin/env bash
            set -e
            while kill -0 \(pid) 2>/dev/null; do sleep 0.2; done
            rm -rf \(TerminalSession.shellQuote(targetAppURL.path))
            mv \(TerminalSession.shellQuote(extractedApp.path)) \(TerminalSession.shellQuote(targetAppURL.path))
            xattr -cr \(TerminalSession.shellQuote(targetAppURL.path)) 2>/dev/null || true
            open \(TerminalSession.shellQuote(targetAppURL.path))
            rm -rf \(TerminalSession.shellQuote(stageDir.path))
            """
            try scriptBody.write(to: helperScript, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: helperScript.path)

            let launcher = Process()
            launcher.executableURL = URL(fileURLWithPath: "/bin/bash")
            launcher.arguments = [helperScript.path]
            try launcher.run()

            status = .readyToRelaunch
            NSApp.terminate(nil)
        } catch {
            status = .failed("Update failed: \(error.localizedDescription)")
        }
    }

    private struct GitHubReleaseResponse: Decodable {
        let tagName: String
        let name: String
        let body: String
        let htmlUrl: String
        let assets: [Asset]

        enum CodingKeys: String, CodingKey {
            case tagName = "tag_name"
            case name
            case body
            case htmlUrl = "html_url"
            case assets
        }

        struct Asset: Decodable {
            let name: String
            let browserDownloadUrl: String

            enum CodingKeys: String, CodingKey {
                case name
                case browserDownloadUrl = "browser_download_url"
            }
        }
    }
}
