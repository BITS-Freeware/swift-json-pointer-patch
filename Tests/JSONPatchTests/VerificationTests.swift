import XCTest
@testable import JSONPatch

/// Regression tests from the verification pass over the audit fixes:
/// pointer fragments with a byte order mark, copy amplification, nesting
/// created by patches, and diff and merge-patch cost on deep documents.
final class VerificationTests: XCTestCase {
    private func int(_ i: Int) -> JSONValue { .number(JSONNumber(int: Int64(i))) }

    /// `depth` nested arrays: depth 1 is `[]`.
    private func chain(_ depth: Int) -> JSONValue {
        var v = JSONValue.array([])
        for _ in 1..<depth { v = .array([v]) }
        return v
    }

    // MARK: - URI fragments

    func testFragmentWithLeadingByteOrderMarkIsNotAPointer() throws {
        // U+FEFF before the "/" means the decoded pointer does not start
        // with "/"; it must not be dropped as if it were a file BOM.
        XCTAssertThrowsError(try JSONPointer(uriFragment: "#%EF%BB%BF/a"))
        let p = try JSONPointer(uriFragment: "#/%EF%BB%BFa")
        XCTAssertEqual(p.tokens.first.map { Array($0.unicodeScalars.map(\.value)) }, [0xFEFF, 0x61])
    }
}
