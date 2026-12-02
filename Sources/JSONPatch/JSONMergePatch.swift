import Foundation

/// A JSON Merge Patch (RFC 7386).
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
    /// Implements the RFC 7386 section 2 `MergePatch` function:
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

    /// The RFC 7386 `MergePatch` function.
    static func merge(target: JSONValue, patch: JSONValue) -> JSONValue {
        guard case .object(let patchMembers) = patch else {
            // A non-object patch replaces the entire target.
            return patch
        }
        // If the target is not an object, start from an empty object.
        var result: [JSONMember]
        if case .object(let targetMembers) = target {
            result = targetMembers
        } else {
            result = []
        }
        for member in patchMembers {
            if member.value.isNull {
                // Remove the member if present.
                result.removeAll(where: { $0.key == member.key })
            } else {
                // Recurse: the target member is undefined if absent.
                let existing = result.first(where: { $0.key == member.key })?.value
                let newValue = Self.merge(target: existing ?? .null, patch: member.value)
                if let i = result.firstIndex(where: { $0.key == member.key }) {
                    result[i] = JSONMember(key: member.key, value: newValue)
                } else {
                    result.append(JSONMember(key: member.key, value: newValue))
                }
            }
        }
        return .object(result)
    }

    /// Create a merge patch that transforms `from` into `to`.
    ///
    /// The result satisfies `apply(to: from) == to` wherever the merge
    /// patch format can express the change. The one thing it cannot
    /// express is setting a member to an explicit `null` (a `null` in a
    /// merge patch means *remove* the member), so the round-trip holds
    /// only when `to` contains no explicit `null` values.
    public static func create(from: JSONValue, to: JSONValue) -> JSONValue {
        guard case .object(let toMembers) = to else {
            // `to` is not an object: the patch is `to` itself, which
            // replaces the whole target.
            return to
        }
        var fromMembers: [JSONMember]
        if case .object(let f) = from {
            fromMembers = f
        } else {
            fromMembers = []
        }
        var result: [JSONMember] = []
        for member in toMembers {
            if member.value.isNull {
                // `to` wants an explicit null here. A merge patch cannot
                // express that (a null means *remove*), so this member is
                // skipped. The round-trip therefore holds only when `to`
                // contains no explicit null values.
                continue
            }
            let existing = fromMembers.first(where: { $0.key == member.key })?.value
            if existing == nil || existing != member.value {
                let sub = Self.create(from: existing ?? .null, to: member.value)
                result.append(JSONMember(key: member.key, value: sub))
            }
        }
        // Members in `from` but not in `to` must be removed.
        for member in fromMembers where !toMembers.contains(where: { $0.key == member.key }) {
            result.append(JSONMember(key: member.key, value: .null))
        }
        return .object(result)
    }
}
