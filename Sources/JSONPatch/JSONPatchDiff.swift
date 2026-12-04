import Foundation

extension JSONPatch {
    /// Produce a patch that turns `from` into `to`.
    ///
    /// Applying the returned patch to `from` yields a value equal to `to`
    /// (RFC 6902 section 4.6 equality). Objects are diffed member by
    /// member; arrays use a longest-common-subsequence pass, so a single
    /// insertion produces one `add` rather than a rewrite of the tail.
    ///
    /// The patch uses only `add`, `remove`, and `replace` operations.
    ///
    /// Equal elements at the start and end of two arrays are skipped
    /// before the LCS pass, so the common case of a few edits in a long
    /// array is linear. The LCS pass itself needs `n * m` table cells for
    /// the remaining middle sections; when that exceeds `maxArrayCells`
    /// (default 4,000,000, about 16 MB), the middle is not aligned:
    /// it is removed and re-added. The patch is still correct, just
    /// larger than the minimum.
    public static func diff(from: JSONValue, to: JSONValue,
                            maxArrayCells: Int = JSONPatch.defaultMaxArrayCells) -> JSONPatch {
        var ops: [JSONPatchOperation] = []
        diffValues(from: from, to: to, path: [], maxCells: maxArrayCells, into: &ops)
        return JSONPatch(operations: ops)
    }

    /// The default limit on LCS table cells for `diff`.
    public static let defaultMaxArrayCells = 4_000_000

    // MARK: - Value diff

    private static func diffValues(from: JSONValue, to: JSONValue,
                                   path: [String], maxCells: Int, into ops: inout [JSONPatchOperation]) {
        if from == to { return }
        switch (from, to) {
        case (.object, .object):
            diffObjects(from: from, to: to, path: path, maxCells: maxCells, into: &ops)
        case (.array, .array):
            diffArrays(from: from, to: to, path: path, maxCells: maxCells, into: &ops)
        default:
            ops.append(JSONPatchOperation(op: .replace, path: JSONPointer(tokens: path), value: to))
        }
    }

    // MARK: - Object diff

    private static func diffObjects(from: JSONValue, to: JSONValue,
                                    path: [String], maxCells: Int, into ops: inout [JSONPatchOperation]) {
        let fromMembers = from.objectValue ?? []
        let toMembers = to.objectValue ?? []
        let toKeys = Set(toMembers.map { ScalarKey($0.key) })
        var fromIndex: [ScalarKey: JSONValue] = [:]
        fromIndex.reserveCapacity(fromMembers.count)
        for m in fromMembers where fromIndex[ScalarKey(m.key)] == nil {
            fromIndex[ScalarKey(m.key)] = m.value
        }

        // Walk `to` in its member order: add or update each member.
        for member in toMembers {
            guard let old = fromIndex[ScalarKey(member.key)] else {
                ops.append(JSONPatchOperation(op: .add,
                                              path: JSONPointer(tokens: path + [member.key]),
                                              value: member.value))
                continue
            }
            if old != member.value {
                diffValues(from: old, to: member.value, path: path + [member.key], maxCells: maxCells, into: &ops)
            }
        }
        // Remove members that `from` has and `to` does not, in `from`'s
        // order (order does not matter for objects, but it keeps the
        // patch deterministic).
        for member in fromMembers where !toKeys.contains(ScalarKey(member.key)) {
            ops.append(JSONPatchOperation(op: .remove, path: JSONPointer(tokens: path + [member.key])))
        }
    }

    // MARK: - Array diff (longest common subsequence)

    private static func diffArrays(from: JSONValue, to: JSONValue,
                                   path: [String], maxCells: Int, into ops: inout [JSONPatchOperation]) {
        let a = from.arrayValue ?? []
        let b = to.arrayValue ?? []
        let align = lcsAlignment(a, b, maxCells: maxCells)

        // `align` lists the matched (i, j) pairs in order. Walk the gaps
        // between them; each gap holds the unmatched `from` elements
        // (removed) and the unmatched `to` elements (added).
        var i = 0
        var j = 0
        for (mi, mj) in align {
            if i < mi || j < mj {
                diffArrayGap(a: a, b: b, fromStart: i, fromEnd: mi, toStart: j, toEnd: mj,
                             path: path, into: &ops)
            }
            i = mi + 1
            j = mj + 1
        }
        if i < a.count || j < b.count {
            diffArrayGap(a: a, b: b, fromStart: i, fromEnd: a.count, toStart: j, toEnd: b.count,
                         path: path, into: &ops)
        }
    }

    /// Emit the operations for one gap: the unmatched `from` elements
    /// `a[fromStart ..< fromEnd]` and the unmatched `to` elements
    /// `b[toStart ..< toEnd]`.
    ///
    /// Invariant: before the gap's operations run, the current array
    /// equals the `to` prefix up to `toStart`, followed by the old gap
    /// elements, so the old elements sit at current indices
    /// `toStart ..< toStart + (fromEnd - fromStart)`. Remove them from
    /// the highest index down (lower indices stay valid), then add the
    /// new elements one by one at `toStart`.
    private static func diffArrayGap(a: [JSONValue], b: [JSONValue],
                                     fromStart: Int, fromEnd: Int,
                                     toStart: Int, toEnd: Int,
                                     path: [String], into ops: inout [JSONPatchOperation]) {
        let removals = fromEnd - fromStart
        for k in stride(from: toStart + removals - 1, through: toStart, by: -1) {
            ops.append(JSONPatchOperation(op: .remove, path: JSONPointer(tokens: path + [String(k)])))
        }
        for k in toStart..<toEnd {
            ops.append(JSONPatchOperation(op: .add,
                                          path: JSONPointer(tokens: path + [String(k)]),
                                          value: b[k]))
        }
    }

    // MARK: - LCS

    /// The matched (fromIndex, toIndex) pairs of a common subsequence of
    /// `a` and `b`, in order: the longest one, unless the table would
    /// exceed `maxCells`, in which case only the equal prefix and suffix
    /// are matched. Elements compare with RFC 6902 section 4.6 equality.
    private static func lcsAlignment(_ a: [JSONValue], _ b: [JSONValue], maxCells: Int) -> [(Int, Int)] {
        // Match the common prefix and suffix directly.
        var prefix = 0
        while prefix < a.count, prefix < b.count, a[prefix] == b[prefix] { prefix += 1 }
        var suffix = 0
        while suffix < a.count - prefix, suffix < b.count - prefix,
              a[a.count - 1 - suffix] == b[b.count - 1 - suffix] { suffix += 1 }

        var result: [(Int, Int)] = (0..<prefix).map { ($0, $0) }
        let n = a.count - prefix - suffix
        let m = b.count - prefix - suffix
        if n > 0, m > 0, n <= maxCells / m {
            // dp[i * (m + 1) + j] = LCS length of the middle a[i...] and b[j...].
            let width = m + 1
            var dp = [Int32](repeating: 0, count: (n + 1) * width)
            for i in stride(from: n - 1, through: 0, by: -1) {
                for j in stride(from: m - 1, through: 0, by: -1) {
                    if a[prefix + i] == b[prefix + j] {
                        dp[i * width + j] = dp[(i + 1) * width + j + 1] + 1
                    } else {
                        dp[i * width + j] = max(dp[(i + 1) * width + j], dp[i * width + j + 1])
                    }
                }
            }
            var i = 0
            var j = 0
            while i < n && j < m {
                if a[prefix + i] == b[prefix + j] {
                    result.append((prefix + i, prefix + j))
                    i += 1
                    j += 1
                } else if dp[(i + 1) * width + j] >= dp[i * width + j + 1] {
                    i += 1
                } else {
                    j += 1
                }
            }
        }
        for k in 0..<suffix {
            result.append((a.count - suffix + k, b.count - suffix + k))
        }
        return result
    }
}
