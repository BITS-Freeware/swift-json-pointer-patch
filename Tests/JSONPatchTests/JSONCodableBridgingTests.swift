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
