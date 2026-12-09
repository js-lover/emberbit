import AppKit
import XCTest
@testable import Emberbit

final class AttachmentTests: XCTestCase {
    override class func setUp() { super.setUp(); L10n.override = "tr" } // UI strings are asserted in Turkish
    private func sampleImage() -> NSImage {
        NSImage(size: NSSize(width: 20, height: 10), flipped: false) { r in NSColor.red.setFill(); r.fill(); return true }
    }

    func testSaveWritesSpaceFreePNG() throws {
        let url = try XCTUnwrap(ImageAttachments.save(image: sampleImage()))
        defer { try? FileManager.default.removeItem(at: url) }
        XCTAssertFalse(url.path.contains(" "))
        XCTAssertEqual(url.pathExtension, "png")
        let data = try Data(contentsOf: url)
        XCTAssertEqual(Array(data.prefix(4)), [0x89, 0x50, 0x4E, 0x47], "PNG signature")
    }

    func testComposeAppendsPaths() {
        let a = URL(fileURLWithPath: "/tmp/a.png"), b = URL(fileURLWithPath: "/tmp/my b.png")
        XCTAssertEqual(ImageAttachments.compose("  bak  ", []), "bak")
        XCTAssertEqual(ImageAttachments.compose("bak", [a]), "bak /tmp/a.png")
        XCTAssertEqual(ImageAttachments.compose("", [a, b]), "/tmp/a.png /tmp/my\\ b.png")
    }

    func testPasteboardDetection() throws {
        let pb = NSPasteboard(name: NSPasteboard.Name("emberbit-test-\(UUID().uuidString)"))
        defer { pb.releaseGlobally() }

        pb.clearContents()
        pb.writeObjects([sampleImage()])
        XCTAssertTrue(ImageAttachments.pasteboardHasImage(pb), "raw image data")
        let saved = ImageAttachments.save(from: pb)
        XCTAssertEqual(saved.count, 1)
        saved.forEach { try? FileManager.default.removeItem(at: $0) }

        pb.clearContents()
        pb.setString("just text", forType: .string)
        XCTAssertFalse(ImageAttachments.pasteboardHasImage(pb), "plain text pastes as text")

        let file = try XCTUnwrap(ImageAttachments.save(image: sampleImage()))
        defer { try? FileManager.default.removeItem(at: file) }
        pb.clearContents()
        pb.writeObjects([file as NSURL])
        XCTAssertTrue(ImageAttachments.pasteboardHasImage(pb), "copied image file (Finder)")

        pb.clearContents()
        pb.writeObjects([URL(fileURLWithPath: "/etc/hosts") as NSURL])
        XCTAssertFalse(ImageAttachments.pasteboardHasImage(pb), "non-image file")
    }

    func testFileFilterAndConversion() throws {
        let png = try XCTUnwrap(ImageAttachments.save(image: sampleImage()))
        defer { try? FileManager.default.removeItem(at: png) }
        let out = ImageAttachments.save(fileURLs: [png, URL(fileURLWithPath: "/etc/hosts")])
        XCTAssertEqual(out.count, 1)
        out.forEach { try? FileManager.default.removeItem(at: $0) }
        XCTAssertTrue(ImageAttachments.isImageFile(URL(fileURLWithPath: "/x/Shot.JPEG")))
        XCTAssertFalse(ImageAttachments.isImageFile(URL(fileURLWithPath: "/x/notes.txt")))
    }
}
