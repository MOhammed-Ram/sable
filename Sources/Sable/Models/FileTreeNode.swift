import Foundation

public struct FileTreeNode: Identifiable, Hashable, Sendable {
    public let id: URL
    public let url: URL
    public let name: String
    public let isDirectory: Bool
    public var children: [FileTreeNode]?

    public init(url: URL, isDirectory: Bool, children: [FileTreeNode]? = nil) {
        self.id = url
        self.url = url
        self.name = url.lastPathComponent
        self.isDirectory = isDirectory
        self.children = children
    }

    public static let ignoredNames: Set<String> = [
        ".git", ".DS_Store", "node_modules", ".build", ".swiftpm",
        "DerivedData", "target", "__pycache__", ".venv", "dist", ".next"
    ]

    public static func loadDirectory(at url: URL, maxDepth: Int = 5, currentDepth: Int = 0) -> [FileTreeNode] {
        guard currentDepth <= maxDepth else { return [] }
        let fm = FileManager.default
        guard let entries = try? fm.contentsOfDirectory(
            at: url,
            includingPropertiesForKeys: [.isDirectoryKey, .isHiddenKey],
            options: [.skipsPackageDescendants]
        ) else {
            return []
        }

        var nodes: [FileTreeNode] = []
        for entry in entries {
            let name = entry.lastPathComponent
            if ignoredNames.contains(name) { continue }
            let values = try? entry.resourceValues(forKeys: [.isDirectoryKey])
            let isDir = values?.isDirectory ?? false
            if isDir {
                let kids = currentDepth < maxDepth ? loadDirectory(at: entry, maxDepth: maxDepth, currentDepth: currentDepth + 1) : nil
                nodes.append(FileTreeNode(url: entry, isDirectory: true, children: kids))
            } else {
                nodes.append(FileTreeNode(url: entry, isDirectory: false, children: nil))
            }
        }

        nodes.sort { lhs, rhs in
            if lhs.isDirectory != rhs.isDirectory {
                return lhs.isDirectory && !rhs.isDirectory
            }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
        return nodes
    }

    public static func collectAllFiles(under rootURL: URL, limit: Int = 5000) -> [URL] {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(
            at: rootURL,
            includingPropertiesForKeys: [.isDirectoryKey, .isRegularFileKey],
            options: [.skipsPackageDescendants]
        ) else {
            return []
        }

        var files: [URL] = []
        for case let fileURL as URL in enumerator {
            let name = fileURL.lastPathComponent
            if ignoredNames.contains(name) {
                enumerator.skipDescendants()
                continue
            }
            let values = try? fileURL.resourceValues(forKeys: [.isRegularFileKey])
            if values?.isRegularFile == true {
                files.append(fileURL)
                if files.count >= limit { break }
            }
        }
        return files
    }
}
