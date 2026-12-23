/// Object-key comparison by code points.
///
/// JSON (RFC 8259 section 8.3) and JSON Pointer (RFC 6901)
/// compare member names by their Unicode code points, not by canonical
/// equivalence, so a precomposed "e-acute" and "e" plus a combining
/// accent are two different keys. Swift's `String ==` uses canonical
/// equivalence, so every key and string comparison in this module goes
/// through these helpers, which compare UTF-8 bytes (equal bytes if and
/// only if equal code points).
func jsonStringsEqual(_ a: String, _ b: String) -> Bool {
    // The length tells most keys apart, without touching their bytes.
    guard a.utf8.count == b.utf8.count else { return false }
    var a = a, b = b
    return a.withUTF8 { a in b.withUTF8 { b in a.elementsEqual(b) } }
}

/// A dictionary key that hashes and compares by code points.
struct ScalarKey: Hashable {
    let string: String

    init(_ string: String) {
        self.string = string
    }

    static func == (lhs: ScalarKey, rhs: ScalarKey) -> Bool {
        jsonStringsEqual(lhs.string, rhs.string)
    }

    func hash(into hasher: inout Hasher) {
        var s = string
        s.withUTF8 { hasher.combine(bytes: UnsafeRawBufferPointer($0)) }
    }
}
