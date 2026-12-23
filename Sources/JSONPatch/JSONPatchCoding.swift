import Foundation

// A patch document as JSON, in both directions.

extension JSONPatch: Codable {
    /// Read a patch from its JSON form: an array of operation objects.
    /// Members that RFC 6902 does not define are ignored.
    ///
    /// Throws a `JSONPatchError` that names the first bad operation.
    public init(_ document: JSONValue) throws {
        guard case .array(let operations) = document else {
            throw JSONPatchError(kind: .invalidPatchDocument, operationIndex: -1,
                                 detail: "patch document is not a JSON array")
        }
        self.init(operations: try operations.enumerated().map { try JSONPatchOperation($1, index: $0) })
    }

    /// Parse a JSON Patch document from its JSON serialization: a JSON
    /// array of operation objects.
    public init(from data: Data) throws {
        try self.init(JSONParser.parse(data))
    }

    /// Parse a JSON Patch document from a JSON string.
    public init(fromJSONString string: String) throws {
        try self.init(JSONParser.parse(string))
    }

    /// The patch in its JSON form. `JSONSerializer` turns it into text, to
    /// send as `application/json-patch+json`.
    public var jsonValue: JSONValue {
        .array(operations.map(\.jsonValue))
    }

    public init(from decoder: Decoder) throws {
        let document = try JSONValue(from: decoder)
        do {
            try self.init(document)
        } catch let error as JSONPatchError {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: error.description))
        }
    }

    public func encode(to encoder: Encoder) throws {
        try jsonValue.encode(to: encoder)
    }
}

extension JSONMergePatch: Codable {
    public init(from decoder: Decoder) throws {
        self.init(try JSONValue(from: decoder))
    }

    public func encode(to encoder: Encoder) throws {
        try value.encode(to: encoder)
    }
}

extension JSONPatchOperation {
    /// The operation as a JSON object.
    public var jsonValue: JSONValue {
        var members = [JSONMember(key: "op", value: .string(op.rawValue))]
        if let from { members.append(JSONMember(key: "from", value: .string(from.string))) }
        members.append(JSONMember(key: "path", value: .string(path.string)))
        if let value { members.append(JSONMember(key: "value", value: value)) }
        return .object(members)
    }

    fileprivate init(_ document: JSONValue, index: Int) throws {
        func fail(_ kind: JSONPatchError.Kind, _ detail: String) -> JSONPatchError {
            JSONPatchError(kind: kind, operationIndex: index, detail: detail)
        }
        guard document.isObject else { throw fail(.invalidPatchDocument, "operation is not a JSON object") }
        guard let name = document.member("op")?.stringValue, let op = Op(rawValue: name) else {
            throw fail(.unknownOperation, "missing or invalid \"op\"")
        }
        func pointer(_ member: String) throws -> JSONPointer {
            guard let string = document.member(member)?.stringValue else {
                throw fail(.missingField, "missing \"\(member)\" for \(name)")
            }
            do {
                return try JSONPointer(string: string)
            } catch {
                throw fail(.invalidPatchDocument, "\"\(member)\": \(error)")
            }
        }
        let path = try pointer("path")
        switch op {
        case .add, .replace, .test:
            guard let value = document.member("value") else { throw fail(.missingField, "missing \"value\" for \(name)") }
            self.init(op: op, path: path, value: value)
        case .move, .copy:
            self.init(op: op, path: path, from: try pointer("from"))
        case .remove:
            self.init(op: op, path: path)
        }
    }
}
