import AppKit
import Combine
import CoreGraphics
import Foundation
import SwiftUI

public enum AnnotationTool: String, CaseIterable, Identifiable {
    case select
    case rectangle
    case ellipse
    case arrow
    case counter
    case text
    case mosaic

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .select:    return "移动截图框 / 选择标注"
        case .rectangle: return "矩形框"
        case .ellipse:   return "椭圆框"
        case .arrow:     return "箭头"
        case .counter:   return "序号标注"
        case .text:      return "文本"
        case .mosaic:    return "马赛克"
        }
    }

    public var symbolName: String {
        switch self {
        case .select:    return "cursorarrow"
        case .rectangle: return "rectangle"
        case .ellipse:   return "circle"
        case .arrow:     return "arrow.up.right"
        case .counter:   return "1.circle.fill"
        case .text:      return "textformat"
        case .mosaic:    return "checkerboard.rectangle"
        }
    }
}

public enum StrokeSize: String, CaseIterable, Identifiable {
    case small
    case medium
    case large

    public var id: String { rawValue }

    public var lineWidth: CGFloat {
        switch self {
        case .small:  return 2.5
        case .medium: return 4.0
        case .large:  return 6.5
        }
    }

    public var fontSize: CGFloat {
        switch self {
        case .small:  return 15
        case .medium: return 21
        case .large:  return 29
        }
    }

    public var mosaicBrushWidth: CGFloat {
        switch self {
        case .small:  return 18
        case .medium: return 30
        case .large:  return 46
        }
    }

    public var badgeRadius: CGFloat {
        switch self {
        case .small:  return 11
        case .medium: return 14
        case .large:  return 18
        }
    }

    public var dotDiameter: CGFloat {
        switch self {
        case .small:  return 6
        case .medium: return 10
        case .large:  return 14
        }
    }
}

public struct AnnotationPaletteColor: Identifiable, Equatable {
    public let id: String
    public let name: String
    public let r: CGFloat
    public let g: CGFloat
    public let b: CGFloat

    public var nsColor: NSColor {
        NSColor(srgbRed: r, green: g, blue: b, alpha: 1.0)
    }

    public var swiftUIColor: Color {
        Color(.sRGB, red: Double(r), green: Double(g), blue: Double(b), opacity: 1.0)
    }

    public static let presets: [AnnotationPaletteColor] = [
        AnnotationPaletteColor(id: "red", name: "珊瑚红", r: 1.00, g: 0.23, b: 0.19),
        AnnotationPaletteColor(id: "orange", name: "琥珀橙", r: 1.00, g: 0.58, b: 0.00),
        AnnotationPaletteColor(id: "yellow", name: "明亮黄", r: 1.00, g: 0.80, b: 0.00),
        AnnotationPaletteColor(id: "green", name: "翡翠绿", r: 0.20, g: 0.78, b: 0.35),
        AnnotationPaletteColor(id: "blue", name: "电光蓝", r: 0.00, g: 0.48, b: 1.00),
        AnnotationPaletteColor(id: "white", name: "纯净白", r: 1.00, g: 1.00, b: 1.00)
    ]

    public static let defaultRed = presets[0]
}

public enum AnnotationPayload: Equatable {
    case rectangle(CGRect)
    case ellipse(CGRect)
    case arrow(start: CGPoint, end: CGPoint)
    case counter(center: CGPoint, number: Int, radius: CGFloat)
    case text(origin: CGPoint, content: String, fontSize: CGFloat)
    case mosaic(points: [CGPoint], brushWidth: CGFloat)
}

public struct AnnotationItem: Identifiable, Equatable {
    public let id: UUID
    public var color: AnnotationPaletteColor
    public var lineWidth: CGFloat
    public var payload: AnnotationPayload

    public init(
        id: UUID = UUID(),
        color: AnnotationPaletteColor,
        lineWidth: CGFloat,
        payload: AnnotationPayload
    ) {
        self.id = id
        self.color = color
        self.lineWidth = lineWidth
        self.payload = payload
    }

    public var isMosaic: Bool {
        if case .mosaic = payload { return true }
        return false
    }

    /// 计算标注项的包围盒，用于点选命中与选中外框绘制
    public var boundingBox: CGRect {
        switch payload {
        case .rectangle(let rect), .ellipse(let rect):
            return rect.standardized.insetBy(dx: -lineWidth, dy: -lineWidth)
        case .arrow(let start, let end):
            let minX = min(start.x, end.x)
            let minY = min(start.y, end.y)
            let maxX = max(start.x, end.x)
            let maxY = max(start.y, end.y)
            let pad = max(lineWidth * 3, 12)
            return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY).insetBy(dx: -pad, dy: -pad)
        case .counter(let center, _, let radius):
            return CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
        case .text(let origin, let content, let fontSize):
            let font = NSFont.systemFont(ofSize: fontSize, weight: .semibold)
            let size = (content as NSString).size(withAttributes: [.font: font])
            return CGRect(origin: origin, size: CGSize(width: max(size.width, 20), height: max(size.height, fontSize)))
        case .mosaic(let points, let brushWidth):
            guard let first = points.first else { return .zero }
            var minX = first.x, maxX = first.x, minY = first.y, maxY = first.y
            for p in points {
                minX = min(minX, p.x)
                maxX = max(maxX, p.x)
                minY = min(minY, p.y)
                maxY = max(maxY, p.y)
            }
            let r = brushWidth / 2
            return CGRect(x: minX - r, y: minY - r, width: (maxX - minX) + brushWidth, height: (maxY - minY) + brushWidth)
        }
    }

    /// 检测点是否命中该标注项
    public func hitTest(_ point: CGPoint, tolerance: CGFloat = 6.0) -> Bool {
        switch payload {
        case .rectangle(let rect):
            let r = rect.standardized
            let outer = r.insetBy(dx: -(lineWidth / 2 + tolerance), dy: -(lineWidth / 2 + tolerance))
            let inner = r.insetBy(dx: lineWidth / 2 + tolerance, dy: lineWidth / 2 + tolerance)
            if inner.width > 0 && inner.height > 0 {
                return outer.contains(point) && !inner.contains(point)
            }
            return outer.contains(point)
        case .ellipse(let rect):
            let r = rect.standardized
            guard r.width > 0, r.height > 0 else { return false }
            let cx = r.midX, cy = r.midY
            let rx = r.width / 2, ry = r.height / 2
            let normDist = hypot((point.x - cx) / max(rx, 1), (point.y - cy) / max(ry, 1))
            let tolRatio = (lineWidth + tolerance * 2) / max(min(rx, ry), 1)
            return abs(normDist - 1.0) <= max(tolRatio, 0.22)
        case .arrow(let start, let end):
            return AnnotationGeometry.distanceFromPoint(point, toSegmentFrom: start, to: end) <= max(lineWidth * 2.2, 10)
        case .counter(let center, _, let radius):
            return hypot(point.x - center.x, point.y - center.y) <= radius + tolerance
        case .text:
            return boundingBox.insetBy(dx: -4, dy: -4).contains(point)
        case .mosaic:
            return false // 马赛克涂抹层通过撤销管理，避免挡住上层矢量对象的点选
        }
    }

    /// 平移该标注项
    public mutating func translate(by delta: CGSize) {
        switch payload {
        case .rectangle(let rect):
            payload = .rectangle(rect.offsetBy(dx: delta.width, dy: delta.height))
        case .ellipse(let rect):
            payload = .ellipse(rect.offsetBy(dx: delta.width, dy: delta.height))
        case .arrow(let start, let end):
            payload = .arrow(
                start: CGPoint(x: start.x + delta.width, y: start.y + delta.height),
                end: CGPoint(x: end.x + delta.width, y: end.y + delta.height)
            )
        case .counter(let center, let number, let radius):
            payload = .counter(
                center: CGPoint(x: center.x + delta.width, y: center.y + delta.height),
                number: number,
                radius: radius
            )
        case .text(let origin, let content, let fontSize):
            payload = .text(
                origin: CGPoint(x: origin.x + delta.width, y: origin.y + delta.height),
                content: content,
                fontSize: fontSize
            )
        case .mosaic(let points, let brushWidth):
            payload = .mosaic(
                points: points.map { CGPoint(x: $0.x + delta.width, y: $0.y + delta.height) },
                brushWidth: brushWidth
            )
        }
    }
}

public enum AnnotationGeometry {
    /// 计算具有粗细渐变杆身与内凹燕尾头部的矢量箭头顶点（7 顶点闭合多边形）
    public static func arrowPolygonPoints(from start: CGPoint, to end: CGPoint, lineWidth: CGFloat) -> [CGPoint] {
        let dx = end.x - start.x
        let dy = end.y - start.y
        let length = hypot(dx, dy)
        guard length >= 2.0 else { return [] }

        let ux = dx / length
        let uy = dy / length
        let nx = -uy
        let ny = ux

        let headLength = min(max(lineWidth * 4.4, 15.0), length * 0.58)
        let headHalfWidth = headLength * 0.48
        let neckDist = headLength * 0.76
        let tailHalfWidth = max(lineWidth * 0.22, 0.9)
        let neckHalfWidth = max(lineWidth * 0.60, 2.2)

        let neckCenter = CGPoint(x: end.x - ux * neckDist, y: end.y - uy * neckDist)
        let wingBase = CGPoint(x: end.x - ux * headLength, y: end.y - uy * headLength)

        return [
            CGPoint(x: start.x + nx * tailHalfWidth, y: start.y + ny * tailHalfWidth),
            CGPoint(x: neckCenter.x + nx * neckHalfWidth, y: neckCenter.y + ny * neckHalfWidth),
            CGPoint(x: wingBase.x + nx * headHalfWidth, y: wingBase.y + ny * headHalfWidth),
            end,
            CGPoint(x: wingBase.x - nx * headHalfWidth, y: wingBase.y - ny * headHalfWidth),
            CGPoint(x: neckCenter.x - nx * neckHalfWidth, y: neckCenter.y - ny * neckHalfWidth),
            CGPoint(x: start.x - nx * tailHalfWidth, y: start.y - ny * tailHalfWidth)
        ]
    }

    /// 点到线段的最短距离
    public static func distanceFromPoint(_ p: CGPoint, toSegmentFrom a: CGPoint, to b: CGPoint) -> CGFloat {
        let dx = b.x - a.x
        let dy = b.y - a.y
        let lenSq = dx * dx + dy * dy
        guard lenSq > 0.0001 else { return hypot(p.x - a.x, p.y - a.y) }
        let t = min(max(((p.x - a.x) * dx + (p.y - a.y) * dy) / lenSq, 0.0), 1.0)
        let projX = a.x + t * dx
        let projY = a.y + t * dy
        return hypot(p.x - projX, p.y - projY)
    }
}

/// 供 SwiftUI 浮动工具栏与 AppKit 画布双向同步的会话标注状态
@MainActor
public final class AnnotationToolbarState: ObservableObject {
    @Published public var activeTool: AnnotationTool = .select
    @Published public var activeColor: AnnotationPaletteColor = .defaultRed
    @Published public var strokeSize: StrokeSize = .medium
    @Published public var canUndo: Bool = false
    @Published public var canRedo: Bool = false
    @Published public var useRoundedWindowCorners: Bool
    @Published public var isWindowSelection: Bool = false
    /// 当工具栏位于选区上方或大窗口内部底边时为 true：主工具栏贴底保持原位，二级颜色栏向上展开
    @Published public var expandUpward: Bool = false

    public init(useRoundedWindowCorners: Bool = AppSettings.shared.windowRoundedCorners) {
        self.useRoundedWindowCorners = useRoundedWindowCorners
    }
}
