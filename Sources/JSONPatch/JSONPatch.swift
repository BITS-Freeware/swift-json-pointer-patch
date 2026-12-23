/// A JSON Patch document (RFC 6902): an ordered list of operations to
/// apply to a JSON document.
///
/// Applying a patch is atomic: if any operation fails, the whole patch
/// fails and the document is left unchanged (RFC 6902 section 5).
public struct JSONPatch: Equatable, Hashable, Sendable {
    /// The package version, for the skeleton test.
    public static let version = "0.2.0"

    public let operations: [JSONPatchOperation]

    public init(operations: [JSONPatchOperation]) {
        self.operations = operations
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
        // Operations edit a working document (see `WorkingDocument`), so a
        // long patch costs time proportional to its length, not to the
        // document size per operation. On error it is dropped, and
        // `document` is never touched.
        var doc = WorkingDocument(document)
        var limits = ApplyLimits(maxDepth: maxDepth, budget: maxCopiedNodes)
        for (i, op) in operations.enumerated() {
            try applyOne(op, to: &doc, index: i, limits: &limits)
        }
        return doc.root.snapshot
    }

    /// The default for `apply(to:maxDepth:maxCopiedNodes:)`: the total
    /// number of values (counting every nested value) that the `copy`
    /// operations of one patch may duplicate.
    public static let defaultMaxCopiedNodes = 1_000_000

    // MARK: - Applying one operation

    /// Run one step of an operation, naming the operation in its error.
    private func locating<T>(_ index: Int, _ body: () throws -> T) throws -> T {
        do {
            return try body()
        } catch let error as EditPositionError {
            throw JSONPatchError(kind: .invalidArrayIndex, operationIndex: index, detail: error.cause.description)
        } catch let error as JSONPointerError {
            throw JSONPatchError(kind: error.kind == .invalidArrayIndex ? .invalidArrayIndex : .targetDoesNotExist,
                                 operationIndex: index, detail: error.description)
        }
    }

    private func required<T>(_ field: T?, _ name: String, _ op: JSONPatchOperation, _ index: Int) throws -> T {
        guard let field else {
            throw JSONPatchError(kind: .missingField, operationIndex: index, detail: "\(op.op.rawValue) has no \(name)")
        }
        return field
    }

    private func applyOne(_ op: JSONPatchOperation, to doc: inout WorkingDocument, index: Int,
                          limits: inout ApplyLimits) throws {
        let depth = op.path.tokens.count
        switch op.op {
        case .add, .replace:
            let node = WorkingNode.value(try required(op.value, "value", op, index))
            try checkPlacement(of: node, parentDepth: depth, charge: false, limits: &limits, op: op.op.rawValue, index: index)
            try locating(index) {
                if op.op == .add { try doc.add(node, at: op.path) } else { try doc.replace(with: node, at: op.path) }
            }
        case .remove:
            _ = try remove(at: op.path, in: &doc, index: index)
        case .move:
            try applyMove(op, to: &doc, index: index, limits: &limits)
        case .copy:
            let from = try required(op.from, "from", op, index)
            let source = try locating(index) { try doc.node(at: from) }
            try checkPlacement(of: source, parentDepth: depth, charge: true, limits: &limits, op: "copy", index: index)
            let copy = WorkingNode.value(source.snapshot)
            try locating(index) { try doc.add(copy, at: op.path) }
        case .test:
            let value = try required(op.value, "value", op, index)
            let target = try locating(index) { try doc.node(at: op.path) }
            guard target.snapshot == value else {
                throw JSONPatchError(kind: .testFailed, operationIndex: index,
                                     detail: "value at \(op.path.string.debugDescription) is not equal to the test value")
            }
        }
    }

    private func remove(at path: JSONPointer, in doc: inout WorkingDocument, index: Int) throws -> WorkingNode {
        if path.tokens.isEmpty {
            throw JSONPatchError(kind: .cannotModifyRoot, operationIndex: index, detail: "cannot remove the root")
        }
        return try locating(index) { try doc.remove(at: path) }
    }

    private func applyMove(_ op: JSONPatchOperation, to doc: inout WorkingDocument, index: Int,
                           limits: inout ApplyLimits) throws {
        let from = try required(op.from, "from", op, index)
        // The value must exist, even when it stays where it is.
        let node = try locating(index) { try doc.node(at: from) }
        if from == op.path { return }
        // The from location must not be a proper prefix of the path.
        if op.path.tokens.starts(with: from.tokens, by: jsonStringsEqual) {
            throw JSONPatchError(kind: .moveIntoChild, operationIndex: index,
                                 detail: "cannot move a value into one of its own children")
        }
        if op.path.tokens.count > from.tokens.count {
            // Moving a value deeper: check that its deepest part still fits.
            try checkPlacement(of: node, parentDepth: op.path.tokens.count, charge: true,
                               limits: &limits, op: "move", index: index)
        }
        let moved = try remove(at: from, in: &doc, index: index)
        try locating(index) { try doc.add(moved, at: op.path) }
    }
}
