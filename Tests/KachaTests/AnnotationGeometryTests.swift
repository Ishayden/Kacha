import CoreGraphics
import XCTest
@testable import KachaCore

final class AnnotationGeometryTests: XCTestCase {
    func testArrowPolygonGenerationAndHitTest() {
        let start = CGPoint(x: 100, y: 100)
        let end = CGPoint(x: 250, y: 100)
        let points = AnnotationGeometry.arrowPolygonPoints(from: start, to: end, lineWidth: 4.0)

        XCTAssertEqual(points.count, 7)
        // 第 4 个顶点应精准落在终点
        XCTAssertEqual(points[3], end)

        var arrowItem = AnnotationItem(
            color: .defaultRed,
            lineWidth: 4.0,
            payload: .arrow(start: start, end: end)
        )
        XCTAssertTrue(arrowItem.hitTest(CGPoint(x: 175, y: 103)))
        XCTAssertFalse(arrowItem.hitTest(CGPoint(x: 175, y: 140)))

        arrowItem.translate(by: CGSize(width: 20, height: 30))
        XCTAssertTrue(arrowItem.hitTest(CGPoint(x: 195, y: 130)))
    }

    func testPixellatedMosaicFilterProducesValidCGImage() {
        let space = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: 100,
            height: 80,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            XCTFail("Failed to create test bitmap context")
            return
        }
        ctx.setFillColor(CGColor(red: 0.2, green: 0.5, blue: 0.9, alpha: 1.0))
        ctx.fill(CGRect(x: 0, y: 0, width: 100, height: 80))
        guard let src = ctx.makeImage() else {
            XCTFail("Failed to make source CGImage")
            return
        }

        let pix = AnnotationRenderer.generatePixellatedImage(from: src, pixelScale: 12)
        XCTAssertNotNil(pix)
        XCTAssertEqual(pix?.width, 100)
        XCTAssertEqual(pix?.height, 80)
    }
}
