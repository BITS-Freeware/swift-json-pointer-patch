/// Limits enforced by `JSONPatch.apply`.
///
/// A short patch can otherwise build a document that is too large or too
/// deep for the rest of the module (or the parser, when the result is
/// written out and read back):
///
/// - each `copy` of the root into the root doubles the document, so a
///   few dozen operations describe more values than fit in memory;
/// - `add`, `copy` and `move` can stack values the parser accepted on top
///   of each other until the nesting overflows the stack of the
///   recursive equality, hashing and diff code.
///
/// `apply` therefore rejects an operation that would nest a value deeper
/// than `maxDepth` (the same depth the parser enforces), and stops once
/// `copy` operations have duplicated more than `maxCopiedNodes` values.
extension JSONPatch {
    /// Mutable state for the limits of one `apply` call.
    struct ApplyLimits {
        let maxDepth: Int
        /// Values that copies (and checks of values moved deeper) may
        /// still visit.
        var budget: Int
    }

    private enum Measure {
        case fits
        case tooDeep
        case overBudget
    }

    /// Check that `node`, placed under `parentDepth` containers, nests no
    /// deeper than `limits.maxDepth`. When `charge` is true every value
    /// visited is taken from `limits.budget`. Recursion stops one level
    /// past the limit, so the check itself cannot overflow the stack.
    func checkPlacement(of node: WorkingNode, parentDepth: Int, charge: Bool,
                        limits: inout ApplyLimits, op: String, index: Int) throws {
        let allowed = limits.maxDepth - parentDepth
        let result = Self.measure(node, allowed: allowed, charge: charge, budget: &limits.budget)
        switch result {
        case .fits:
            return
        case .tooDeep:
            throw JSONPatchError(kind: .limitExceeded, operationIndex: index,
                                 detail: "\(op) would nest values deeper than \(limits.maxDepth) levels")
        case .overBudget:
            throw JSONPatchError(kind: .limitExceeded, operationIndex: index,
                                 detail: "\(op) would copy more values than the limit allows")
        }
    }

    private static func measure(_ node: WorkingNode, allowed: Int, charge: Bool, budget: inout Int) -> Measure {
        switch node {
        case .value(let value):
            return measure(value, allowed: allowed, charge: charge, budget: &budget)
        case .array(let array):
            return measure(children: array.elements, allowed: allowed, charge: charge, budget: &budget)
        case .object(let object):
            return measure(children: object.liveNodes, allowed: allowed, charge: charge, budget: &budget)
        }
    }

    private static func measure(children: [WorkingNode], allowed: Int, charge: Bool, budget: inout Int) -> Measure {
        if charge {
            budget -= 1
            if budget < 0 { return .overBudget }
        }
        if allowed < 1 { return .tooDeep }
        for child in children {
            let result = measure(child, allowed: allowed - 1, charge: charge, budget: &budget)
            if result != .fits { return result }
        }
        return .fits
    }

    /// `allowed` is how many container levels `value` may still open.
    private static func measure(_ value: JSONValue, allowed: Int, charge: Bool, budget: inout Int) -> Measure {
        if charge {
            budget -= 1
            if budget < 0 { return .overBudget }
        }
        switch value {
        case .array(let elements):
            if allowed < 1 { return .tooDeep }
            for e in elements {
                let r = measure(e, allowed: allowed - 1, charge: charge, budget: &budget)
                if r != .fits { return r }
            }
        case .object(let members):
            if allowed < 1 { return .tooDeep }
            for m in members {
                let r = measure(m.value, allowed: allowed - 1, charge: charge, budget: &budget)
                if r != .fits { return r }
            }
        default:
            break
        }
        return .fits
    }
}
