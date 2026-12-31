import AppKit
import CoreGraphics
import XCTest
@testable import KachaCore

final class ImageExporterTests: XCTestCase {
    func testRetinaCompositeOrientationRoundedCornersAndDPIMetadata() throws {
        // 构造 400x200 px (对应 200x100 pt @2x) 的测试源图像：上半红、下半蓝
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let srcCtx = try XCTUnwrap(
            CGContext(
                data: nil,
                width: 400,
                height: 200,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        )
        // 标准 CGContext 原点在左下角：y [100, 200] 为图像上半部（红），y [0, 100] 为图像下半部（蓝）
        srcCtx.setFillColor(NSColor(srgbRed: 1, green: 0, blue: 0, alpha: 1).cgColor)
        srcCtx.fill(CGRect(x: 0, y: 100, width: 400, height: 100))
        srcCtx.setFillColor(NSColor(srgbRed: 0, green: 0, blue: 1, alpha: 1).cgColor)
        srcCtx.fill(CGRect(x: 0, y: 0, width: 400, height: 100))

        let sourceImage = try XCTUnwrap(srcCtx.makeImage())
        let snapshot = ScreenSnapshot(
            displayID: 1,
            screenFrame: CGRect(x: 0, y: 0, width: 200, height: 100),
            scaleFactor: 2.0,
            cgImage: sourceImage,
            windows: []
        )

        let selection = CGRect(x: 20, y: 10, width: 100, height: 80)
        let greenColor = AnnotationPaletteColor.presets.first { $0.id == "green" }!
        let badge = AnnotationItem(
            color: greenColor,
            lineWidth: 4.0,
            payload: .counter(center: CGPoint(x: 70, y: 50), number: 1, radius: 12)
        )

        let composite = try XCTUnwrap(
            ImageExporter.renderCompositeImage(
                snapshot: snapshot,
                selectionRect: selection,
                annotations: [badge],
                pixellatedImage: nil,
                roundCorners: true,
                cornerRadiusPoints: 12.0
            )
        )

        // 1. 验证 2x Retina 物理像素尺寸
        XCTAssertEqual(composite.width, 200)
        XCTAssertEqual(composite.height, 160)

        // 2. 验证图像未发生上下翻转（顶部应为红色，底部应为蓝色）
        let topSample = try XCTUnwrap(
            LoupeRenderer.samplePixel(
                at: CGPoint(x: 50, y: 8),
                viewSize: selection.size,
                in: composite
            )
        )
        XCTAssertGreaterThan(topSample.r, 240)
        XCTAssertLessThan(topSample.b, 15)

        let bottomSample = try XCTUnwrap(
            LoupeRenderer.samplePixel(
                at: CGPoint(x: 50, y: 72),
                viewSize: selection.size,
                in: composite
            )
        )
        XCTAssertGreaterThan(bottomSample.b, 240)
        XCTAssertLessThan(bottomSample.r, 15)

        // 3. 验证圆角裁剪后最左上角 (0, 0) 像素为完全透明
        var cornerRGBA = [UInt8](repeating: 255, count: 4)
        let alphaCheckCtx = try XCTUnwrap(
            CGContext(
                data: &cornerRGBA,
                width: 1,
                height: 1,
                bitsPerComponent: 8,
                bytesPerRow: 4,
                space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        )
        alphaCheckCtx.clear(CGRect(x: 0, y: 0, width: 1, height: 1))
        let topLeftPixel = try XCTUnwrap(composite.cropping(to: CGRect(x: 0, y: 0, width: 1, height: 1)))
        alphaCheckCtx.draw(topLeftPixel, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        XCTAssertEqual(cornerRGBA[3], 0)

        // 4. 验证导出 PNG 携带 Retina 144-DPI 逻辑尺寸元数据
        let pngData = try XCTUnwrap(ImageExporter.encodePNGData(cgImage: composite, logicalSize: selection.size))
        let decodedImage = try XCTUnwrap(NSImage(data: pngData))
        XCTAssertEqual(decodedImage.size.width, 100, accuracy: 0.5)
        XCTAssertEqual(decodedImage.size.height, 80, accuracy: 0.5)
    }
}
