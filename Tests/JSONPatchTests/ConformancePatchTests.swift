import XCTest
import Foundation
@testable import JSONPatch

/// Conformance tests against the vendored `json-patch-tests` suite
/// (github.com/json-patch/json-patch-tests, Apache-2.0).
///
/// Each case is a JSON object with `doc` (the target document), `patch`
/// (the operations), and either `expected` (the result of applying the
/// patch) or `error` (the patch must fail). Cases marked `disabled`
/// upstream are skipped and listed in `STATUS.md` with the reason.
final class ConformancePatchTests: XCTestCase {

    /// The vendored `json-patch-tests` directory, relative to this file.
    private var suiteDir: URL? {
        let thisFile = URL(fileURLWithPath: #file)
        let testsDir = thisFile.deletingLastPathComponent()      // Tests/JSONPatchTests
        let packageTests = testsDir.deletingLastPathComponent()   // Tests
        return packageTests
            .appendingPathComponent("Conformance")
            .appendingPathComponent("json-patch-tests")
    }

    private enum ConformanceError: Error { case missingFile(String) }

    private func loadCases(_ name: String) throws -> [JSONValue] {
        guard let dir = suiteDir else {
            throw ConformanceError.missingFile(name)
        }
        let url = dir.appendingPathComponent(name)
        let data = try Data(contentsOf: url)
        // The suite files contain intentionally malformed cases (duplicate
        // `op` members) that are marked `disabled`; load leniently so the
        // *patch* — not the parser — is what rejects them.
        let value = try JSONParser.parseLenient(data)
        guard case .array(let cases) = value else {
            throw ConformanceError.missingFile(name)
        }
        return cases
    }

    /// Read a named field from a JSON object case.
    private func field(_ caseObj: JSONValue, _ name: String) -> JSONValue? {
        guard case .object(let members) = caseObj else { return nil }
        return members.first(where: { $0.key == name })?.value
    }

    private func isDisabled(_ caseObj: JSONValue) -> Bool {
        guard case .bool(let b)? = field(caseObj, "disabled") else { return false }
        return b
    }

    private func run(_ cases: [JSONValue]) throws {
        var passed = 0
        var skipped = 0
        for caseObj in cases {
            let comment = {
                if case .string(let s)? = field(caseObj, "comment") { return s }
                return "<no comment>"
            }()
            if isDisabled(caseObj) {
                skipped += 1
                continue
            }
            let doc = try XCTUnwrap(field(caseObj, "doc"), "\(comment): missing doc")
            let patchValue = try XCTUnwrap(field(caseObj, "patch"), "\(comment): missing patch")
            let patchText = JSONSerializer.serialize(patchValue)

            if field(caseObj, "error") != nil {
                // Expected to fail: the patch must be rejected, whether at
                // decode time (a malformed operation) or apply time (a
                // pointer that does not resolve).
                XCTAssertThrowsError(try {
                    let patch = try JSONPatch(fromJSONString: patchText)
                    _ = try patch.apply(to: doc)
                }(), "\(comment): expected an error but the patch applied")
            } else {
                let expected = try XCTUnwrap(field(caseObj, "expected"), "\(comment): missing expected")
                let patch = try JSONPatch(fromJSONString: patchText)
                let result = try patch.apply(to: doc)
                XCTAssertEqual(result, expected, "\(comment): wrong result")
            }
            passed += 1
        }
        // Report the counts so the pass count is visible in the log.
        print("json-patch-tests: \(passed) passed, \(skipped) skipped (disabled)")
    }

    func testTestsJSON() throws {
        let cases = try loadCases("tests.json")
        XCTAssertEqual(cases.count, 95, "expected 95 cases in tests.json")
        try run(cases)
    }

    func testSpecTestsJSON() throws {
        let cases = try loadCases("spec_tests.json")
        XCTAssertEqual(cases.count, 17, "expected 17 cases in spec_tests.json")
        try run(cases)
    }

    /// The disabled cases are skipped on purpose. Pin the set so a silent
    /// change to the vendored data (or to which cases we skip) is caught.
    /// See `STATUS.md` for the reason each is skipped.
    func testDisabledCasesAreSkipped() throws {
        let a = try loadCases("tests.json")
        let b = try loadCases("spec_tests.json")
        let all = a + b
        let disabled = all.filter { isDisabled($0) }
        XCTAssertEqual(disabled.count, 4, "expected 4 disabled cases")
        let comments = disabled.compactMap {
            if case .string(let s)? = field($0, "comment") { return s }
            return nil
        }.sorted()
        XCTAssertEqual(comments, [
            "A.13 Invalid JSON Patch Document",
            "Toplevel scalar values OK?",
            "Whole document",
            "duplicate ops",
        ])
    }
}
