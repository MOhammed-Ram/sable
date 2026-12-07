import Foundation

public struct PersistedDocument: Codable, Sendable {
    public let fileURLPath: String?
    public let untitledTitle: String
    public let content: String? // Stored for unsaved scratchpads OR dirty buffers (Hot Exit!)
    public let languageRaw: String
    public let cursorLine: Int
    public let cursorColumn: Int
    public let tabWidth: Int
    public let useSpaces: Bool
}

public struct PersistedPane: Codable, Sendable {
    public let tabs: [PersistedDocument]
    public let activeTabIndex: Int
}

public struct PersistedSession: Codable, Sendable {
    public let rootFolderPath: String?
    public let recentFolders: [String]
    public let recentFiles: [String]
    public let splitLayoutRaw: String
    public let activePaneIndex: Int
    public let primaryPane: PersistedPane
    public let secondaryPane: PersistedPane
}

public enum SessionStore {
    public static var sessionURL: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        let dir = appSupport.appendingPathComponent("Sable", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("session.json")
    }

    public static func save(_ session: PersistedSession, to url: URL? = nil) {
        let target = url ?? sessionURL
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(session) else { return }
        try? data.write(to: target, options: .atomic)
    }

    public static func load(from url: URL? = nil) -> PersistedSession? {
        let target = url ?? sessionURL
        guard let data = try? Data(contentsOf: target) else { return nil }
        return try? JSONDecoder().decode(PersistedSession.self, from: data)
    }
}
