import AppKit
import CoreGraphics
import CoreImage
import Foundation

public enum AnnotationRenderer {
    private static let ciContext = CIContext(options: [.useSoftwareRenderer: false])

    /// 使用 CoreImage CIPixellate 预生成高清马赛克底图缓存
    public static func generatePixellatedImage(from sourceImage: CGImage, pixelScale: CGFloat = 22.0) -> CGImage? {
        let ciInput = CIImage(cgImage: sourceImage)
        let extent = ciInput.extent
        guard let filter = CIFilter(name: "CIPixellate") else { return nil }
        filter.setValue(ciInput.clampedToExtent(), forKey: kCIInputImageKey)
        filter.setValue(CIVector(x: extent.midX, y: extent.midY), forKey: kCIInputCenterKey)
        filter.setValue(max(pixelScale, 8.0), forKey: kCIInputScaleKey)

        guard let output = filter.outputImage?.cropped(to: extent) else { return nil }
        return ciContext.createCGImage(output, from: extent)
    }

    /// 统一渲染所有标注（包含底层马赛克层与上层矢量标注），屏幕预览与离屏 Retina 导出完全共用
    public static func renderAll(
        items: [AnnotationItem],
        activeDraft: AnnotationItem?,
        selectedItemID: UUID?,
        in ctx: CGContext,
        clipRect: CGRect,
        canvasSize: CGSize,
        pixellatedImage: CGImage?
    ) {
        ctx.saveGState()
        ctx.clip(to: clipRect)

        let allItems = items + (activeDraft.map { [$0] } ?? [])

        // 1. 先绘制马赛克涂抹层（位于底图之上、矢量标注之下）
        if let pixImage = pixellatedImage {
            let fullBounds = CGRect(origin: .zero, size: canvasSize)
            for item in allItems {
                if case .mosaic(let points, let brushWidth) = item.payload, !points.isEmpty {
                    drawMosaicStroke(points: points, brushWidth: brushWidth, pixellatedImage: pixImage, fullBounds: fullBounds, in: ctx)
                }
            }
        }

        // 2. 绘制上层矢量标注（框选、椭圆、箭头、序号徽章、文字）
        for item in allItems where !item.isMosaic {
            drawVectorItem(item, in: ctx)
        }

        // 3. 若有当前选中的标注项（仅在屏幕交互时传入），绘制高亮辅助虚线框
        if let selectedID = selectedItemID,
           let selected = items.first(where: { $0.id == selectedID }) {
            let box = selected.boundingBox.insetBy(dx: -3, dy: -3)
            ctx.saveGState()
            ctx.setStrokeColor(NSColor.systemCyan.cgColor)
            ctx.setLineWidth(1.2)
            ctx.setLineDash(phase: 0, lengths: [4, 3])
            ctx.stroke(box)
            ctx.restoreGState()
        }

        ctx.restoreGState()
    }

    private static func drawMosaicStroke(
        points: [CGPoint],
        brushWidth: CGFloat,
        pixellatedImage: CGImage,
        fullBounds: CGRect,
        in ctx: CGContext
    ) {
        ctx.saveGState()
        let path = CGMutablePath()
        if points.count == 1 {
            let p = points[0]
            let r = brushWidth / 2
            path.addEllipse(in: CGRect(x: p.x - r, y: p.y - r, width: brushWidth, height: brushWidth))
            ctx.addPath(path)
            ctx.clip()
        } else {
            path.move(to: points[0])
            for i in 1..<points.count {
                path.addLine(to: points[i])
            }
            ctx.addPath(path)
            ctx.setLineWidth(brushWidth)
            ctx.setLineCap(.round)
            ctx.setLineJoin(.round)
            ctx.replacePathWithStrokedPath()
            ctx.clip()
        }
        ctx.drawImageInFlippedContext(pixellatedImage, in: fullBounds)
        ctx.restoreGState()
    }

    private static func drawVectorItem(_ item: AnnotationItem, in ctx: CGContext) {
        ctx.saveGState()
        let cgColor = item.color.nsColor.cgColor

        switch item.payload {
        case .rectangle(let rawRect):
            let rect = rawRect.standardized
            guard rect.width >= 1, rect.height >= 1 else { break }
            ctx.setShadow(offset: CGSize(width: 0, height: 1), blur: 3, color: NSColor.black.withAlphaComponent(0.28).cgColor)
            let path = CGPath(roundedRect: rect, cornerWidth: 3, cornerHeight: 3, transform: nil)
            ctx.addPath(path)
            ctx.setStrokeColor(cgColor)
            ctx.setLineWidth(item.lineWidth)
            ctx.setLineJoin(.round)
            ctx.strokePath()

        case .ellipse(let rawRect):
            let rect = rawRect.standardized
            guard rect.width >= 1, rect.height >= 1 else { break }
            ctx.setShadow(offset: CGSize(width: 0, height: 1), blur: 3, color: NSColor.black.withAlphaComponent(0.28).cgColor)
            ctx.setStrokeColor(cgColor)
            ctx.setLineWidth(item.lineWidth)
            ctx.strokeEllipse(in: rect)

        case .arrow(let start, let end):
            let pts = AnnotationGeometry.arrowPolygonPoints(from: start, to: end, lineWidth: item.lineWidth)
            guard pts.count >= 3 else { break }
            ctx.setShadow(offset: CGSize(width: 0, height: 1.5), blur: 3.5, color: NSColor.black.withAlphaComponent(0.32).cgColor)
            ctx.beginPath()
            ctx.move(to: pts[0])
            for p in pts.dropFirst() {
                ctx.addLine(to: p)
            }
            ctx.closePath()
            ctx.setFillColor(cgColor)
            ctx.fillPath()

        case .counter(let center, let number, let radius):
            let circleRect = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
            ctx.saveGState()
            ctx.setShadow(offset: CGSize(width: 0, height: 2), blur: 5, color: NSColor.black.withAlphaComponent(0.35).cgColor)
            ctx.setFillColor(cgColor)
            ctx.fillEllipse(in: circleRect)
            ctx.restoreGState()

            ctx.setStrokeColor(NSColor.white.cgColor)
            ctx.setLineWidth(2.0)
            ctx.strokeEllipse(in: circleRect)

            let textColor: NSColor = (item.color.id == "white" || item.color.id == "yellow") ? .black : .white
            let font = NSFont.systemFont(ofSize: radius * 1.15, weight: .bold)
            let attrs: [NSAttributedString.Key: Any] = [
                .font: font,
                .foregroundColor: textColor
            ]
            let str = "\(number)" as NSString
            let textSize = str.size(withAttributes: attrs)
            let drawOrigin = CGPoint(
                x: center.x - textSize.width / 2,
                y: center.y - textSize.height / 2
            )
            // 确保 NSString.draw 使用当前 CGContext（兼容离屏导出与屏幕渲染）
            let nsCtx = NSGraphicsContext(cgContext: ctx, flipped: true)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = nsCtx
            str.draw(at: drawOrigin, withAttributes: attrs)
            NSGraphicsContext.restoreGraphicsState()

        case .text(let origin, let content, let fontSize):
            guard !content.isEmpty else { break }
            let shadow = NSShadow()
            shadow.shadowOffset = CGSize(width: 0, height: -1)
            shadow.shadowBlurRadius = 3.0
            shadow.shadowColor = NSColor.black.withAlphaComponent(0.55)

            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: fontSize, weight: .semibold),
                .foregroundColor: item.color.nsColor,
                .shadow: shadow
            ]
            let nsCtx = NSGraphicsContext(cgContext: ctx, flipped: true)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = nsCtx
            (content as NSString).draw(at: origin, withAttributes: attrs)
            NSGraphicsContext.restoreGraphicsState()

        case .mosaic:
            break
        }

        ctx.restoreGState()
    }
}
