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
        if var members = node.takeObject() {
            guard let pos = members.firstIndex(where: { jsonStringsEqual($0.key, token) }) else {
                node = .object(members)
                throw wrap(JSONPointerError(kind: .missingKey, token: token, pointer: path.string), index)
            }
            var child = members[pos].value
            members[pos] = JSONMember(key: members[pos].key, value: .null)
            defer {
                members[pos] = JSONMember(key: members[pos].key, value: child)
                node = .object(members)
            }
            try descend(&child, tokens: tokens.dropFirst(), path: path, index: index, body)
        } else if var elements = node.takeArray() {
            defer { node = .array(elements) }
            if token == "-" {
                throw wrap(JSONPointerError(kind: .pastEnd, token: token, pointer: path.string), index)
            }
            guard let i = JSONPointer.parseArrayIndex(token) else {
                throw wrap(JSONPointerError(kind: .invalidArrayIndex, token: token, pointer: path.string), index)
            }
            guard i < elements.count else {
                throw wrap(JSONPointerError(kind: .indexOutOfRange, token: token, pointer: path.string), index)
            }
            var child = elements[i]
            elements[i] = .null
            defer { elements[i] = child }
            try descend(&child, tokens: tokens.dropFirst(), path: path, index: index, body)
        } else {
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
            if var members = parent.takeObject() {
                defer { parent = .object(members) }
                if let pos = members.firstIndex(where: { jsonStringsEqual($0.key, last) }) {
                    members[pos] = JSONMember(key: last, value: value)
                } else {
                    members.append(JSONMember(key: last, value: value))
                }
            } else if var elements = parent.takeArray() {
                defer { parent = .array(elements) }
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
                elements.insert(value, at: insertAt)
            } else {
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
            if var members = parent.takeObject() {
                defer { parent = .object(members) }
                guard let pos = members.firstIndex(where: { jsonStringsEqual($0.key, last) }) else {
                    throw JSONPatchError(kind: .targetDoesNotExist, operationIndex: index,
                                         detail: "no member \u{201C}\(last)\u{201D} to remove")
                }
                removed = members.remove(at: pos).value
            } else if var elements = parent.takeArray() {
                defer { parent = .array(elements) }
                guard last != "-", let idx = JSONPointer.parseArrayIndex(last), idx < elements.count else {
                    throw JSONPatchError(kind: .invalidArrayIndex, operationIndex: index,
                                         detail: "\u{201C}\(last)\u{201D} is not a valid array index to remove")
                }
                removed = elements.remove(at: idx)
            } else {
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
            if var members = parent.takeObject() {
                defer { parent = .object(members) }
                guard let pos = members.firstIndex(where: { jsonStringsEqual($0.key, last) }) else {
                    throw JSONPatchError(kind: .targetDoesNotExist, operationIndex: index,
                                         detail: "no member \u{201C}\(last)\u{201D} to replace")
                }
                members[pos] = JSONMember(key: members[pos].key, value: value)
            } else if var elements = parent.takeArray() {
                defer { parent = .array(elements) }
                guard last != "-", let idx = JSONPointer.parseArrayIndex(last), idx < elements.count else {
                    throw JSONPatchError(kind: .invalidArrayIndex, operationIndex: index,
                                         detail: "\u{201C}\(last)\u{201D} is not a valid array index to replace")
                }
                elements[idx] = value
            } else {
                throw JSONPatchError(kind: .targetDoesNotExist, operationIndex: index,
                                     detail: "cannot replace inside a non-container")
            }
        }
    }
}

extension JSONValue {
    /// Move the array payload out and leave `.null` behind, so the caller
    /// holds the only reference to the buffer and can edit it in place.
    /// (Binding the payload in a `switch` keeps a second reference alive
    /// for the whole case body, which made every edit copy the array.)
    mutating func takeArray() -> [JSONValue]? {
        guard case .array(let elements) = self else { return nil }
        self = .null
        return elements
    }

    /// Like `takeArray()`, for an object's members.
    mutating func takeObject() -> [JSONMember]? {
        guard case .object(let members) = self else { return nil }
        self = .null
        return members
    }
}
