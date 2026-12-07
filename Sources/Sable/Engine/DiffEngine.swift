import Foundation

public enum DiffLineKind: Equatable, Sendable {
    case unchanged
    case added
    case removed
    case modified
}

public struct SideBySideDiffRow: Identifiable, Equatable, Sendable {
    public let id: Int
    public let leftLineNumber: Int?
    public let leftText: String
    public let rightLineNumber: Int?
    public let rightText: String
    public let kind: DiffLineKind
}

public struct DiffResult: Equatable, Sendable {
    public let rows: [SideBySideDiffRow]
    public let addedCount: Int
    public let removedCount: Int
    public let modifiedCount: Int
}

public enum DiffEngine {
    /// Computes an aligned side-by-side line diff using Myers/LCS dynamic programming
    /// with a fast fallback for very large files.
    public static func diff(left: String, right: String) -> DiffResult {
        let a = left.components(separatedBy: "\n")
        let b = right.components(separatedBy: "\n")

        // Cap exact O(N*M) LCS to reasonable size; fall back to greedy lookahead for huge files
        let ops: [(DiffOp)]
        if a.count * b.count <= 2_500_000 {
            ops = lcsDiff(a, b)
        } else {
            ops = fastLinearDiff(a, b)
        }

        // Pair adjacent removed + added runs into `.modified` rows side by side
        var rows: [SideBySideDiffRow] = []
        var addedCount = 0
        var removedCount = 0
        var modifiedCount = 0
        var rowID = 0

        var i = 0
        while i < ops.count {
            switch ops[i] {
            case .equal(let li, let ri, let text):
                rows.append(SideBySideDiffRow(
                    id: rowID,
                    leftLineNumber: li + 1,
                    leftText: text,
                    rightLineNumber: ri + 1,
                    rightText: text,
                    kind: .unchanged
                ))
                rowID += 1
                i += 1

            case .delete, .insert:
                var deletes: [(Int, String)] = []
                var inserts: [(Int, String)] = []
                while i < ops.count {
                    switch ops[i] {
                    case .delete(let li, let text):
                        deletes.append((li, text))
                        i += 1
                    case .insert(let ri, let text):
                        inserts.append((ri, text))
                        i += 1
                    case .equal:
                        break
                    }
                    if i < ops.count, case .equal = ops[i] { break }
                }

                let pairCount = min(deletes.count, inserts.count)
                for p in 0..<pairCount {
                    rows.append(SideBySideDiffRow(
                        id: rowID,
                        leftLineNumber: deletes[p].0 + 1,
                        leftText: deletes[p].1,
                        rightLineNumber: inserts[p].0 + 1,
                        rightText: inserts[p].1,
                        kind: .modified
                    ))
                    modifiedCount += 1
                    rowID += 1
                }
                if deletes.count > pairCount {
                    for d in pairCount..<deletes.count {
                        rows.append(SideBySideDiffRow(
                            id: rowID,
                            leftLineNumber: deletes[d].0 + 1,
                            leftText: deletes[d].1,
                            rightLineNumber: nil,
                            rightText: "",
                            kind: .removed
                        ))
                        removedCount += 1
                        rowID += 1
                    }
                }
                if inserts.count > pairCount {
                    for ins in pairCount..<inserts.count {
                        rows.append(SideBySideDiffRow(
                            id: rowID,
                            leftLineNumber: nil,
                            leftText: "",
                            rightLineNumber: inserts[ins].0 + 1,
                            rightText: inserts[ins].1,
                            kind: .added
                        ))
                        addedCount += 1
                        rowID += 1
                    }
                }
            }
        }

        return DiffResult(rows: rows, addedCount: addedCount, removedCount: removedCount, modifiedCount: modifiedCount)
    }

    private enum DiffOp {
        case equal(Int, Int, String)
        case delete(Int, String)
        case insert(Int, String)
    }

    private static func lcsDiff(_ a: [String], _ b: [String]) -> [DiffOp] {
        let m = a.count
        let n = b.count
        var dp = Array(repeating: Array(repeating: 0, count: n + 1), count: m + 1)

        for i in stride(from: m - 1, through: 0, by: -1) {
            for j in stride(from: n - 1, through: 0, by: -1) {
                if a[i] == b[j] {
                    dp[i][j] = dp[i + 1][j + 1] + 1
                } else {
                    dp[i][j] = max(dp[i + 1][j], dp[i][j + 1])
                }
            }
        }

        var ops: [DiffOp] = []
        var i = 0
        var j = 0
        while i < m && j < n {
            if a[i] == b[j] {
                ops.append(.equal(i, j, a[i]))
                i += 1
                j += 1
            } else if dp[i + 1][j] >= dp[i][j + 1] {
                ops.append(.delete(i, a[i]))
                i += 1
            } else {
                ops.append(.insert(j, b[j]))
                j += 1
            }
        }
        while i < m {
            ops.append(.delete(i, a[i]))
            i += 1
        }
        while j < n {
            ops.append(.insert(j, b[j]))
            j += 1
        }
        return ops
    }

    private static func fastLinearDiff(_ a: [String], _ b: [String]) -> [DiffOp] {
        var ops: [DiffOp] = []
        var i = 0
        var j = 0
        let window = 32
        while i < a.count && j < b.count {
            if a[i] == b[j] {
                ops.append(.equal(i, j, a[i]))
                i += 1
                j += 1
            } else {
                var foundA: Int?
                for k in 1...min(window, a.count - 1 - i) where a[i + k] == b[j] {
                    foundA = k
                    break
                }
                var foundB: Int?
                for k in 1...min(window, b.count - 1 - j) where b[j + k] == a[i] {
                    foundB = k
                    break
                }
                if let fa = foundA, (foundB == nil || fa <= foundB!) {
                    for _ in 0..<fa { ops.append(.delete(i, a[i])); i += 1 }
                } else if let fb = foundB {
                    for _ in 0..<fb { ops.append(.insert(j, b[j])); j += 1 }
                } else {
                    ops.append(.delete(i, a[i]))
                    ops.append(.insert(j, b[j]))
                    i += 1
                    j += 1
                }
            }
        }
        while i < a.count { ops.append(.delete(i, a[i])); i += 1 }
        while j < b.count { ops.append(.insert(j, b[j])); j += 1 }
        return ops
    }
}
