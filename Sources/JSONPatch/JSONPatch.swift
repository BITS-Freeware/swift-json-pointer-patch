import Foundation

/// A JSON Patch document (RFC 6902): an ordered list of operations to
/// apply to a JSON document.
///
/// Applying a patch is atomic: if any operation fails, the whole patch
/// fails and the document is left unchanged (RFC 6902 section 5).
public struct JSONPatch: Equatable, Sendable {
    /// The package version, for the skeleton test.
    public static let version = "0.1.0"

    public let operations: [JSONPatchOperation]

    public init(operations: [JSONPatchOperation]) {
        self.operations = operations
    }

    /// Parse a JSON Patch document from its JSON serialization: a JSON
    /// array of operation objects.
    public init(from data: Data) throws {
        let doc = try JSONParser.parse(data)
        guard case .array(let ops) = doc else {
            throw JSONPatchError(kind: .invalidPatchDocument, operationIndex: -1,
                                 detail: "patch document is not a JSON array")
        }
        self.operations = try ops.enumerated().map { i, op in
            try JSONPatch.parseOperation(op, index: i)
        }
    }

    /// Parse a JSON Patch document from a JSON string.
    public init(fromJSONString string: String) throws {
        try self.init(from: Data(string.utf8))
    }

    // MARK: - Applying

    /// Apply the patch to `document`, returning the resulting document.
    ///
    /// Operations are applied in order. If any operation fails, an error
    /// is thrown and the original document is returned unchanged.
    ///
    /// An operation fails with `.limitExceeded` if it would nest a value
    /// deeper than `maxDepth` containers (the parser's limit, so the
    /// result can always be parsed back), or once the `copy` operations
    /// have duplicated more than `maxCopiedNodes` values in total, which
    /// stops a short patch from building an exponentially large document.
    /// A `move` that places a value deeper than it was also counts the
    /// moved values against `maxCopiedNodes`, since their depth has to be
    /// checked.
    public func apply(to document: JSONValue, maxDepth: Int = JSONParser.defaultMaxDepth,
                      maxCopiedNodes: Int = JSONPatch.defaultMaxCopiedNodes) throws -> JSONValue {
        // The patch works on a private copy; operations mutate it in
        // place (so a long patch costs time proportional to its length,
        // not to the document size per operation). On error the copy is
        // dropped and `document` is untouched.
        var doc = document
        var limits = ApplyLimits(maxDepth: maxDepth, budget: maxCopiedNodes)
        for (i, op) in operations.enumerated() {
            try applyOne(op, to: &doc, index: i, limits: &limits)
        }
        return doc
    }

    /// The default for `apply(to:maxDepth:maxCopiedNodes:)`: the total
    /// number of values (counting every nested value) that the `copy`
    /// operations of one patch may duplicate.
    public static let defaultMaxCopiedNodes = 1_000_000

    // MARK: - Parsing operations

    private static func parseOperation(_ value: JSONValue, index: Int) throws -> JSONPatchOperation {
        guard case .object(let members) = value else {
            throw JSONPatchError(kind: .invalidPatchDocument, operationIndex: index,
                                 detail: "operation is not a JSON object")
        }
        func field(_ name: String) -> JSONValue? {
            members.first(where: { jsonStringsEqual($0.key, name) })?.value
        }
        guard let opValue = field("op"), case .string(let opString) = opValue,
              let op = JSONPatchOperation.Op(rawValue: opString) else {
            throw JSONPatchError(kind: .unknownOperation, operationIndex: index,
                                 detail: "missing or invalid \"op\"")
        }
        guard let pathValue = field("path"), case .string(let pathString) = pathValue else {
            throw JSONPatchError(kind: .missingField, operationIndex: index,
                                 detail: "missing \"path\"")
        }
        let path = try JSONPointer(string: pathString)

        var value: JSONValue?
        if op == .add || op == .replace || op == .test {
            guard let v = field("value") else {
                throw JSONPatchError(kind: .missingField, operationIndex: index,
                                     detail: "missing \"value\" for \(op.rawValue)")
            }
            value = v
        }
        var from: JSONPointer?
        if op == .move || op == .copy {
            guard let f = field("from"), case .string(let fromString) = f else {
                throw JSONPatchError(kind: .missingField, operationIndex: index,
                                     detail: "missing \"from\" for \(op.rawValue)")
            }
            from = try JSONPointer(string: fromString)
        }
        return JSONPatchOperation(op: op, path: path, value: value, from: from)
    }

    // MARK: - Applying one operation

    /// Map a pointer-resolution failure to a patch error that names the
    /// operation that triggered it.
    private func wrapPointerError(_ e: JSONPointerError, index: Int) -> JSONPatchError {
        let kind: JSONPatchError.Kind
        switch e.kind {
        case .invalidArrayIndex:
            kind = .invalidArrayIndex
        default:
            kind = .targetDoesNotExist
        }
        return JSONPatchError(kind: kind, operationIndex: index, detail: e.description)
    }

    private func resolve(_ pointer: JSONPointer, in doc: JSONValue, index: Int) throws -> JSONValue {
        do {
            return try pointer.resolve(in: doc)
        } catch let e as JSONPointerError {
            throw wrapPointerError(e, index: index)
        }
    }

    private func applyOne(_ op: JSONPatchOperation, to doc: inout JSONValue, index: Int,
                          limits: inout ApplyLimits) throws {
        switch op.op {
        case .add:
            guard let value = op.value else {
                throw JSONPatchError(kind: .missingField, operationIndex: index, detail: "add has no value")
            }
            try checkPlacement(of: value, parentDepth: op.path.tokens.count, charge: false,
                               limits: &limits, op: "add", index: index)
            try add(value, at: op.path, in: &doc, index: index)
        case .remove:
            _ = try remove(at: op.path, in: &doc, index: index)
        case .replace:
            guard let value = op.value else {
                throw JSONPatchError(kind: .missingField, operationIndex: index, detail: "replace has no value")
            }
            try checkPlacement(of: value, parentDepth: op.path.tokens.count, charge: false,
                               limits: &limits, op: "replace", index: index)
            try replace(with: value, at: op.path, in: &doc, index: index)
        case .move:
            try applyMove(op, to: &doc, index: index, limits: &limits)
        case .copy:
            guard let from = op.from else {
                throw JSONPatchError(kind: .missingField, operationIndex: index, detail: "copy has no from")
            }
            let copied = try resolve(from, in: doc, index: index)
            try checkPlacement(of: copied, parentDepth: op.path.tokens.count, charge: true,
                               limits: &limits, op: "copy", index: index)
            try add(copied, at: op.path, in: &doc, index: index)
        case .test:
            guard let value = op.value else {
                throw JSONPatchError(kind: .missingField, operationIndex: index, detail: "test has no value")
            }
            let target = try resolve(op.path, in: doc, index: index)
            guard target == value else {
                throw JSONPatchError(kind: .testFailed, operationIndex: index,
                                     detail: "value at \(op.path.string) is not equal to the test value")
            }
        }
    }

    private func applyMove(_ op: JSONPatchOperation, to doc: inout JSONValue, index: Int,
                           limits: inout ApplyLimits) throws {
        guard let from = op.from else {
            throw JSONPatchError(kind: .missingField, operationIndex: index, detail: "move has no from")
        }
        // The from location must not be a proper prefix of the path.
        if from.tokens.count < op.path.tokens.count &&
            JSONPointer(tokens: Array(op.path.tokens.prefix(from.tokens.count))) == from {
            throw JSONPatchError(kind: .moveIntoChild, operationIndex: index,
                                 detail: "cannot move a value into one of its own children")
        }
        // The value must exist; then remove it and add it at the target.
        let value = try resolve(from, in: doc, index: index)
        if op.path.tokens.count > from.tokens.count {
            // Moving a value deeper: check that its deepest part still fits.
            try checkPlacement(of: value, parentDepth: op.path.tokens.count, charge: true,
                               limits: &limits, op: "move", index: index)
        }
        let moved = try remove(at: from, in: &doc, index: index)
        try add(moved, at: op.path, in: &doc, index: index)
    }
}
