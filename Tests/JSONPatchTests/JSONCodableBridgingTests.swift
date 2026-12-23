import XCTest
import Foundation
@testable import JSONPatch

final class JSONCodableBridgingTests: XCTestCase {

    struct User: Codable, Equatable {
        var name: String
        var age: Int
        var tags: [String]
        var active: Bool
        var score: Double
        var extra: [String: String]
    }

    private func makeUser() -> User {
        User(name: "alice", age: 30, tags: ["a", "b"], active: true,
             score: 1.5, extra: ["k1": "v1", "k2": "v2"])
    }

    func testEncodableToJSONValue() throws {
        let user = makeUser()
        let value = try user.asJSONValue()
        XCTAssertEqual(value, .object([
            JSONMember(key: "name", value: .string("alice")),
            JSONMember(key: "age", value: .number(JSONNumber(int: 30))),
            JSONMember(key: "tags", value: .array([.string("a"), .string("b")])),
            JSONMember(key: "active", value: .bool(true)),
            JSONMember(key: "score", value: .number(JSONNumber(double: 1.5))),
            JSONMember(key: "extra", value: .object([
                JSONMember(key: "k1", value: .string("v1")),
                JSONMember(key: "k2", value: .string("v2")),
            ])),
        ]))
    }

    func testJSONValueToDecodable() throws {
        let user = makeUser()
        let value = try user.asJSONValue()
        let decoded = try User.fromJSONValue(value)
        XCTAssertEqual(decoded, user)
    }

    func testRoundTripPreservesValue() throws {
        let user = makeUser()
        let value = try user.asJSONValue()
        let decoded = try User.fromJSONValue(value)
        XCTAssertEqual(decoded, user)
    }

    func testPatchBetweenCodableModels() throws {
        // Encode a model, patch it, decode back.
        let before = makeUser()
        let after = User(name: "bob", age: 31, tags: ["a", "b", "c"],
                         active: false, score: 2.5, extra: ["k1": "v1"])

        let beforeValue = try before.asJSONValue()
        let afterValue = try after.asJSONValue()
        let patch = JSONPatch.diff(from: beforeValue, to: afterValue)
        let patched = try patch.apply(to: beforeValue)
        XCTAssertEqual(patched, afterValue)

        let decoded = try User.fromJSONValue(patched)
        XCTAssertEqual(decoded, after)
    }

    func testCustomEncoderDecoder() throws {
        // A date strategy on both sides must round-trip.
        struct WithDate: Codable, Equatable {
            var when: Date
        }
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        let value = WithDate(when: date)

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970

        let jsonValue = try value.asJSONValue(encoder: encoder)
        let decoded = try WithDate.fromJSONValue(jsonValue, decoder: decoder)
        XCTAssertEqual(decoded, value)
    }

    /// Foundation on older Apple systems writes 1.1 as 1.1000000000000001.
    func testOnlyTheDigitsFoundationWritesAreDropped() throws {
        let written = try XCTUnwrap(JSONNumber(text: "1.1000000000000001"))
        XCTAssertNotEqual(written, JSONNumber(double: 1.1))
        XCTAssertEqual(written.withoutFoundationDigits(), JSONNumber(double: 1.1))
        XCTAssertEqual(written.withoutFoundationDigits().text, "1.1")
        for text in ["1.10000000000000005", "9223372036854775809", "0.1234567890123456789", "12"] {
            XCTAssertEqual(try XCTUnwrap(JSONNumber(text: text)).withoutFoundationDigits().text, text)
        }
        XCTAssertEqual(try JSONValue(encodable: ["a": [1.1, 0.011]]), try JSONParser.parse(#"{"a": [1.1, 0.011]}"#))
    }

    func testInitFromEncodableDirectly() throws {
        let user = makeUser()
        let value = try JSONValue(encodable: user)
        let decoded = try User.fromJSONValue(value)
        XCTAssertEqual(decoded, user)
    }

    func testDecodeMethodDirectly() throws {
        let user = makeUser()
        let value = try user.asJSONValue()
        let decoded = try value.decode() as User
        XCTAssertEqual(decoded, user)
    }
}
