import AppKit
import CoreGraphics
import Foundation

/// 负责 macOS 三套坐标系之间的精准转换：
/// 1. AppKit 全局坐标系（原点在主屏左下角，Y 轴向上，单位 Points）
/// 2. Quartz / CGWindow 全局坐标系（原点在主屏左上角，Y 轴向下，单位 Points）
/// 3. Flipped 屏幕局部视图坐标系（原点在该屏幕左上角，Y 轴向下，单位 Points）与 Bitmap 物理像素坐标系（Pixels）
public enum CoordinateConverter {
    /// 获取主屏幕（AppKit 原点为 (0,0) 的屏幕）高度
    public static func primaryScreenHeight(screens: [CGRect]) -> CGFloat {
        if let primary = screens.first(where: { $0.origin == .zero }) {
            return primary.height
        }
        return screens.first?.height ?? 0
    }

    /// Quartz 全局矩形（左上原点，Y 向下） -> AppKit 全局矩形（左下原点，Y 向上）
    public static func quartzToAppKit(_ quartzRect: CGRect, primaryScreenHeight: CGFloat) -> CGRect {
        CGRect(
            x: quartzRect.origin.x,
            y: primaryScreenHeight - quartzRect.origin.y - quartzRect.height,
            width: quartzRect.width,
            height: quartzRect.height
        )
    }

    /// AppKit 全局矩形（左下原点，Y 向上） -> Quartz 全局矩形（左上原点，Y 向下）
    public static func appKitToQuartz(_ appKitRect: CGRect, primaryScreenHeight: CGFloat) -> CGRect {
        CGRect(
            x: appKitRect.origin.x,
            y: primaryScreenHeight - appKitRect.origin.y - appKitRect.height,
            width: appKitRect.width,
            height: appKitRect.height
        )
    }

    /// 将 Quartz 全局窗口矩形转换为某块屏幕的 Flipped 局部视图坐标（左上角 (0,0)，Y 向下）
    public static func quartzGlobalToScreenLocalFlipped(
        _ quartzWindowRect: CGRect,
        screenAppKitFrame: CGRect,
        primaryScreenHeight: CGFloat
    ) -> CGRect {
        let screenQuartzFrame = appKitToQuartz(screenAppKitFrame, primaryScreenHeight: primaryScreenHeight)
        return CGRect(
            x: quartzWindowRect.origin.x - screenQuartzFrame.origin.x,
            y: quartzWindowRect.origin.y - screenQuartzFrame.origin.y,
            width: quartzWindowRect.width,
            height: quartzWindowRect.height
        )
    }

    /// 将屏幕局部 Flipped 逻辑选区（Points）转换为底层 CGImage 的物理像素裁剪矩形（Pixels），并限制在图像边界内
    public static func localFlippedToPixelCropRect(
        _ localRect: CGRect,
        viewSize: CGSize,
        imagePixelSize: CGSize
    ) -> CGRect {
        guard viewSize.width > 0, viewSize.height > 0,
              imagePixelSize.width > 0, imagePixelSize.height > 0 else {
            return .zero
        }

        let standardized = localRect.standardized
        let scaleX = imagePixelSize.width / viewSize.width
        let scaleY = imagePixelSize.height / viewSize.height

        let rawPixelRect = CGRect(
            x: (standardized.origin.x * scaleX).rounded(.down),
            y: (standardized.origin.y * scaleY).rounded(.down),
            width: (standardized.width * scaleX).rounded(.up),
            height: (standardized.height * scaleY).rounded(.up)
        )

        let imageBounds = CGRect(origin: .zero, size: imagePixelSize)
        return rawPixelRect.intersection(imageBounds)
    }

    /// 根据起止两个拖拽点计算标准化选区并限制在画布边界内
    public static func clampedSelectionRect(from start: CGPoint, to current: CGPoint, in bounds: CGRect) -> CGRect {
        let clampedStart = CGPoint(
            x: min(max(start.x, bounds.minX), bounds.maxX),
            y: min(max(start.y, bounds.minY), bounds.maxY)
        )
        let clampedCurrent = CGPoint(
            x: min(max(current.x, bounds.minX), bounds.maxX),
            y: min(max(current.y, bounds.minY), bounds.maxY)
        )
        return CGRect(
            x: min(clampedStart.x, clampedCurrent.x),
            y: min(clampedStart.y, clampedCurrent.y),
            width: abs(clampedCurrent.x - clampedStart.x),
            height: abs(clampedCurrent.y - clampedStart.y)
        )
    }
}

public extension CGContext {
    /// 在 Flipped（左上原点，Y 向下）的 CGContext 中正向绘制 CGImage
    func drawImageInFlippedContext(_ image: CGImage, in rect: CGRect) {
        saveGState()
        translateBy(x: rect.minX, y: rect.maxY)
        scaleBy(x: 1.0, y: -1.0)
        draw(image, in: CGRect(origin: .zero, size: rect.size))
        restoreGState()
    }
}
