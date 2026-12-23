/// The document while `JSONPatch.apply` edits it.
///
/// A container is opened (turned into a mutable object of its own) the first
/// time a path goes through it, and everything below it stays a plain
/// `JSONValue` until then. Edits of an opened container neither copy it nor
/// search it member by member, so a long patch takes time proportional to
/// its length. The patched value is put together once, at the end.
enum WorkingNode {
    case value(JSONValue)
    case object(WorkingObject)
    case array(WorkingArray)

    /// The node as a plain value.
    var snapshot: JSONValue {
        switch self {
        case .value(let value): return value
        case .object(let object): return .object(object.members)
        case .array(let array): return .array(array.elements.map(\.snapshot))
        }
    }
}

final class WorkingArray {
    var elements: [WorkingNode]

    init(_ elements: [JSONValue]) {
        self.elements = elements.map { .value($0) }
    }
}

final class WorkingObject {
    private var keys: [String]
    /// The members' values, with nil where a member was removed.
    private var nodes: [WorkingNode?]
    /// The position of each key, built when enough lookups were made to pay
    /// for it.
    private var positions: [ScalarKey: Int]?
    private var searches = 0

    init(_ members: [JSONMember]) {
        keys = members.map(\.key)
        nodes = members.map { .value($0.value) }
    }

    /// The members left, in order.
    var members: [JSONMember] {
        zip(keys, nodes).compactMap { key, node in node.map { JSONMember(key: key, value: $0.snapshot) } }
    }

    var liveNodes: [WorkingNode] { nodes.compactMap { $0 } }

    /// The position of the (first) member with this key.
    func position(of key: String) -> Int? {
        if let positions { return positions[ScalarKey(key)] }
        searches += 1
        if searches > 4, let built = index() {
            positions = built
            return built[ScalarKey(key)]
        }
        return keys.indices.first { nodes[$0] != nil && jsonStringsEqual(keys[$0], key) }
    }

    /// Nil when two members have the same key, which only an object built in
    /// code can have: removing the first would uncover the second.
    private func index() -> [ScalarKey: Int]? {
        var result: [ScalarKey: Int] = [:]
        result.reserveCapacity(keys.count)
        for i in keys.indices where nodes[i] != nil {
            if result.updateValue(i, forKey: ScalarKey(keys[i])) != nil { return nil }
        }
        return result
    }

    subscript(position: Int) -> WorkingNode {
        get { nodes[position] ?? .value(.null) }
        set { nodes[position] = newValue }
    }

    func append(_ node: WorkingNode, forKey key: String) {
        positions?[ScalarKey(key)] = keys.count
        keys.append(key)
        nodes.append(node)
    }

    func remove(at position: Int) -> WorkingNode {
        defer { nodes[position] = nil }
        positions?.removeValue(forKey: ScalarKey(keys[position]))
        return self[position]
    }
}

struct WorkingDocument {
    var root: WorkingNode

    init(_ value: JSONValue) {
        root = .value(value)
    }

    /// Opens `node` when it is a container.
    private static func open(_ node: WorkingNode) -> WorkingNode {
        switch node {
        case .value(.object(let members)): return .object(WorkingObject(members))
        case .value(.array(let elements)): return .array(WorkingArray(elements))
        default: return node
        }
    }

    /// The node that holds the last token of `path`, opened along the way.
    private mutating func parent(of path: JSONPointer) throws -> WorkingNode {
        root = Self.open(root)
        var current = root
        for token in path.tokens.dropLast() {
            let child: WorkingNode
            switch current {
            case .object(let object):
                guard let position = object.position(of: token) else { throw path.error(.missingKey, token) }
                child = Self.open(object[position])
                object[position] = child
            case .array(let array):
                let position = try path.position(token, count: array.elements.count)
                child = Self.open(array.elements[position])
                array.elements[position] = child
            case .value:
                throw path.error(.wrongType, token)
            }
            current = child
        }
        return current
    }

    /// The node at `path`.
    mutating func node(at path: JSONPointer) throws -> WorkingNode {
        guard let last = path.tokens.last else { return root }
        switch try parent(of: path) {
        case .object(let object):
            guard let position = object.position(of: last) else { throw path.error(.missingKey, last) }
            return object[position]
        case .array(let array):
            return array.elements[try path.position(last, count: array.elements.count)]
        case .value:
            throw path.error(.wrongType, last)
        }
    }

    mutating func add(_ node: WorkingNode, at path: JSONPointer) throws {
        guard let last = path.tokens.last else {
            root = node
            return
        }
        switch try parent(of: path) {
        case .object(let object):
            if let position = object.position(of: last) {
                object[position] = node
            } else {
                object.append(node, forKey: last)
            }
        case .array(let array):
            let count = array.elements.count
            array.elements.insert(node, at: last == "-" ? count : try path.editPosition(last, count: count + 1))
        case .value:
            throw path.error(.wrongType, last)
        }
    }

    /// Replaces the node at `path`, which must exist.
    mutating func replace(with node: WorkingNode, at path: JSONPointer) throws {
        guard let last = path.tokens.last else {
            root = node
            return
        }
        switch try parent(of: path) {
        case .object(let object):
            guard let position = object.position(of: last) else { throw path.error(.missingKey, last) }
            object[position] = node
        case .array(let array):
            array.elements[try path.editPosition(last, count: array.elements.count)] = node
        case .value:
            throw path.error(.wrongType, last)
        }
    }

    /// Removes and returns the node at `path`, which must not be the root.
    mutating func remove(at path: JSONPointer) throws -> WorkingNode {
        let last = path.tokens.last ?? ""
        switch try parent(of: path) {
        case .object(let object):
            guard let position = object.position(of: last) else { throw path.error(.missingKey, last) }
            return object.remove(at: position)
        case .array(let array):
            return array.elements.remove(at: try path.editPosition(last, count: array.elements.count))
        case .value:
            throw path.error(.wrongType, last)
        }
    }
}

/// The last token of an edit is no position in its array.
struct EditPositionError: Error {
    let cause: JSONPointerError
}

private extension JSONPointer {
    func editPosition(_ token: String, count: Int) throws -> Int {
        do {
            return try position(token, count: count)
        } catch let error as JSONPointerError {
            throw EditPositionError(cause: error)
        }
    }
}
