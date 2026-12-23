import Foundation

/// Errors thrown while parsing or applying a JSON Patch (RFC 6902).
///
/// Every error names the operation index that failed (or `-1` for a
/// whole-document problem) and carries a short `detail` for the specific
/// cause, so callers can report a precise reason.
public struct JSONPatchError: Error, CustomStringConvertible, Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        /// The patch document is not a JSON array of operation objects.
        case invalidPatchDocument
        /// An operation's `"op"` is not one of the six defined operations.
        case unknownOperation
        /// A required member (`op`, `path`, `value`, or `from`) is absent.
        case missingField
        /// A `path` or `from` location does not exist in the document.
        case targetDoesNotExist
        /// A `test` operation's value did not match the target.
        case testFailed
        /// An `add`/`remove`/`replace` used an invalid array index.
        case invalidArrayIndex
        /// A `move`'s `from` is a proper prefix of its `path` (moving a
        /// value into one of its own children).
        case moveIntoChild
        /// An operation tried to modify the root of the document where a
        /// parent is required (e.g. `remove` at the empty pointer).
        case cannotModifyRoot
        /// Applying the operation would exceed a limit of `apply`: the
        /// nesting depth (`maxDepth`) or the number of values copied
        /// (`maxCopiedNodes`).
        case limitExceeded
    }

    public let kind: Kind
    public let operationIndex: Int
    public let detail: String

    public init(kind: Kind, operationIndex: Int, detail: String) {
        self.kind = kind
        self.operationIndex = operationIndex
        self.detail = detail
    }

    public var description: String {
        let where_ = operationIndex < 0 ? "document" : "operation \(operationIndex)"
        return "JSON Patch error at \(where_): \(detail)"
    }
}

/// A single JSON Patch operation (RFC 6902 section 4).
///
/// The six operations are `add`, `remove`, `replace`, `move`, `copy`, and
/// `test`. `path` is required for every operation; `value` is required for
/// `add`, `replace`, and `test`; `from` is required for `move` and `copy`.
public struct JSONPatchOperation: Equatable, Hashable, Sendable {
    public enum Op: String, Equatable, Sendable {
        case add
        case remove
        case replace
        case move
        case copy
        case test
    }

    public let op: Op
    public let path: JSONPointer
    public let value: JSONValue?
    public let from: JSONPointer?

    public init(op: Op, path: JSONPointer, value: JSONValue? = nil, from: JSONPointer? = nil) {
        self.op = op
        self.path = path
        self.value = value
        self.from = from
    }
}
