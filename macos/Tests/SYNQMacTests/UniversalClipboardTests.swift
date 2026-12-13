import AppKit
import XCTest
@testable import SYNQMac

@MainActor
final class UniversalClipboardTests: XCTestCase {
    private var tempDir: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("synq-uc-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let tempDir {
            try? FileManager.default.removeItem(at: tempDir)
        }
        try super.tearDownWithError()
    }

    func testMimeDetectionByMagicBytesAndExtension() throws {
        let pngURL = tempDir.appendingPathComponent("unknown1")
        try Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]).write(to: pngURL)
        XCTAssertEqual(UniversalClipboardMimeDetector.detectMimeType(for: pngURL), "image/png")

        let pdfURL = tempDir.appendingPathComponent("unknown2")
        try Data("%PDF-1.7\n".utf8).write(to: pdfURL)
        XCTAssertEqual(UniversalClipboardMimeDetector.detectMimeType(for: pdfURL), "application/pdf")

        let jpgURL = tempDir.appendingPathComponent("vacation.jpg")
        try Data([0xFF, 0xD8, 0xFF, 0xE0]).write(to: jpgURL)
        XCTAssertEqual(UniversalClipboardMimeDetector.detectMimeType(for: jpgURL), "image/jpeg")
        XCTAssertEqual(UniversalClipboardMimeDetector.category(for: jpgURL, mimeType: "image/jpeg"), .image)

        let mp4URL = tempDir.appendingPathComponent("clip.mp4")
        try Data([0x00, 0x00, 0x00, 0x18, 0x66, 0x74, 0x79, 0x70, 0x69, 0x73, 0x6F, 0x6D]).write(to: mp4URL)
        XCTAssertEqual(UniversalClipboardMimeDetector.category(for: mp4URL, mimeType: "video/mp4"), .video)
    }

    func testClipboardSyncEnginePreventsEchoLoopsAndDuplicates() {
        let engine = ClipboardSyncEngine()
        engine.recordReceived(contentHash: "abc123", at: 100.0)
        XCTAssertTrue(engine.shouldSuppressOutgoing(contentHash: "abc123", now: 105.0))
        XCTAssertFalse(engine.shouldSuppressOutgoing(contentHash: "different", now: 105.0))
        XCTAssertFalse(engine.shouldSuppressOutgoing(contentHash: "abc123", now: 135.0))

        engine.recordSent(contentHash: "xyz789", at: 200.0)
        XCTAssertTrue(engine.shouldSuppressOutgoing(contentHash: "xyz789", now: 201.0))
        XCTAssertFalse(engine.shouldSuppressOutgoing(contentHash: "xyz789", now: 204.0))

        engine.reset()
        XCTAssertFalse(engine.shouldSuppressOutgoing(contentHash: "abc123", now: 105.0))
    }

    func testExtractorExtractsFinderFileURLsPreservingOrderAndCategoryFilters() throws {
        let imgURL = tempDir.appendingPathComponent("photo.png")
        let pdfURL = tempDir.appendingPathComponent("slides.pdf")
        try Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]).write(to: imgURL)
        try Data("%PDF-1.4\n".utf8).write(to: pdfURL)

        let pboard = NSPasteboard(name: NSPasteboard.Name(UUID().uuidString))
        pboard.clearContents()
        XCTAssertTrue(pboard.writeObjects([imgURL as NSURL, pdfURL as NSURL]))

        let settings = SYNQSettings()
        settings.setClipboardImagesEnabled(true)
        settings.setClipboardDocumentsEnabled(true)

        let result = MacPasteboardExtractor.extract(from: pboard, settings: settings)
        guard case let .files(items, _) = result else {
            return XCTFail("Expected .files extraction")
        }
        XCTAssertEqual(items.map(\.filename), ["photo.png", "slides.pdf"])
        XCTAssertEqual(items.map(\.category), [.image, .document])

        // Disable images and verify only PDF remains
        settings.setClipboardImagesEnabled(false)
        let filtered = MacPasteboardExtractor.extract(from: pboard, settings: settings)
        guard case let .files(filteredItems, _) = filtered else {
            return XCTFail("Expected filtered .files extraction")
        }
        XCTAssertEqual(filteredItems.map(\.filename), ["slides.pdf"])
        settings.setClipboardImagesEnabled(true)
    }

    func testExtractorSkipsConcealedPasswordManagerContent() {
        let pboard = NSPasteboard(name: NSPasteboard.Name(UUID().uuidString))
        pboard.clearContents()
        pboard.declareTypes([.string, NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")], owner: nil)
        pboard.setString("super-secret-password", forType: .string)

        let settings = SYNQSettings()
        settings.setClipboardSensitiveProtectionEnabled(true)

        let result = MacPasteboardExtractor.extract(from: pboard, settings: settings)
        if case .concealed = result {
            // Expected
        } else {
            XCTFail("Expected .concealed for sensitive pasteboard")
        }
    }

    func testPasteboardWriterWritesFileAndNativeImageRepresentation() throws {
        let img = NSImage(size: NSSize(width: 4, height: 4))
        img.lockFocus()
        NSColor.systemBlue.setFill()
        NSRect(x: 0, y: 0, width: 4, height: 4).fill()
        img.unlockFocus()
        let tiff = try XCTUnwrap(img.tiffRepresentation)
        let pngData = try XCTUnwrap(NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]))
        let imgURL = tempDir.appendingPathComponent("received.png")
        try pngData.write(to: imgURL)

        let pboard = NSPasteboard(name: NSPasteboard.Name(UUID().uuidString))
        let changeCount = UniversalClipboardPasteboardWriter.writeFiles(
            [(url: imgURL, mimeType: "image/png", category: .image)],
            to: pboard
        )
        XCTAssertEqual(changeCount, pboard.changeCount)
        XCTAssertNotNil(pboard.data(forType: .png))
        let urls = pboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]
        XCTAssertEqual(urls?.first?.lastPathComponent, "received.png")
    }
}
