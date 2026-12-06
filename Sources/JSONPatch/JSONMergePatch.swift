import Foundation

/// A JSON Merge Patch (RFC 7396).
///
/// A merge patch describes changes to a target document using a syntax
/// that mimics the document being modified. Members present in the patch
/// are added or replaced; a `null` value removes the member; and a patch
/// that is not an object replaces the whole target.
public struct JSONMergePatch: Equatable, Sendable {
    /// The merge patch document.
    public let value: JSONValue

    public init(_ value: JSONValue) {
        self.value = value
    }

    /// Parse a merge patch from a JSON string.
    public init(fromJSONString string: String) throws {
        self.value = try JSONParser.parse(Data(string.utf8))
    }

    /// Parse a merge patch from JSON data.
    public init(from data: Data) throws {
        self.value = try JSONParser.parse(data)
    }

    /// Apply the merge patch to `target`, returning the result.
    ///
    /// Implements the RFC 7396 section 2 `MergePatch` function:
    ///
    ///     if Patch is an Object:
    ///       if Target is not an Object: Target = {}
    ///       for each Name/Value pair in Patch:
    ///         if Value is null: remove Name from Target (if present)
    ///         else: Target[Name] = MergePatch(Target[Name], Value)
    ///       return Target
    ///     else: return Patch
    public func apply(to target: JSONValue) -> JSONValue {
        Self.merge(target: target, patch: value)
    }

    /// The RFC 7396 `MergePatch` function.
    static func merge(target: JSONValue, patch: JSONValue) -> JSONValue {
        guard case .object(let patchMembers) = patch else {
            // A non-object patch replaces the entire target.
            return patch
        }
        // If the target is not an object, start from an empty object.
        // Removed members become `nil` and are dropped at the end, so
        // every patch member costs one hash lookup, not a linear scan.
        var result: [JSONMember?]
        if case .object(let targetMembers) = target {
            result = targetMembers
        } else {
            result = []
        }
        var index: [ScalarKey: Int] = [:]
        index.reserveCapacity(result.count)
        for (i, m) in result.enumerated() {
            if let m, index[ScalarKey(m.key)] == nil { index[ScalarKey(m.key)] = i }
        }
        for member in patchMembers {
            let key = ScalarKey(member.key)
            if member.value.isNull {
                // Remove the member if present.
                if let i = index.removeValue(forKey: key) { result[i] = nil }
            } else if let i = index[key], let existing = result[i] {
                // Recurse; free the old value first so a deep edit can
                // reuse its storage.
                result[i] = nil
                result[i] = JSONMember(key: existing.key,
                                       value: Self.merge(target: existing.value, patch: member.value))
            } else {
                // The target member is undefined: merge into null.
                index[key] = result.count
                result.append(JSONMember(key: member.key,
                                         value: Self.merge(target: .null, patch: member.value)))
            }
        }
        return .object(result.compactMap { $0 })
    }

    /// Create a merge patch that transforms `from` into `to`.
    ///
    /// The result satisfies `apply(to: from) == to` wherever the merge
    /// patch format can express the change. The one thing it cannot
    /// express is setting a member to an explicit `null` (a `null` in a
    /// merge patch means *remove* the member); this method silently
    /// leaves such members out, so the round-trip holds only when `to`
    /// has no explicit `null` object members. Use `createExact(from:to:)`
    /// to be told instead.
    public static func create(from: JSONValue, to: JSONValue) -> JSONValue {
        // Non-strict building never throws.
        (try? build(from: from, to: to, path: [], strict: false)) ?? to
    }

    /// Like `create(from:to:)`, but throws a `JSONMergePatchError` naming
    /// the first member of `to` that would need an explicit `null`,
    /// instead of returning a patch that does not reproduce `to`.
    public static func createExact(from: JSONValue, to: JSONValue) throws -> JSONValue {
        try build(from: from, to: to, path: [], strict: true)
    }

    private static func build(from: JSONValue, to: JSONValue, path: [String], strict: Bool) throws -> JSONValue {
        guard case .object(let toMembers) = to else {
            // `to` is not an object: the patch is `to` itself, which
            // replaces the whole target.
            return to
        }
        var fromIndex: [ScalarKey: JSONValue] = [:]
        if case .object(let fromMembers) = from {
            fromIndex.reserveCapacity(fromMembers.count)
            for m in fromMembers where fromIndex[ScalarKey(m.key)] == nil {
                fromIndex[ScalarKey(m.key)] = m.value
            }
        }
        var toKeys = Set<ScalarKey>()
        toKeys.reserveCapacity(toMembers.count)
        var result: [JSONMember] = []
        for member in toMembers {
            toKeys.insert(ScalarKey(member.key))
            let existing = fromIndex[ScalarKey(member.key)]
            if member.value.isNull {
                // A merge patch cannot say "set to null" (null means
                // remove). If `from` already has an explicit null there is
                // nothing to do; otherwise the change is inexpressible.
                if existing?.isNull == true { continue }
                if strict {
                    throw JSONMergePatchError(pointer: JSONPointer(tokens: path + [member.key]))
                }
                continue
            }
            if let existing, case .object = existing, case .object = member.value {
                // Recurse without comparing first (comparing every subtree
                // at every level costs size times depth); an empty
                // sub-patch means the member is unchanged.
                let sub = try build(from: existing, to: member.value,
                                    path: path + [member.key], strict: strict)
                if case .object(let subMembers) = sub, subMembers.isEmpty { continue }
                result.append(JSONMember(key: member.key, value: sub))
            } else if existing == nil || existing != member.value {
                let sub = try build(from: existing ?? .null, to: member.value,
                                    path: path + [member.key], strict: strict)
                result.append(JSONMember(key: member.key, value: sub))
            }
        }
        // Members in `from` but not in `to` must be removed.
        if case .object(let fromMembers) = from {
            for member in fromMembers where !toKeys.contains(ScalarKey(member.key)) {
                result.append(JSONMember(key: member.key, value: .null))
            }
        }
        return .object(result)
    }
}

/// Thrown by `JSONMergePatch.createExact(from:to:)` when the target holds
/// a `null` object member that a merge patch cannot express.
public struct JSONMergePatchError: Error, CustomStringConvertible, Equatable, Sendable {
    /// The location in the target of the member that is `null`.
    public let pointer: JSONPointer

    public init(pointer: JSONPointer) {
        self.pointer = pointer
    }

    public var description: String {
        "a merge patch cannot set \(pointer.string.debugDescription) to null (null means remove)"
    }
}
