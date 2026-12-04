import XCTest
@testable import CloudflareKit

final class APITokenFormatTests: XCTestCase {
    func test_trimsWhitespaceAndInvisibleMarks() {
        XCTAssertEqual(APITokenFormat.normalize("  abcDEF123_-xyz\n"), .success("abcDEF123_-xyz"))
        XCTAssertEqual(APITokenFormat.normalize("\u{FEFF}abc123\u{200B}\t"), .success("abc123"))
    }

    func test_acceptsCloudflareTokenShapes() {
        XCTAssertEqual(APITokenFormat.normalize("Sn3lZJTBX6kkg7OdcBUAxOO963GEIyGQqnFTOFYY"),
                       .success("Sn3lZJTBX6kkg7OdcBUAxOO963GEIyGQqnFTOFYY"))
        XCTAssertTrue(APITokenFormat.isValid("cfut_AbC-123.x~y+z/w=="))
    }

    func test_emptyAfterTrimming() {
        XCTAssertEqual(APITokenFormat.normalize(" \n\t"), .failure(.empty))
        XCTAssertEqual(APITokenFormat.normalize(""), .failure(.empty))
    }

    /// QA 1.8: a token typed with an Arabic keyboard reached Cloudflare and
    /// came back as "Invalid request headers (HTTP 400)".
    func test_rejectsNonASCIIAndInnerSpaces() {
        XCTAssertEqual(APITokenFormat.normalize("شسيبلاتنمكط"), .failure(.invalidCharacters))
        XCTAssertEqual(APITokenFormat.normalize("abc١٢٣"), .failure(.invalidCharacters))   // Arabic-Indic digits
        XCTAssertEqual(APITokenFormat.normalize("ａｂｃ123"), .failure(.invalidCharacters))  // full-width letters
        XCTAssertEqual(APITokenFormat.normalize("abc def"), .failure(.invalidCharacters))
        XCTAssertEqual(APITokenFormat.normalize("abc\ndef"), .failure(.invalidCharacters))
        XCTAssertEqual(APITokenFormat.normalize("Bearer:abc"), .failure(.invalidCharacters))
        XCTAssertEqual(APITokenFormat.normalize("ab=c"), .failure(.invalidCharacters))
        XCTAssertEqual(APITokenFormat.normalize("==="), .failure(.invalidCharacters))
    }

    func test_problemHasAUserMessage() {
        XCTAssertFalse(APITokenFormat.Problem.invalidCharacters.localizedDescription.isEmpty)
        XCTAssertNotEqual(APITokenFormat.Problem.invalidCharacters.localizedDescription,
                          "token.format.invalidCharacters")
    }
}
