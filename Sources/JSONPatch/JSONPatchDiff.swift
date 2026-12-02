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
    public static func diff(from: JSONValue, to: JSONValue) -> JSONPatch {
        var ops: [JSONPatchOperation] = []
        diffValues(from: from, to: to, path: [], into: &ops)
        return JSONPatch(operations: ops)
    }

    // MARK: - Value diff

    private static func diffValues(from: JSONValue, to: JSONValue,
                                   path: [String], into ops: inout [JSONPatchOperation]) {
        if from == to { return }
        switch (from, to) {
        case (.object, .object):
            diffObjects(from: from, to: to, path: path, into: &ops)
        case (.array, .array):
            diffArrays(from: from, to: to, path: path, into: &ops)
        default:
            ops.append(JSONPatchOperation(op: .replace, path: JSONPointer(tokens: path), value: to))
        }
    }

    // MARK: - Object diff

    private static func diffObjects(from: JSONValue, to: JSONValue,
                                    path: [String], into ops: inout [JSONPatchOperation]) {
        let fromMembers = from.objectValue ?? []
        let toMembers = to.objectValue ?? []
        let toKeys = Set(toMembers.map(\.key))

        // Walk `to` in its member order: add or update each member.
        for member in toMembers {
            guard let old = from.member(member.key) else {
                ops.append(JSONPatchOperation(op: .add,
                                              path: JSONPointer(tokens: path + [member.key]),
                                              value: member.value))
                continue
            }
            if old != member.value {
                diffValues(from: old, to: member.value, path: path + [member.key], into: &ops)
            }
        }
        // Remove members that `from` has and `to` does not, in `from`'s
        // order (order does not matter for objects, but it keeps the
        // patch deterministic).
        for member in fromMembers where !toKeys.contains(member.key) {
            ops.append(JSONPatchOperation(op: .remove, path: JSONPointer(tokens: path + [member.key])))
        }
    }

    // MARK: - Array diff (longest common subsequence)

    private static func diffArrays(from: JSONValue, to: JSONValue,
                                   path: [String], into ops: inout [JSONPatchOperation]) {
        let a = from.arrayValue ?? []
        let b = to.arrayValue ?? []
        let align = lcsAlignment(a, b)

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

    /// The matched (fromIndex, toIndex) pairs of the longest common
    /// subsequence of `a` and `b`, in order. Elements compare with
    /// RFC 6902 section 4.6 equality.
    private static func lcsAlignment(_ a: [JSONValue], _ b: [JSONValue]) -> [(Int, Int)] {
        let n = a.count
        let m = b.count
        guard n > 0, m > 0 else { return [] }

        // dp[i][j] = LCS length of a[i...] and b[j...].
        var dp = [[Int]](repeating: [Int](repeating: 0, count: m + 1), count: n + 1)
        for i in stride(from: n - 1, through: 0, by: -1) {
            for j in stride(from: m - 1, through: 0, by: -1) {
                if a[i] == b[j] {
                    dp[i][j] = dp[i + 1][j + 1] + 1
                } else {
                    dp[i][j] = max(dp[i + 1][j], dp[i][j + 1])
                }
            }
        }

        var result: [(Int, Int)] = []
        var i = 0
        var j = 0
        while i < n && j < m {
            if a[i] == b[j] {
                result.append((i, j))
                i += 1
                j += 1
            } else if dp[i + 1][j] >= dp[i][j + 1] {
                i += 1
            } else {
                j += 1
            }
        }
        return result
    }
}
