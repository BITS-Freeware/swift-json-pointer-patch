import XCTest
@testable import JSONPatch

final class SkeletonTests: XCTestCase {
    func testVersion() {
        XCTAssertEqual(JSONPatch.version, "0.1.0")
    }
}
