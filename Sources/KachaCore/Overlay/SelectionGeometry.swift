import AppKit
import CoreGraphics
import Foundation

/// 选区周边的 8 个缩放控制点
public enum ResizeHandle: CaseIterable, Equatable {
    case topLeft
    case top
    case topRight
    case right
    case bottomRight
    case bottom
    case bottomLeft
    case left

    /// 在 Flipped 坐标系（左上原点，Y 向下）下计算该控制点的中心坐标
    public func point(in rect: CGRect) -> CGPoint {
        switch self {
        case .topLeft:     return CGPoint(x: rect.minX, y: rect.minY)
        case .top:         return CGPoint(x: rect.midX, y: rect.minY)
        case .topRight:    return CGPoint(x: rect.maxX, y: rect.minY)
        case .right:       return CGPoint(x: rect.maxX, y: rect.midY)
        case .bottomRight: return CGPoint(x: rect.maxX, y: rect.maxY)
        case .bottom:      return CGPoint(x: rect.midX, y: rect.maxY)
        case .bottomLeft:  return CGPoint(x: rect.minX, y: rect.maxY)
        case .left:        return CGPoint(x: rect.minX, y: rect.midY)
        }
    }

    public var cursor: NSCursor {
        switch self {
        case .left, .right:
            return .resizeLeftRight
        case .top, .bottom:
            return .resizeUpDown
        case .topLeft, .bottomRight, .topRight, .bottomLeft:
            return .crosshair
        }
    }
}

public enum SelectionGeometry {
    /// 检测鼠标点击位置是否命中了 8 个控制点之一
    public static func hitTestHandle(
        at point: CGPoint,
        in selectionRect: CGRect,
        tolerance: CGFloat = 7.0
    ) -> ResizeHandle? {
        guard selectionRect.width > 0, selectionRect.height > 0 else { return nil }
        for handle in ResizeHandle.allCases {
            let center = handle.point(in: selectionRect)
            if hypot(point.x - center.x, point.y - center.y) <= tolerance {
                return handle
            }
        }
        return nil
    }

    /// 拖拽某个控制点后计算新的标准化选区矩形（支持反向交叉翻转，并限制在画布边界内）
    public static func resizedRect(
        initialRect: CGRect,
        handle: ResizeHandle,
        delta: CGSize,
        in bounds: CGRect,
        minSize: CGFloat = 4.0
    ) -> CGRect {
        var minX = initialRect.minX
        var maxX = initialRect.maxX
        var minY = initialRect.minY
        var maxY = initialRect.maxY

        switch handle {
        case .topLeft:
            minX += delta.width
            minY += delta.height
        case .top:
            minY += delta.height
        case .topRight:
            maxX += delta.width
            minY += delta.height
        case .right:
            maxX += delta.width
        case .bottomRight:
            maxX += delta.width
            maxY += delta.height
        case .bottom:
            maxY += delta.height
        case .bottomLeft:
            minX += delta.width
            maxY += delta.height
        case .left:
            minX += delta.width
        }

        let clampedX1 = min(max(min(minX, maxX), bounds.minX), bounds.maxX)
        let clampedX2 = min(max(max(minX, maxX), bounds.minX), bounds.maxX)
        let clampedY1 = min(max(min(minY, maxY), bounds.minY), bounds.maxY)
        let clampedY2 = min(max(max(minY, maxY), bounds.minY), bounds.maxY)

        let width = max(clampedX2 - clampedX1, minSize)
        let height = max(clampedY2 - clampedY1, minSize)

        let finalX = min(clampedX1, max(bounds.maxX - width, bounds.minX))
        let finalY = min(clampedY1, max(bounds.maxY - height, bounds.minY))

        return CGRect(x: finalX, y: finalY, width: width, height: height)
    }

    /// 平移整个选区并限制不超出屏幕边界
    public static func movedRect(
        initialRect: CGRect,
        delta: CGSize,
        in bounds: CGRect
    ) -> CGRect {
        var newX = initialRect.origin.x + delta.width
        var newY = initialRect.origin.y + delta.height
        newX = min(max(newX, bounds.minX), max(bounds.maxX - initialRect.width, bounds.minX))
        newY = min(max(newY, bounds.minY), max(bounds.maxY - initialRect.height, bounds.minY))
        return CGRect(x: newX, y: newY, width: initialRect.width, height: initialRect.height)
    }

    public struct ToolbarPlacement: Equatable {
        public let origin: CGPoint
        public let expandUpward: Bool

        public init(origin: CGPoint, expandUpward: Bool) {
            self.origin = origin
            self.expandUpward = expandUpward
        }
    }

    /// 计算浮动工具栏在选区正下方右对齐的位置与二级面板展开方向：
    /// - 水平方向：严格与选区右边缘 `selection.maxX` 右对齐（仅在超出屏幕物理边缘时安全钳制）；
    /// - 垂直方向：只要选区正下方放得下主工具栏单行 (`mainBarHeight`)，主工具栏始终固定在选区正下方 `gap` 处；
    ///   若下方剩余空间足够同时容纳二级栏则向下展开，否则主栏仍固定在选区正下方、二级栏向上展开；
    /// - 仅当选区拉到屏幕最底端物理极限放不下主栏时，才翻转至上方或屏幕内底边。
    public static func floatingToolbarPlacement(
        for selection: CGRect,
        toolbarSize: CGSize,
        mainBarHeight: CGFloat = 40.0,
        in canvasBounds: CGRect,
        gap: CGFloat = 8.0,
        edgePadding: CGFloat = 4.0
    ) -> ToolbarPlacement {
        // 严格右对齐选区右边线 selection.maxX
        var x = selection.maxX - toolbarSize.width
        x = min(max(x, canvasBounds.minX + edgePadding), canvasBounds.maxX - toolbarSize.width - edgePadding)

        let belowMainTopY = selection.maxY + gap

        // 1. 首选：选区正下方空间足够放下「主栏 + 二级栏」-> 放在正下方，二级栏向下展开
        if belowMainTopY + toolbarSize.height + edgePadding <= canvasBounds.maxY {
            return ToolbarPlacement(origin: CGPoint(x: x, y: belowMainTopY), expandUpward: false)
        }

        // 2. 次选：选区正下方空间足够放下「主工具栏单行」（例如最大化至 Dock 上沿的窗口）
        //    主工具栏依然固定在选区正下方 belowMainTopY 处，二级栏按需向主栏上方展开
        if belowMainTopY + mainBarHeight + edgePadding <= canvasBounds.maxY {
            let originY = belowMainTopY + mainBarHeight - toolbarSize.height
            return ToolbarPlacement(origin: CGPoint(x: x, y: originY), expandUpward: true)
        }

        // 3. 选区已贴到屏幕物理底边，正下方放不下主工具栏 -> 翻转到选区正上方右对齐
        let aboveOriginY = selection.minY - gap - toolbarSize.height
        if aboveOriginY >= canvasBounds.minY + edgePadding {
            return ToolbarPlacement(origin: CGPoint(x: x, y: aboveOriginY), expandUpward: true)
        }

        // 4. 全屏选区兜底：贴在选区内部右下角右对齐
        let insideOriginY = min(selection.maxY - gap, canvasBounds.maxY - edgePadding) - toolbarSize.height
        return ToolbarPlacement(
            origin: CGPoint(x: x, y: max(insideOriginY, canvasBounds.minY + edgePadding)),
            expandUpward: true
        )
    }

    public static func floatingToolbarOrigin(
        for selection: CGRect,
        toolbarSize: CGSize,
        in canvasBounds: CGRect,
        margin: CGFloat = 8.0
    ) -> CGPoint {
        floatingToolbarPlacement(
            for: selection,
            toolbarSize: toolbarSize,
            in: canvasBounds,
            gap: margin
        ).origin
    }
}
