import AppKit
import CoreGraphics
import Foundation

public enum PermissionManager {
    /// 检查当前是否已拥有屏幕录制权限
    public static func hasScreenCapturePermission() -> Bool {
        CGPreflightScreenCaptureAccess()
    }

    /// 触发系统原生的屏幕录制权限请求弹窗
    @discardableResult
    public static func requestScreenCapturePermission() -> Bool {
        CGRequestScreenCaptureAccess()
    }

    /// 当权限被拒绝时弹出中文引导提示，并可一键跳转到系统设置
    @MainActor
    public static func showPermissionDeniedAlert() {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "需要「屏幕录制」权限才能截图"
        alert.informativeText = "请在「系统设置 → 隐私与安全性 → 屏幕与系统音频录制」中勾选允许 Kacha，授权后重新触发截图即可。"
        alert.alertStyle = .warning
        alert.addButton(withTitle: "打开系统设置")
        alert.addButton(withTitle: "稍后")

        let response = alert.runModal()
        if response == .alertFirstButtonReturn {
            openScreenCaptureSettings()
        }
    }

    public static func openScreenCaptureSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }
}
