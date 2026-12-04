/// In-place edits used by `JSONPatch.apply`.
///
/// Each edit walks down to the parent container by taking the payload out
/// of the enclosing enum (so the buffer is uniquely referenced and Swift
/// does not copy it), edits it, and puts it back. A failed edit can leave
/// part of the private working copy emptied, which is fine because
/// `apply` discards the copy on error.
extension JSONPatch {
    /// Run `body` on the container that holds the final token of `path`.
    fileprivate func withParent(of path: JSONPointer, in node: inout JSONValue, index: Int,
                                _ body: (inout JSONValue, String) throws -> Void) throws {
        guard let last = path.tokens.last else {
            throw JSONPatchError(kind: .cannotModifyRoot, operationIndex: index,
                                 detail: "operation needs a parent but the path is the root")
        }
        try descend(&node, tokens: path.tokens.dropLast(), path: path, index: index) { parent in
            try body(&parent, last)
        }
    }

    private func descend(_ node: inout JSONValue, tokens: ArraySlice<String>, path: JSONPointer,
                         index: Int, _ body: (inout JSONValue) throws -> Void) throws {
        guard let token = tokens.first else {
            try body(&node)
            return
        }
        switch node {
        case .object(var members):
            guard let pos = members.firstIndex(where: { jsonStringsEqual($0.key, token) }) else {
                throw wrap(JSONPointerError(kind: .missingKey, token: token, pointer: path.string), index)
            }
            node = .null
            var child = members[pos].value
            members[pos] = JSONMember(key: token, value: .null)
            defer {
                members[pos] = JSONMember(key: members[pos].key, value: child)
                node = .object(members)
            }
            try descend(&child, tokens: tokens.dropFirst(), path: path, index: index, body)
        case .array(var elements):
            if token == "-" {
                throw wrap(JSONPointerError(kind: .pastEnd, token: token, pointer: path.string), index)
            }
            guard let i = JSONPointer.parseArrayIndex(token) else {
                throw wrap(JSONPointerError(kind: .invalidArrayIndex, token: token, pointer: path.string), index)
            }
            guard i < elements.count else {
                throw wrap(JSONPointerError(kind: .indexOutOfRange, token: token, pointer: path.string), index)
            }
            node = .null
            var child = elements[i]
            elements[i] = .null
            defer {
                elements[i] = child
                node = .array(elements)
            }
            try descend(&child, tokens: tokens.dropFirst(), path: path, index: index, body)
        default:
            throw wrap(JSONPointerError(kind: .wrongType, token: token, pointer: path.string), index)
        }
    }

    private func wrap(_ e: JSONPointerError, _ index: Int) -> JSONPatchError {
        JSONPatchError(kind: e.kind == .invalidArrayIndex ? .invalidArrayIndex : .targetDoesNotExist,
                       operationIndex: index, detail: e.description)
    }

    // MARK: - Edits

    func add(_ value: JSONValue, at path: JSONPointer, in doc: inout JSONValue, index: Int) throws {
        if path.tokens.isEmpty {
            doc = value
            return
        }
        try withParent(of: path, in: &doc, index: index) { parent, last in
            switch parent {
            case .object(var members):
                parent = .null
                defer { parent = .object(members) }
                if let pos = members.firstIndex(where: { jsonStringsEqual($0.key, last) }) {
                    members[pos] = JSONMember(key: last, value: value)
                } else {
                    members.append(JSONMember(key: last, value: value))
                }
            case .array(var elements):
                let insertAt: Int
                if last == "-" {
                    insertAt = elements.count
                } else {
                    guard let idx = JSONPointer.parseArrayIndex(last) else {
                        throw JSONPatchError(kind: .invalidArrayIndex, operationIndex: index,
                                             detail: "\u{201C}\(last)\u{201D} is not a valid array index")
                    }
                    guard idx <= elements.count else {
                        throw JSONPatchError(kind: .invalidArrayIndex, operationIndex: index,
                                             detail: "index \(idx) is greater than the array length \(elements.count)")
                    }
                    insertAt = idx
                }
                parent = .null
                elements.insert(value, at: insertAt)
                parent = .array(elements)
            default:
                throw JSONPatchError(kind: .targetDoesNotExist, operationIndex: index,
                                     detail: "cannot add into a non-container")
            }
        }
    }

    /// Remove the value at `path` and return it.
    func remove(at path: JSONPointer, in doc: inout JSONValue, index: Int) throws -> JSONValue {
        if path.tokens.isEmpty {
            throw JSONPatchError(kind: .cannotModifyRoot, operationIndex: index,
                                 detail: "cannot remove the root")
        }
        var removed = JSONValue.null
        try withParent(of: path, in: &doc, index: index) { parent, last in
            switch parent {
            case .object(var members):
                guard let pos = members.firstIndex(where: { jsonStringsEqual($0.key, last) }) else {
                    throw JSONPatchError(kind: .targetDoesNotExist, operationIndex: index,
                                         detail: "no member \u{201C}\(last)\u{201D} to remove")
                }
                parent = .null
                removed = members.remove(at: pos).value
                parent = .object(members)
            case .array(var elements):
                guard last != "-", let idx = JSONPointer.parseArrayIndex(last), idx < elements.count else {
                    throw JSONPatchError(kind: .invalidArrayIndex, operationIndex: index,
                                         detail: "\u{201C}\(last)\u{201D} is not a valid array index to remove")
                }
                parent = .null
                removed = elements.remove(at: idx)
                parent = .array(elements)
            default:
                throw JSONPatchError(kind: .targetDoesNotExist, operationIndex: index,
                                     detail: "cannot remove from a non-container")
            }
        }
        return removed
    }

    func replace(with value: JSONValue, at path: JSONPointer, in doc: inout JSONValue, index: Int) throws {
        if path.tokens.isEmpty {
            doc = value
            return
        }
        try withParent(of: path, in: &doc, index: index) { parent, last in
            switch parent {
            case .object(var members):
                guard let pos = members.firstIndex(where: { jsonStringsEqual($0.key, last) }) else {
                    throw JSONPatchError(kind: .targetDoesNotExist, operationIndex: index,
                                         detail: "no member \u{201C}\(last)\u{201D} to replace")
                }
                parent = .null
                members[pos] = JSONMember(key: members[pos].key, value: value)
                parent = .object(members)
            case .array(var elements):
                guard last != "-", let idx = JSONPointer.parseArrayIndex(last), idx < elements.count else {
                    throw JSONPatchError(kind: .invalidArrayIndex, operationIndex: index,
                                         detail: "\u{201C}\(last)\u{201D} is not a valid array index to replace")
                }
                parent = .null
                elements[idx] = value
                parent = .array(elements)
            default:
                throw JSONPatchError(kind: .targetDoesNotExist, operationIndex: index,
                                     detail: "cannot replace inside a non-container")
            }
        }
    }
}
