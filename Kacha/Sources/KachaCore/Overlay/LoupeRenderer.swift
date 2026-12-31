import AppKit
import CoreGraphics
import Foundation

public struct PixelSample: Equatable {
    public let pixelX: Int
    public let pixelY: Int
    public let r: UInt8
    public let g: UInt8
    public let b: UInt8

    public var hexString: String {
        String(format: "#%02X%02X%02X", r, g, b)
    }

    public var nsColor: NSColor {
        NSColor(srgbRed: CGFloat(r) / 255.0, green: CGFloat(g) / 255.0, blue: CGFloat(b) / 255.0, alpha: 1.0)
    }
}

public enum LoupeRenderer {
    private static let sRGBSpace = CGColorSpace(name: CGColorSpace.sRGB)

    /// 从冻结帧 CGImage 中精准提取光标处的 sRGB 像素色值（兼容 BGRA / Display P3 等任意底层格式）
    public static func samplePixel(
        at localPoint: CGPoint,
        viewSize: CGSize,
        in cgImage: CGImage
    ) -> PixelSample? {
        guard viewSize.width > 0, viewSize.height > 0,
              cgImage.width > 0, cgImage.height > 0 else {
            return nil
        }

        let scaleX = CGFloat(cgImage.width) / viewSize.width
        let scaleY = CGFloat(cgImage.height) / viewSize.height
        let px = min(max(Int((localPoint.x * scaleX).rounded(.down)), 0), cgImage.width - 1)
        let py = min(max(Int((localPoint.y * scaleY).rounded(.down)), 0), cgImage.height - 1)

        var rgba = [UInt8](repeating: 0, count: 4)
        guard let space = sRGBSpace,
              let miniCtx = CGContext(
                  data: &rgba,
                  width: 1,
                  height: 1,
                  bitsPerComponent: 8,
                  bytesPerRow: 4,
                  space: space,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ),
              let singlePixel = cgImage.cropping(to: CGRect(x: px, y: py, width: 1, height: 1)) else {
            return nil
        }

        miniCtx.draw(singlePixel, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return PixelSample(pixelX: px, pixelY: py, r: rgba[0], g: rgba[1], b: rgba[2])
    }

    /// 在 Flipped 视图坐标系下绘制跟随光标的像素级放大镜卡片（11x11 像素网格 + 尺寸 + HEX 色值）
    public static func drawLoupe(
        in ctx: CGContext,
        cursorPoint: CGPoint,
        canvasBounds: CGRect,
        snapshotImage: CGImage,
        activeSizeDisplay: CGSize?
    ) {
        let gridCount = 11
        let halfGrid = gridCount / 2
        let cellSize: CGFloat = 11.0
        let gridSide = CGFloat(gridCount) * cellSize // 121 pt
        let infoBarHeight: CGFloat = 44.0
        let cardWidth = gridSide
        let cardHeight = gridSide + infoBarHeight
        let offset: CGFloat = 20.0

        // 智能避让屏幕右边缘与下边缘
        var cardX = cursorPoint.x + offset
        var cardY = cursorPoint.y + offset
        if cardX + cardWidth + 8 > canvasBounds.maxX {
            cardX = cursorPoint.x - cardWidth - offset
        }
        if cardY + cardHeight + 8 > canvasBounds.maxY {
            cardY = cursorPoint.y - cardHeight - offset
        }
        cardX = max(canvasBounds.minX + 6, cardX)
        cardY = max(canvasBounds.minY + 6, cardY)

        let cardRect = CGRect(x: cardX, y: cardY, width: cardWidth, height: cardHeight)
        let previewRect = CGRect(x: cardX, y: cardY, width: gridSide, height: gridSide)

        ctx.saveGState()
        // 外框投影与圆角裁剪
        ctx.setShadow(offset: CGSize(width: 0, height: 4), blur: 14, color: NSColor.black.withAlphaComponent(0.45).cgColor)
        let cardPath = CGPath(roundedRect: cardRect, cornerWidth: 10, cornerHeight: 10, transform: nil)
        ctx.addPath(cardPath)
        ctx.setFillColor(NSColor(calibratedWhite: 0.11, alpha: 0.94).cgColor)
        ctx.fillPath()
        ctx.restoreGState()

        ctx.saveGState()
        ctx.addPath(cardPath)
        ctx.clip()

        // 采样 11x11 物理像素区域
        if let sample = samplePixel(at: cursorPoint, viewSize: canvasBounds.size, in: snapshotImage) {
            let sampleRect = CGRect(
                x: sample.pixelX - halfGrid,
                y: sample.pixelY - halfGrid,
                width: gridCount,
                height: gridCount
            )
            let imgBounds = CGRect(x: 0, y: 0, width: snapshotImage.width, height: snapshotImage.height)
            let validSample = sampleRect.intersection(imgBounds)

            ctx.setFillColor(NSColor(calibratedWhite: 0.08, alpha: 1.0).cgColor)
            ctx.fill(previewRect)

            if !validSample.isNull, let subImg = snapshotImage.cropping(to: validSample) {
                let destRect = CGRect(
                    x: previewRect.minX + (validSample.minX - sampleRect.minX) * cellSize,
                    y: previewRect.minY + (validSample.minY - sampleRect.minY) * cellSize,
                    width: validSample.width * cellSize,
                    height: validSample.height * cellSize
                )
                ctx.saveGState()
                ctx.interpolationQuality = .none
                ctx.drawImageInFlippedContext(subImg, in: destRect)
                ctx.restoreGState()
            }

            // 细微像素网格线
            ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.14).cgColor)
            ctx.setLineWidth(0.5)
            for i in 1..<gridCount {
                let pos = CGFloat(i) * cellSize
                ctx.move(to: CGPoint(x: previewRect.minX + pos, y: previewRect.minY))
                ctx.addLine(to: CGPoint(x: previewRect.minX + pos, y: previewRect.maxY))
                ctx.move(to: CGPoint(x: previewRect.minX, y: previewRect.minY + pos))
                ctx.addLine(to: CGPoint(x: previewRect.maxX, y: previewRect.minY + pos))
            }
            ctx.strokePath()

            // 中心准星高亮框
            let centerCell = CGRect(
                x: previewRect.minX + CGFloat(halfGrid) * cellSize,
                y: previewRect.minY + CGFloat(halfGrid) * cellSize,
                width: cellSize,
                height: cellSize
            )
            ctx.setStrokeColor(NSColor.systemCyan.cgColor)
            ctx.setLineWidth(1.5)
            ctx.stroke(centerCell)

            // 底部信息区：色块 + HEX + 尺寸/坐标 + [C]复制提示
            let infoRect = CGRect(x: cardX, y: previewRect.maxY, width: cardWidth, height: infoBarHeight)
            ctx.setFillColor(NSColor(calibratedWhite: 0.12, alpha: 0.96).cgColor)
            ctx.fill(infoRect)

            let swatchRect = CGRect(x: infoRect.minX + 8, y: infoRect.minY + 8, width: 12, height: 12)
            let swatchPath = CGPath(roundedRect: swatchRect, cornerWidth: 3, cornerHeight: 3, transform: nil)
            ctx.addPath(swatchPath)
            ctx.setFillColor(sample.nsColor.cgColor)
            ctx.fillPath()
            ctx.addPath(swatchPath)
            ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.6).cgColor)
            ctx.setLineWidth(0.8)
            ctx.strokePath()

            let hexAttrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.monospacedSystemFont(ofSize: 10.5, weight: .semibold),
                .foregroundColor: NSColor.white
            ]
            (sample.hexString as NSString).draw(
                at: CGPoint(x: swatchRect.maxX + 6, y: infoRect.minY + 6),
                withAttributes: hexAttrs
            )

            let subText: String
            if let size = activeSizeDisplay, size.width >= 1, size.height >= 1 {
                subText = "\(Int(size.width.rounded())) × \(Int(size.height.rounded()))  [C]取色"
            } else {
                subText = "(\(sample.pixelX), \(sample.pixelY)) [C]"
            }
            let subAttrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.monospacedDigitSystemFont(ofSize: 9.5, weight: .regular),
                .foregroundColor: NSColor(calibratedWhite: 0.72, alpha: 1.0)
            ]
            (subText as NSString).draw(
                at: CGPoint(x: infoRect.minX + 8, y: infoRect.minY + 24),
                withAttributes: subAttrs
            )
        }

        ctx.restoreGState()

        // 卡片描边
        ctx.addPath(cardPath)
        ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.28).cgColor)
        ctx.setLineWidth(1.0)
        ctx.strokePath()
    }

    /// 在选区左上角绘制尺寸胶囊标签（例如 "1280 × 720"）
    public static func drawDimensionBadge(
        in ctx: CGContext,
        selection: CGRect,
        scaleFactor: CGFloat,
        canvasBounds: CGRect
    ) {
        guard selection.width >= 8, selection.height >= 8 else { return }
        let pxW = Int((selection.width * scaleFactor).rounded())
        let pxH = Int((selection.height * scaleFactor).rounded())
        let text = "\(Int(selection.width.rounded())) × \(Int(selection.height.rounded())) pt  (\(pxW)×\(pxH) px)"

        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium),
            .foregroundColor: NSColor.white
        ]
        let textSize = (text as NSString).size(withAttributes: attrs)
        let padX: CGFloat = 8
        let padY: CGFloat = 4
        let badgeW = textSize.width + padX * 2
        let badgeH = textSize.height + padY * 2

        var badgeX = selection.minX
        var badgeY = selection.minY - badgeH - 6
        if badgeY < canvasBounds.minY + 4 {
            badgeY = selection.minY + 6
            badgeX = selection.minX + 6
        }
        badgeX = min(max(badgeX, canvasBounds.minX + 4), canvasBounds.maxX - badgeW - 4)

        let badgeRect = CGRect(x: badgeX, y: badgeY, width: badgeW, height: badgeH)
        let path = CGPath(roundedRect: badgeRect, cornerWidth: 6, cornerHeight: 6, transform: nil)
        ctx.saveGState()
        ctx.addPath(path)
        ctx.setFillColor(NSColor.black.withAlphaComponent(0.75).cgColor)
        ctx.fillPath()
        (text as NSString).draw(
            at: CGPoint(x: badgeRect.minX + padX, y: badgeRect.minY + padY),
            withAttributes: attrs
        )
        ctx.restoreGState()
    }
}
