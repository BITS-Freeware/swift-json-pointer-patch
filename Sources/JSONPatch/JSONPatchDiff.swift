import Foundation

extension JSONPatch {
    /// Produce a patch that turns `from` into `to`.
    ///
    /// Applying the returned patch to `from` yields a value equal to `to`
    /// (RFC 6902 section 4.6 equality). Objects are diffed member by
    /// member; arrays use a longest-common-subsequence pass, so a single
    /// insertion produces one `add` rather than a rewrite of the tail, and
    /// an element that changed is diffed in place.
    ///
    /// The patch uses only `add`, `remove`, and `replace` operations.
    ///
    /// Equal elements at the start and end of two arrays are skipped
    /// before the LCS pass, so the common case of a few edits in a long
    /// array is linear. The LCS pass itself needs `n * m` table cells for
    /// the remaining middle sections; when that exceeds `maxArrayCells`
    /// (default 4,000,000, about 16 MB), the middle is not aligned:
    /// its elements are paired by position. The patch is still
    /// correct, just larger than the minimum.
    public static func diff(from: JSONValue, to: JSONValue,
                            maxArrayCells: Int = JSONPatch.defaultMaxArrayCells) -> JSONPatch {
        var ops: [JSONPatchOperation] = []
        diffValues(from: from, to: to, path: [], context: Context(maxCells: maxArrayCells), into: &ops)
        return JSONPatch(operations: ops)
    }

    /// The default limit on LCS table cells for `diff`.
    public static let defaultMaxArrayCells = 4_000_000

    // MARK: - Value diff

    private static func diffValues(from: JSONValue, to: JSONValue,
                                   path: [String], context: Context, into ops: inout [JSONPatchOperation]) {
        // Objects are not compared up front: comparing every subtree at
        // every level costs size times depth. Recursing member by member
        // visits each value once, and an equal pair simply emits nothing.
        switch (from, to) {
        case (.object, .object):
            diffObjects(from: from, to: to, path: path, context: context, into: &ops)
        case (.array, .array):
            diffArrays(from: from, to: to, path: path, context: context, into: &ops)
        default:
            if from != to {
                ops.append(JSONPatchOperation(op: .replace, path: JSONPointer(tokens: path), value: to))
            }
        }
    }

    // MARK: - Object diff

    private static func diffObjects(from: JSONValue, to: JSONValue,
                                    path: [String], context: Context, into ops: inout [JSONPatchOperation]) {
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
            diffValues(from: old, to: member.value, path: path + [member.key], context: context, into: &ops)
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
                                   path: [String], context: Context, into ops: inout [JSONPatchOperation]) {
        let a = from.arrayValue ?? []
        let b = to.arrayValue ?? []
        let align = lcsAlignment(a, b, maxCells: context.maxCells)

        // `align` lists the matched (i, j) pairs in order. Walk the gaps
        // between them; each gap holds the unmatched `from` elements
        // (removed) and the unmatched `to` elements (added).
        var i = 0
        var j = 0
        for (mi, mj) in align {
            if i < mi || j < mj {
                diffArrayGap(a: a, b: b, fromStart: i, fromEnd: mi, toStart: j, toEnd: mj,
                             path: path, context: context, into: &ops)
            }
            i = mi + 1
            j = mj + 1
        }
        if i < a.count || j < b.count {
            diffArrayGap(a: a, b: b, fromStart: i, fromEnd: a.count, toStart: j, toEnd: b.count,
                         path: path, context: context, into: &ops)
        }
    }

    /// Emit the operations for one gap: the unmatched `from` elements
    /// `a[fromStart ..< fromEnd]` and the unmatched `to` elements
    /// `b[toStart ..< toEnd]`.
    ///
    /// Invariant: before the gap's operations run, the current array
    /// equals the `to` prefix up to `toStart`, followed by the old gap
    /// elements. As many of them as both sides have are changed where they
    /// are. Old elements left over are removed from the highest index down
    /// (lower indices stay valid), and new ones left over are added in
    /// order.
    private static func diffArrayGap(a: [JSONValue], b: [JSONValue],
                                     fromStart: Int, fromEnd: Int,
                                     toStart: Int, toEnd: Int,
                                     path: [String], context: Context, into ops: inout [JSONPatchOperation]) {
        let pairs = min(fromEnd - fromStart, toEnd - toStart)
        for k in 0..<pairs {
            let old = a[fromStart + k], new = b[toStart + k]
            let elementPath = path + [String(toStart + k)]
            if context.arrayDepth < maxNestedArrays {
                diffValues(from: old, to: new, path: elementPath, context: context.insideArray, into: &ops)
            } else {
                ops.append(JSONPatchOperation(op: .replace, path: JSONPointer(tokens: elementPath), value: new))
            }
        }
        for k in stride(from: toStart + (fromEnd - fromStart) - 1, through: toStart + pairs, by: -1) {
            ops.append(JSONPatchOperation(op: .remove, path: JSONPointer(tokens: path + [String(k)])))
        }
        for k in (toStart + pairs)..<toEnd {
            ops.append(JSONPatchOperation(op: .add,
                                          path: JSONPointer(tokens: path + [String(k)]),
                                          value: b[k]))
        }
    }

    /// How many arrays inside each other are diffed element by element.
    /// Aligning an array hashes everything in it, so each level costs
    /// another pass over the content below it.
    private static let maxNestedArrays = 16

    private struct Context {
        let maxCells: Int
        var arrayDepth = 0

        var insideArray: Context { Context(maxCells: maxCells, arrayDepth: arrayDepth + 1) }
    }

    // MARK: - LCS

    /// An array element keyed by its hash, so equal elements can be
    /// grouped with one full comparison each.
    private struct ElementKey: Hashable {
        let value: JSONValue
        let hash: Int

        static func == (lhs: ElementKey, rhs: ElementKey) -> Bool {
            lhs.hash == rhs.hash && lhs.value == rhs.value
        }

        func hash(into hasher: inout Hasher) {
            hasher.combine(hash)
        }
    }

    /// The matched (fromIndex, toIndex) pairs of a common subsequence of
    /// `a` and `b`, in order: the longest one, unless the table would
    /// exceed `maxCells`, in which case only the equal prefix and suffix
    /// are matched. Elements compare with RFC 6902 section 4.6 equality.
    ///
    /// Each element is hashed once and the elements are grouped into
    /// classes of equal values, so the LCS table compares small integers
    /// and the cost does not grow with the size of the elements.
    private static func lcsAlignment(_ a: [JSONValue], _ b: [JSONValue], maxCells: Int) -> [(Int, Int)] {
        let ha = a.map { $0.hashValue }
        let hb = b.map { $0.hashValue }
        func same(_ i: Int, _ j: Int) -> Bool { ha[i] == hb[j] && a[i] == b[j] }

        // Match the common prefix and suffix directly.
        var prefix = 0
        while prefix < a.count, prefix < b.count, same(prefix, prefix) { prefix += 1 }
        var suffix = 0
        while suffix < a.count - prefix, suffix < b.count - prefix,
              same(a.count - 1 - suffix, b.count - 1 - suffix) { suffix += 1 }

        var result: [(Int, Int)] = (0..<prefix).map { ($0, $0) }
        let n = a.count - prefix - suffix
        let m = b.count - prefix - suffix
        if n > 0, m > 0, n <= maxCells / m {
            // Number the distinct values of the two middle sections.
            var classes: [ElementKey: Int32] = [:]
            func classOf(_ v: JSONValue, _ h: Int) -> Int32 {
                let key = ElementKey(value: v, hash: h)
                if let c = classes[key] { return c }
                let c = Int32(truncatingIfNeeded: classes.count)
                classes[key] = c
                return c
            }
            let ca = (0..<n).map { classOf(a[prefix + $0], ha[prefix + $0]) }
            let cb = (0..<m).map { classOf(b[prefix + $0], hb[prefix + $0]) }

            // dp[i * (m + 1) + j] = LCS length of the middle a[i...] and b[j...].
            let width = m + 1
            var dp = [Int32](repeating: 0, count: (n + 1) * width)
            for i in stride(from: n - 1, through: 0, by: -1) {
                for j in stride(from: m - 1, through: 0, by: -1) {
                    if ca[i] == cb[j] {
                        dp[i * width + j] = dp[(i + 1) * width + j + 1] + 1
                    } else {
                        dp[i * width + j] = max(dp[(i + 1) * width + j], dp[i * width + j + 1])
                    }
                }
            }
            var i = 0
            var j = 0
            while i < n && j < m {
                if ca[i] == cb[j] {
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
