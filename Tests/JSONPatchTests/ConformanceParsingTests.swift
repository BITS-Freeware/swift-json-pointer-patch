import XCTest
import Foundation
@testable import JSONPatch

/// Conformance tests against the vendored JSONTestSuite parsing cases.
///
/// Every `y_` case must parse, and parse -> serialize -> parse must give
/// an equal value. Every `n_` case must be rejected. Every `i_` case is
/// implementation-dependent; its outcome is recorded in `docs/PARSING.md`
/// and asserted here so a silent change to the parser is caught.
final class ConformanceParsingTests: XCTestCase {
    /// The `test_parsing` directory, located relative to this source file.
    private var parsingDir: URL? {
        // #file is .../Tests/JSONPatchTests/ConformanceParsingTests.swift
        let thisFile = URL(fileURLWithPath: #file)
        let testsDir = thisFile.deletingLastPathComponent()      // Tests/JSONPatchTests
        let packageTests = testsDir.deletingLastPathComponent()   // Tests
        return packageTests
            .appendingPathComponent("Conformance")
            .appendingPathComponent("JSONTestSuite")
            .appendingPathComponent("test_parsing")
    }

    private func cases(prefix: String) throws -> [URL] {
        guard let dir = parsingDir else {
            throw ConformanceError.missingDirectory
        }
        let all = try FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)
        return all.filter { $0.lastPathComponent.hasPrefix(prefix) }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    enum ConformanceError: Error { case missingDirectory }

    // MARK: - y_ : must parse and round-trip

    /// Two `y_` cases are rejected on purpose: the ROADMAP spec says
    /// objects reject duplicate keys on parse, and these are the only
    /// duplicate-key cases in the suite. Recorded in `docs/PARSING.md`.
    private let yRejected: Set<String> = [
        "y_object_duplicated_key.json",
        "y_object_duplicated_key_and_value.json",
    ]

    func testAllYCasesParseAndRoundTrip() throws {
        let files = try cases(prefix: "y_")
        XCTAssertEqual(files.count, 95, "expected 95 y_ cases")
        for file in files {
            let name = file.lastPathComponent
            let data = try Data(contentsOf: file)
            if yRejected.contains(name) {
                // Documented deviation: duplicate keys are rejected.
                XCTAssertThrowsError(try JSONParser.parse(data),
                                     "\(name) should be rejected (duplicate key)")
                continue
            }
            let value = try JSONParser.parse(data)
            let text = JSONSerializer.serialize(value)
            let reparsed = try JSONParser.parse(text)
            XCTAssertEqual(value, reparsed, "round-trip mismatch for \(name)")
        }
    }

    // MARK: - n_ : must be rejected

    func testAllNCasesAreRejected() throws {
        let files = try cases(prefix: "n_")
        XCTAssertEqual(files.count, 188, "expected 188 n_ cases")
        for file in files {
            let data = try Data(contentsOf: file)
            XCTAssertThrowsError(try JSONParser.parse(data),
                                 "\(file.lastPathComponent) should be rejected")
        }
    }

    // MARK: - i_ : implementation-dependent, recorded outcomes

    /// The recorded outcome for each `i_` case: `.parsed` means the parser
    /// accepts it (and the serialized form is recorded), `.rejected` means
    /// it is rejected. This mirrors `docs/PARSING.md`.
    private enum Outcome { case parsed, rejected }

    private let iOutcomes: [String: Outcome] = [
        "i_number_double_huge_neg_exp.json": .parsed,
        "i_number_huge_exp.json": .rejected,
        "i_number_neg_int_huge_exp.json": .rejected,
        "i_number_pos_double_huge_exp.json": .rejected,
        "i_number_real_neg_overflow.json": .rejected,
        "i_number_real_pos_overflow.json": .rejected,
        "i_number_real_underflow.json": .parsed,
        "i_number_too_big_neg_int.json": .parsed,
        "i_number_too_big_pos_int.json": .parsed,
        "i_number_very_big_negative_int.json": .parsed,
        "i_object_key_lone_2nd_surrogate.json": .rejected,
        "i_string_1st_surrogate_but_2nd_missing.json": .rejected,
        "i_string_1st_valid_surrogate_2nd_invalid.json": .rejected,
        "i_string_UTF-16LE_with_BOM.json": .rejected,
        "i_string_UTF-8_invalid_sequence.json": .rejected,
        "i_string_UTF8_surrogate_U+D800.json": .rejected,
        "i_string_incomplete_surrogate_and_escape_valid.json": .rejected,
        "i_string_incomplete_surrogate_pair.json": .rejected,
        "i_string_incomplete_surrogates_escape_valid.json": .rejected,
        "i_string_invalid_lonely_surrogate.json": .rejected,
        "i_string_invalid_surrogate.json": .rejected,
        "i_string_invalid_utf-8.json": .rejected,
        "i_string_inverted_surrogates_U+1D11E.json": .rejected,
        "i_string_iso_latin_1.json": .rejected,
        "i_string_lone_second_surrogate.json": .rejected,
        "i_string_lone_utf8_continuation_byte.json": .rejected,
        "i_string_not_in_unicode_range.json": .rejected,
        "i_string_overlong_sequence_2_bytes.json": .rejected,
        "i_string_overlong_sequence_6_bytes.json": .rejected,
        "i_string_overlong_sequence_6_bytes_null.json": .rejected,
        "i_string_truncated-utf-8.json": .rejected,
        "i_string_utf16BE_no_BOM.json": .rejected,
        "i_string_utf16LE_no_BOM.json": .rejected,
        "i_structure_500_nested_arrays.json": .parsed,
        "i_structure_UTF-8_BOM_empty_object.json": .rejected,
    ]

    func testICasesMatchRecordedOutcomes() throws {
        let files = try cases(prefix: "i_")
        XCTAssertEqual(files.count, 35, "expected 35 i_ cases")
        for file in files {
            let name = file.lastPathComponent
            let data = try Data(contentsOf: file)
            guard let expected = iOutcomes[name] else {
                XCTFail("no recorded outcome for \(name)")
                continue
            }
            do {
                _ = try JSONParser.parse(data)
                XCTAssertEqual(expected, .parsed, "\(name) recorded as rejected but parsed")
            } catch {
                XCTAssertEqual(expected, .rejected, "\(name) recorded as parsed but rejected")
            }
        }
    }
}
