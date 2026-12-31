import AppKit
import CoreGraphics
import Foundation
import ScreenCaptureKit

/// 单个可见窗口的几何与元信息快照（局部坐标基于所属屏幕左上角 Flipped 坐标系）
public struct CapturedWindowInfo: Equatable {
    public let windowID: CGWindowID
    public let ownerName: String
    public let title: String
    /// 在当前屏幕局部 Flipped 坐标系下的窗口矩形（已裁剪到屏幕可见范围内）
    public let localFrame: CGRect
    /// 窗口在当前屏幕局部 Flipped 坐标系下的原始完整矩形（未裁剪屏幕边缘，便于判断圆角是否贴边）
    public let rawLocalFrame: CGRect

    public init(
        windowID: CGWindowID,
        ownerName: String,
        title: String,
        localFrame: CGRect,
        rawLocalFrame: CGRect
    ) {
        self.windowID = windowID
        self.ownerName = ownerName
        self.title = title
        self.localFrame = localFrame
        self.rawLocalFrame = rawLocalFrame
    }
}

/// 单块显示器的瞬时冻结快照
public struct ScreenSnapshot {
    public let displayID: CGDirectDisplayID
    public let screenFrame: CGRect
    public let scaleFactor: CGFloat
    public let cgImage: CGImage
    /// 按从顶到底 Z-Order 排列的当前屏幕可见窗口列表
    public let windows: [CapturedWindowInfo]

    public init(
        displayID: CGDirectDisplayID,
        screenFrame: CGRect,
        scaleFactor: CGFloat,
        cgImage: CGImage,
        windows: [CapturedWindowInfo]
    ) {
        self.displayID = displayID
        self.screenFrame = screenFrame
        self.scaleFactor = scaleFactor
        self.cgImage = cgImage
        self.windows = windows
    }

    /// 按 Z-Order 查找鼠标光标命中的最顶层窗口
    public func topWindow(at localPoint: CGPoint) -> CapturedWindowInfo? {
        windows.first { $0.localFrame.contains(localPoint) }
    }
}

public enum CaptureError: LocalizedError {
    case permissionDenied
    case noActiveDisplay
    case captureFailed(String)

    public var errorDescription: String? {
        switch self {
        case .permissionDenied:
            return "未授予屏幕录制权限"
        case .noActiveDisplay:
            return "未检测到可用显示器"
        case .captureFailed(let detail):
            return "屏幕采样失败：\(detail)"
        }
    }
}

public final class CaptureEngine {
    public init() {}

    /// 瞬时采集所有连接显示器的高清 Retina 图像与窗口层级快照
    @MainActor
    public func captureAllScreens() async throws -> [ScreenSnapshot] {
        let nsScreens = NSScreen.screens
        guard !nsScreens.isEmpty else {
            throw CaptureError.noActiveDisplay
        }

        let primaryHeight = CoordinateConverter.primaryScreenHeight(screens: nsScreens.map(\.frame))
        let globalQuartzWindows = Self.snapshotVisibleQuartzWindows()

        let shareableContent: SCShareableContent
        do {
            shareableContent = try await SCShareableContent.excludingDesktopWindows(
                false,
                onScreenWindowsOnly: true
            )
        } catch {
            throw CaptureError.permissionDenied
        }

        let ownPID = ProcessInfo.processInfo.processIdentifier
        let excludedApps = shareableContent.applications.filter { $0.processID == ownPID }

        var snapshots: [ScreenSnapshot] = []
        for screen in nsScreens {
            guard let displayID = screen.displayID,
                  let scDisplay = shareableContent.displays.first(where: { $0.displayID == displayID }) else {
                continue
            }

            let scale = max(screen.backingScaleFactor, 1.0)
            let filter = SCContentFilter(
                display: scDisplay,
                excludingApplications: excludedApps,
                exceptingWindows: []
            )

            let config = SCStreamConfiguration()
            config.width = Int((screen.frame.width * scale).rounded())
            config.height = Int((screen.frame.height * scale).rounded())
            config.showsCursor = false
            config.capturesAudio = false
            config.pixelFormat = kCVPixelFormatType_32BGRA

            let image: CGImage
            do {
                image = try await SCScreenshotManager.captureImage(
                    contentFilter: filter,
                    configuration: config
                )
            } catch {
                throw CaptureError.captureFailed(error.localizedDescription)
            }

            let screenBounds = CGRect(origin: .zero, size: screen.frame.size)
            let localWindows: [CapturedWindowInfo] = globalQuartzWindows.compactMap { win in
                let rawLocal = CoordinateConverter.quartzGlobalToScreenLocalFlipped(
                    win.quartzRect,
                    screenAppKitFrame: screen.frame,
                    primaryScreenHeight: primaryHeight
                )
                let clipped = rawLocal.intersection(screenBounds)
                guard !clipped.isNull, clipped.width >= 24, clipped.height >= 24 else {
                    return nil
                }
                return CapturedWindowInfo(
                    windowID: win.windowID,
                    ownerName: win.ownerName,
                    title: win.title,
                    localFrame: clipped,
                    rawLocalFrame: rawLocal
                )
            }

            snapshots.append(
                ScreenSnapshot(
                    displayID: displayID,
                    screenFrame: screen.frame,
                    scaleFactor: scale,
                    cgImage: image,
                    windows: localWindows
                )
            )
        }

        guard !snapshots.isEmpty else {
            throw CaptureError.noActiveDisplay
        }
        return snapshots
    }

    private struct RawQuartzWindow {
        let windowID: CGWindowID
        let ownerName: String
        let title: String
        let quartzRect: CGRect
    }

    /// 采集当前屏幕所有普通层级（layer == 0）可见应用窗口，保持 Z-Order 顺序
    private static func snapshotVisibleQuartzWindows() -> [RawQuartzWindow] {
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let infoList = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else {
            return []
        }

        let ownPID = ProcessInfo.processInfo.processIdentifier
        var results: [RawQuartzWindow] = []

        for info in infoList {
            if let pid = info[kCGWindowOwnerPID as String] as? pid_t, pid == ownPID {
                continue
            }
            let layer = info[kCGWindowLayer as String] as? Int ?? -1
            guard layer == 0 else { continue }

            let alpha = info[kCGWindowAlpha as String] as? Double ?? 1.0
            guard alpha > 0.05 else { continue }

            guard let boundsDict = info[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: boundsDict),
                  rect.width >= 40,
                  rect.height >= 40 else {
                continue
            }

            let windowID = info[kCGWindowNumber as String] as? CGWindowID ?? 0
            let ownerName = info[kCGWindowOwnerName as String] as? String ?? ""
            let title = info[kCGWindowName as String] as? String ?? ""

            results.append(
                RawQuartzWindow(
                    windowID: windowID,
                    ownerName: ownerName,
                    title: title,
                    quartzRect: rect
                )
            )
        }
        return results
    }
}

public extension NSScreen {
    var displayID: CGDirectDisplayID? {
        deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
    }
}
