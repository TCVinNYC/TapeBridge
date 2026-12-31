import XCTest
@testable import TapeBridgeKit

final class ReleaseTests: XCTestCase {
    func testComparesVersionsByNumber() throws {
        func version(_ text: String) throws -> AppVersion { try XCTUnwrap(AppVersion(text), text) }
        XCTAssertLessThan(try version("0.9.0"), try version("v0.10"))
        XCTAssertLessThan(try version("0.8"), try version("0.8.1"))
        XCTAssertEqual(try version("v1.2.0"), try version("1.2"))
        XCTAssertEqual(try version("v1.0.0").description, "1.0")
        for text in ["", "v", "1.0-beta", "1..2", "latest", "1.2.3.4.5", "-1.2"] { XCTAssertNil(AppVersion(text), text) }
    }

    func testReadsOnlyAnswersAboutTheRightRepository() {
        func release(_ page: String, tag: String = "v0.9.0") -> Release? { Release(answer: Data(#"{"tag_name":"\#(tag)","html_url":"\#(page)","draft":false}"#.utf8), about: "someone/TapeBridge") }
        XCTAssertEqual(release("https://github.com/Someone/TapeBridge/releases/tag/v0.9.0")?.version, AppVersion("0.9"))
        for page in ["http://github.com/someone/TapeBridge/releases/tag/v0.9.0", "https://example.com/someone/TapeBridge/releases/tag/v0.9.0", "https://github.com/else/TapeBridge/releases/tag/v0.9.0", "file:///Applications"] {
            XCTAssertNil(release(page), page)
        }
        XCTAssertNil(release("https://github.com/someone/TapeBridge/releases/tag/next", tag: "next"))
        XCTAssertNil(Release(answer: Data(#"{"message":"Not Found"}"#.utf8), about: "someone/TapeBridge"))
        XCTAssertEqual(Release.question(about: "someone/TapeBridge")?.absoluteString, "https://api.github.com/repos/someone/TapeBridge/releases/latest")
        for name in ["", "TapeBridge", "a/b/c", "a/", "a b/c", "a/b?x"] { XCTAssertNil(Release.question(about: name), name) }
    }
}
