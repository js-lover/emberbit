import AppKit
import XCTest
@testable import Emberbit

@MainActor
final class EmberbitArtTests: XCTestCase {
    func testGridSizeUnchanged() {
        // Compact layout derives the pixel size from 13 rows; keep the grid stable.
        XCTAssertEqual(MascotView.cols, 18)
        XCTAssertEqual(MascotView.rows, 13)
    }

    func testStatusIconIsTemplate() {
        let img = MascotRenderer.statusIcon()
        XCTAssertTrue(img.isTemplate)
        XCTAssertEqual(img.size, NSSize(width: 18, height: 14))
    }

    func testIconRendersAtIconsetSizes() throws {
        for size in [16, 64, 256] {
            let data = try XCTUnwrap(EmberbitArt.iconPNG(size: size))
            let rep = try XCTUnwrap(NSBitmapImageRep(data: data))
            XCTAssertEqual(rep.pixelsWide, size)
            XCTAssertEqual(rep.pixelsHigh, size)
        }
    }
}
