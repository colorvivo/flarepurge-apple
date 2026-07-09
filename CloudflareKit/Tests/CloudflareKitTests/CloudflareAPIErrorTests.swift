import XCTest
@testable import CloudflareKit

final class CloudflareAPIErrorTests: XCTestCase {
    // CWE-532 regression: the public-safe diagnostic code must never carry
    // server-supplied free text that could contain sensitive data.

    func test_diagnosticCode_serverError_omitsMessage() {
        let secret = "customer-token-leak-9f3a and https://internal.example/path"
        let error = CloudflareAPIError.serverError(statusCode: 500, cfCode: 10013, message: secret)
        let code = error.diagnosticCode
        XCTAssertFalse(code.contains(secret), "diagnosticCode leaked server message: \(code)")
        // The safe, low-cardinality fields are still present for debugging.
        XCTAssertTrue(code.contains("500"))
        XCTAssertTrue(code.contains("10013"))
    }

    func test_diagnosticCode_decodingAndUnknown_omitPayload() {
        XCTAssertFalse(CloudflareAPIError.decoding("keyPath.zone[3].bad").diagnosticCode.contains("keyPath"))
        XCTAssertFalse(CloudflareAPIError.unknown("raw body dump").diagnosticCode.contains("raw body"))
    }

    func test_diagnosticCode_notFound_omitsResourceIdentifier() {
        let error = CloudflareAPIError.notFound(resource: "zone-abc-123-identifying")
        XCTAssertFalse(error.diagnosticCode.contains("zone-abc-123"), "diagnosticCode leaked resource id")
    }
}
