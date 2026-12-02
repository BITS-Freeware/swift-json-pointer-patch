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
    public func apply(to document: JSONValue) throws -> JSONValue {
        var doc = document
        for (i, op) in operations.enumerated() {
            doc = try applyOne(op, to: doc, index: i)
        }
        return doc
    }

    // MARK: - Parsing operations

    private static func parseOperation(_ value: JSONValue, index: Int) throws -> JSONPatchOperation {
        guard case .object(let members) = value else {
            throw JSONPatchError(kind: .invalidPatchDocument, operationIndex: index,
                                 detail: "operation is not a JSON object")
        }
        func field(_ name: String) -> JSONValue? {
            members.first(where: { $0.key == name })?.value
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

    private func resolveParentAndLast(_ pointer: JSONPointer, in doc: JSONValue, index: Int) throws -> (parent: JSONValue, last: String?) {
        do {
            return try pointer.resolveParentAndLast(in: doc)
        } catch let e as JSONPointerError {
            throw wrapPointerError(e, index: index)
        }
    }

    private func applyOne(_ op: JSONPatchOperation, to doc: JSONValue, index: Int) throws -> JSONValue {
        switch op.op {
        case .add:
            return try applyAdd(op, to: doc, index: index)
        case .remove:
            return try applyRemove(op, to: doc, index: index)
        case .replace:
            return try applyReplace(op, to: doc, index: index)
        case .move:
            return try applyMove(op, to: doc, index: index)
        case .copy:
            return try applyCopy(op, to: doc, index: index)
        case .test:
            return try applyTest(op, to: doc, index: index)
        }
    }

    private func applyAdd(_ op: JSONPatchOperation, to doc: JSONValue, index: Int) throws -> JSONValue {
        guard let value = op.value else {
            throw JSONPatchError(kind: .missingField, operationIndex: index, detail: "add has no value")
        }
        if op.path.tokens.isEmpty {
            return value
        }
        let (parent, lastOpt) = try resolveParentAndLast(op.path, in: doc, index: index)
        guard let last = lastOpt else {
            throw JSONPatchError(kind: .targetDoesNotExist, operationIndex: index,
                                 detail: "internal: no last token")
        }
        let newParent = try addInto(parent, last: last, value: value, index: index)
        return try setParent(op.path.tokens.dropLast(), in: doc, to: newParent)
    }

    private func addInto(_ parent: JSONValue, last: String, value: JSONValue, index: Int) throws -> JSONValue {
        if let entries = parent.objectValue {
            var newEntries = entries
            if let pos = newEntries.firstIndex(where: { $0.key == last }) {
                newEntries[pos] = JSONMember(key: last, value: value)
            } else {
                newEntries.append(JSONMember(key: last, value: value))
            }
            return .object(newEntries)
        }
        if let arr = parent.arrayValue {
            let insertAt: Int
            if last == "-" {
                insertAt = arr.count
            } else {
                guard let idx = JSONPointer.parseArrayIndex(last) else {
                    throw JSONPatchError(kind: .invalidArrayIndex, operationIndex: index,
                                         detail: "\u{201C}\(last)\u{201D} is not a valid array index")
                }
                guard idx <= arr.count else {
                    throw JSONPatchError(kind: .invalidArrayIndex, operationIndex: index,
                                         detail: "index \(idx) is greater than the array length \(arr.count)")
                }
                insertAt = idx
            }
            var newArr = arr
            newArr.insert(value, at: insertAt)
            return .array(newArr)
        }
        throw JSONPatchError(kind: .targetDoesNotExist, operationIndex: index,
                             detail: "cannot add into a non-container")
    }

    private func applyRemove(_ op: JSONPatchOperation, to doc: JSONValue, index: Int) throws -> JSONValue {
        if op.path.tokens.isEmpty {
            throw JSONPatchError(kind: .cannotModifyRoot, operationIndex: index,
                                 detail: "cannot remove the root")
        }
        let (parent, lastOpt) = try resolveParentAndLast(op.path, in: doc, index: index)
        guard let last = lastOpt else {
            throw JSONPatchError(kind: .targetDoesNotExist, operationIndex: index,
                                 detail: "internal: no last token")
        }
        let newParent = try removeFrom(parent, last: last, index: index)
        return try setParent(op.path.tokens.dropLast(), in: doc, to: newParent)
    }

    private func removeFrom(_ parent: JSONValue, last: String, index: Int) throws -> JSONValue {
        if let entries = parent.objectValue {
            guard let pos = entries.firstIndex(where: { $0.key == last }) else {
                throw JSONPatchError(kind: .targetDoesNotExist, operationIndex: index,
                                     detail: "no member \u{201C}\(last)\u{201D} to remove")
            }
            var newEntries = entries
            newEntries.remove(at: pos)
            return .object(newEntries)
        }
        if let arr = parent.arrayValue {
            guard last != "-", let idx = JSONPointer.parseArrayIndex(last), idx < arr.count else {
                throw JSONPatchError(kind: .invalidArrayIndex, operationIndex: index,
                                     detail: "\u{201C}\(last)\u{201D} is not a valid array index to remove")
            }
            var newArr = arr
            newArr.remove(at: idx)
            return .array(newArr)
        }
        throw JSONPatchError(kind: .targetDoesNotExist, operationIndex: index,
                             detail: "cannot remove from a non-container")
    }

    private func applyReplace(_ op: JSONPatchOperation, to doc: JSONValue, index: Int) throws -> JSONValue {
        guard let value = op.value else {
            throw JSONPatchError(kind: .missingField, operationIndex: index, detail: "replace has no value")
        }
        if op.path.tokens.isEmpty {
            return value
        }
        let (parent, lastOpt) = try resolveParentAndLast(op.path, in: doc, index: index)
        guard let last = lastOpt else {
            throw JSONPatchError(kind: .targetDoesNotExist, operationIndex: index,
                                 detail: "internal: no last token")
        }
        let newParent = try replaceIn(parent, last: last, value: value, index: index)
        return try setParent(op.path.tokens.dropLast(), in: doc, to: newParent)
    }

    private func replaceIn(_ parent: JSONValue, last: String, value: JSONValue, index: Int) throws -> JSONValue {
        if let entries = parent.objectValue {
            guard let pos = entries.firstIndex(where: { $0.key == last }) else {
                throw JSONPatchError(kind: .targetDoesNotExist, operationIndex: index,
                                     detail: "no member \u{201C}\(last)\u{201D} to replace")
            }
            var newEntries = entries
            newEntries[pos] = JSONMember(key: last, value: value)
            return .object(newEntries)
        }
        if let arr = parent.arrayValue {
            guard last != "-", let idx = JSONPointer.parseArrayIndex(last), idx < arr.count else {
                throw JSONPatchError(kind: .invalidArrayIndex, operationIndex: index,
                                     detail: "\u{201C}\(last)\u{201D} is not a valid array index to replace")
            }
            var newArr = arr
            newArr[idx] = value
            return .array(newArr)
        }
        throw JSONPatchError(kind: .targetDoesNotExist, operationIndex: index,
                             detail: "cannot replace inside a non-container")
    }

    private func applyMove(_ op: JSONPatchOperation, to doc: JSONValue, index: Int) throws -> JSONValue {
        guard let from = op.from else {
            throw JSONPatchError(kind: .missingField, operationIndex: index, detail: "move has no from")
        }
        // The from location must not be a proper prefix of the path.
        if from.tokens.count < op.path.tokens.count &&
            Array(op.path.tokens.prefix(from.tokens.count)) == from.tokens {
            throw JSONPatchError(kind: .moveIntoChild, operationIndex: index,
                                 detail: "cannot move a value into one of its own children")
        }
        // Resolve the value to move (must exist).
        let moved = try resolve(from, in: doc, index: index)
        // Remove it, then add it at the target.
        var doc = doc
        doc = try applyRemove(JSONPatchOperation(op: .remove, path: from), to: doc, index: index)
        doc = try applyAdd(JSONPatchOperation(op: .add, path: op.path, value: moved), to: doc, index: index)
        return doc
    }

    private func applyCopy(_ op: JSONPatchOperation, to doc: JSONValue, index: Int) throws -> JSONValue {
        guard let from = op.from else {
            throw JSONPatchError(kind: .missingField, operationIndex: index, detail: "copy has no from")
        }
        let copied = try resolve(from, in: doc, index: index)
        return try applyAdd(JSONPatchOperation(op: .add, path: op.path, value: copied), to: doc, index: index)
    }

    private func applyTest(_ op: JSONPatchOperation, to doc: JSONValue, index: Int) throws -> JSONValue {
        guard let value = op.value else {
            throw JSONPatchError(kind: .missingField, operationIndex: index, detail: "test has no value")
        }
        let target = try resolve(op.path, in: doc, index: index)
        guard target == value else {
            throw JSONPatchError(kind: .testFailed, operationIndex: index,
                                 detail: "value at \(op.path.string) is not equal to the test value")
        }
        return doc
    }

    // MARK: - Setting a parent back into the document

    /// Replace the value at `parentPath` (a list of reference tokens) in
    /// `doc` with `newParent`. The parent path addresses a container that
    /// already exists in the document.
    private func setParent(_ parentPath: ArraySlice<String>, in doc: JSONValue, to newParent: JSONValue) throws -> JSONValue {
        let path = Array(parentPath)
        if path.isEmpty {
            return newParent
        }
        // Walk down to the parent's parent, then set the last token.
        let (grandParent, lastOpt) = try JSONPointer(tokens: path).resolveParentAndLast(in: doc)
        guard let last = lastOpt else {
            throw JSONPatchError(kind: .targetDoesNotExist, operationIndex: -1,
                                 detail: "internal: no last token in setParent")
        }
        let newGrandParent = try setMember(grandParent, last: last, value: newParent)
        return try setParent(path.dropLast(), in: doc, to: newGrandParent)
    }

    private func setMember(_ parent: JSONValue, last: String, value: JSONValue) throws -> JSONValue {
        if let entries = parent.objectValue {
            guard let pos = entries.firstIndex(where: { $0.key == last }) else {
                throw JSONPatchError(kind: .targetDoesNotExist, operationIndex: -1,
                                     detail: "internal: parent member \u{201C}\(last)\u{201D} not found")
            }
            var newEntries = entries
            newEntries[pos] = JSONMember(key: last, value: value)
            return .object(newEntries)
        }
        if let arr = parent.arrayValue {
            guard last != "-", let idx = JSONPointer.parseArrayIndex(last), idx < arr.count else {
                throw JSONPatchError(kind: .invalidArrayIndex, operationIndex: -1,
                                     detail: "internal: parent index \u{201C}\(last)\u{201D} not found")
            }
            var newArr = arr
            newArr[idx] = value
            return .array(newArr)
        }
        throw JSONPatchError(kind: .targetDoesNotExist, operationIndex: -1,
                             detail: "internal: cannot set member in a non-container")
    }
}
