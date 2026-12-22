import XCTest
import VaultCore
final class ReleaseTests: XCTestCase {
    func testReleasePolicy() throws {
        let data = Data("""
        [{"tag_name":"v0.1.2","draft":false,"assets":[]},
         {"tag_name":"v0.1.10","draft":false,"assets":[{"name":"KongPass-0.1.10.zip","size":3,"digest":"sha256:ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"}]},
         {"tag_name":"v5.0.0","draft":true,"assets":[]},
         {"tag_name":"v4.0.0/other","draft":false,"assets":[]}]
        """.utf8)
        let release = try XCTUnwrap(Release.next(data,after:"0.1.1"))
        XCTAssertEqual(release.version,"0.1.10")
        XCTAssertNil(try Release.next(data,after:"0.1.10"))
        let asset = try XCTUnwrap(release.package)
        XCTAssertTrue(asset.verify(Data("abc".utf8)))
        XCTAssertFalse(asset.verify(Data("abd".utf8)))
    }
}
