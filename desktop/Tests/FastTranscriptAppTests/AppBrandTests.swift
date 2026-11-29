import AppKit
import XCTest
@testable import FastTranscriptApp

final class AppBrandTests: XCTestCase {
    func testMenuBarArtworkMatchesTheCheckedInSVG() throws {
        let file = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().appendingPathComponent("../../../resources/writing-hand.svg").standardizedFileURL
        XCTAssertEqual(AppBrand.menuBarSVG + "\n", try String(contentsOf: file, encoding: .utf8))
    }

    @MainActor
    func testMenuBarImageIsAVectorTemplateWithTheRedrawnArtwork() throws {
        XCTAssertNotNil(NSImage(data: Data(AppBrand.menuBarSVG.utf8)), "The SVG must decode natively, not fall back to the emoji")
        let image = AppBrand.menuBarImage
        XCTAssertTrue(image.isTemplate)
        XCTAssertEqual(image.size, NSSize(width: 19, height: 19))
        // The pen tip sits alone at the lower left and the gap beside the pen is clear.
        let pixels = 64
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
                                      samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                      bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        image.draw(in: NSRect(x: 0, y: 0, width: pixels, height: pixels))
        NSGraphicsContext.restoreGraphicsState()
        // Bitmap rows run top-down; SVG units are 32 per side.
        func alpha(_ x: Double, _ y: Double) -> CGFloat {
            bitmap.colorAt(x: Int(x * 2), y: Int(y * 2))!.alphaComponent
        }
        XCTAssertGreaterThan(alpha(4.2, 26.0), 0.9, "pen tip")
        XCTAssertGreaterThan(alpha(18.5, 5.5), 0.9, "top of the pen")
        XCTAssertGreaterThan(alpha(24, 19), 0.9, "back of the hand")
        XCTAssertLessThan(alpha(15.7, 13.1), 0.1, "gap between pen and hand")
        XCTAssertLessThan(alpha(2, 2), 0.1, "empty corner")
    }
}
