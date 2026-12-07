import Foundation

public struct FuzzyMatchResult: Equatable, Sendable {
    public let score: Int
    public let matchedIndices: [Int]

    public init(score: Int, matchedIndices: [Int]) {
        self.score = score
        self.matchedIndices = matchedIndices
    }
}

public enum FuzzyMatcher {
    /// Sublime-inspired subsequence fuzzy matching.
    /// Rewards consecutive matches, path separators, camelCase humps, and basename matches.
    public static func match(query: String, target: String) -> FuzzyMatchResult? {
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty {
            return FuzzyMatchResult(score: 0, matchedIndices: [])
        }

        let queryChars = Array(trimmed.lowercased())
        let targetChars = Array(target)
        let lowerTarget = Array(target.lowercased())

        guard queryChars.count <= targetChars.count else { return nil }

        // Quick feasibility check
        var qi = 0
        for ti in 0..<lowerTarget.count where qi < queryChars.count {
            if lowerTarget[ti] == queryChars[qi] {
                qi += 1
            }
        }
        guard qi == queryChars.count else { return nil }

        // Find last path separator to reward basename hits
        let lastSlashIndex = targetChars.lastIndex(of: "/") ?? -1

        // Greedy forward + boundary-aware best subsequence via DP for short queries,
        // falling back to smart greedy for very long targets.
        if targetChars.count <= 256 && queryChars.count <= 64 {
            return dpMatch(queryChars: queryChars, targetChars: targetChars, lowerTarget: lowerTarget, lastSlashIndex: lastSlashIndex)
        } else {
            return greedyMatch(queryChars: queryChars, targetChars: targetChars, lowerTarget: lowerTarget, lastSlashIndex: lastSlashIndex)
        }
    }

    private static func isBoundary(at index: Int, in chars: [Character]) -> Bool {
        if index == 0 { return true }
        let prev = chars[index - 1]
        let curr = chars[index]
        if prev == "/" || prev == "_" || prev == "-" || prev == "." || prev == " " || prev == ":" {
            return true
        }
        if prev.isLowercase && curr.isUppercase {
            return true
        }
        return false
    }

    private static func dpMatch(
        queryChars: [Character],
        targetChars: [Character],
        lowerTarget: [Character],
        lastSlashIndex: Int
    ) -> FuzzyMatchResult? {
        let qCount = queryChars.count
        let tCount = targetChars.count
        let negInf = Int.min / 4

        // bestMatch[q][t] = best score matching query[0...q] ending at target[t]
        // bestOverall[q][t] = max score matching query[0...q] within target[0...t]
        var bestMatch = Array(repeating: Array(repeating: negInf, count: tCount), count: qCount)
        var prevIndex = Array(repeating: Array(repeating: -1, count: tCount), count: qCount)

        for q in 0..<qCount {
            var runningBest = negInf
            var runningBestIdx = -1

            for t in 0..<tCount {
                if q > 0 && t > 0 {
                    let candidate = bestMatch[q - 1][t - 1]
                    if candidate > runningBest {
                        runningBest = candidate
                        runningBestIdx = t - 1
                    }
                }

                guard lowerTarget[t] == queryChars[q] else { continue }

                var bonus = 10
                if isBoundary(at: t, in: targetChars) { bonus += 24 }
                if t == lastSlashIndex + 1 { bonus += 32 }
                if t > lastSlashIndex { bonus += 8 }
                if t == 0 { bonus += 16 }

                if q == 0 {
                    // Slight penalty for starting late
                    bestMatch[0][t] = bonus - (t * 1)
                    prevIndex[0][t] = -1
                } else {
                    var score = negInf
                    var chosenPrev = -1

                    // Consecutive match option
                    if t > 0 && bestMatch[q - 1][t - 1] > negInf {
                        let consecutiveScore = bestMatch[q - 1][t - 1] + bonus + 28
                        if consecutiveScore > score {
                            score = consecutiveScore
                            chosenPrev = t - 1
                        }
                    }

                    // Non-consecutive best option
                    if runningBest > negInf {
                        let gapPenalty = max(0, t - runningBestIdx - 1) * 2
                        let nonConsecutiveScore = runningBest + bonus - gapPenalty
                        if nonConsecutiveScore > score {
                            score = nonConsecutiveScore
                            chosenPrev = runningBestIdx
                        }
                    }

                    bestMatch[q][t] = score
                    prevIndex[q][t] = chosenPrev
                }
            }
        }

        // Pick best ending position in last row
        var finalScore = negInf
        var endIdx = -1
        for t in 0..<tCount {
            let candidate = bestMatch[qCount - 1][t]
            if candidate > finalScore {
                finalScore = candidate
                endIdx = t
            }
        }

        guard endIdx != -1 else { return nil }

        // Slight preference for shorter targets on ties
        finalScore -= (tCount - qCount) / 4

        var indices = Array(repeating: 0, count: qCount)
        var cur = endIdx
        for q in stride(from: qCount - 1, through: 0, by: -1) {
            indices[q] = cur
            cur = prevIndex[q][cur]
        }

        return FuzzyMatchResult(score: finalScore, matchedIndices: indices)
    }

    private static func greedyMatch(
        queryChars: [Character],
        targetChars: [Character],
        lowerTarget: [Character],
        lastSlashIndex: Int
    ) -> FuzzyMatchResult? {
        var matched: [Int] = []
        matched.reserveCapacity(queryChars.count)
        var score = 0
        var qi = 0
        var prev = -2

        for ti in 0..<lowerTarget.count where qi < queryChars.count {
            if lowerTarget[ti] == queryChars[qi] {
                matched.append(ti)
                score += 10
                if ti == prev + 1 { score += 24 }
                if isBoundary(at: ti, in: targetChars) { score += 20 }
                if ti > lastSlashIndex { score += 8 }
                prev = ti
                qi += 1
            }
        }

        guard qi == queryChars.count else { return nil }
        return FuzzyMatchResult(score: score, matchedIndices: matched)
    }
}
