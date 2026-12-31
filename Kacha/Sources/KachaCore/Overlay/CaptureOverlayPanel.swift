import AppKit
import Foundation

/// 覆盖单块显示器全屏（包括菜单栏、Dock 与全屏应用空间之上）的无边框冻结遮罩窗口
@MainActor
public final class CaptureOverlayPanel: NSPanel {
    public let snapshot: ScreenSnapshot

    public init(snapshot: ScreenSnapshot) {
        self.snapshot = snapshot
        super.init(
            contentRect: snapshot.screenFrame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        self.level = NSWindow.Level(rawValue: Int(CGShieldingWindowLevel()))
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        self.isOpaque = true
        self.hasShadow = false
        self.backgroundColor = .black
        self.acceptsMouseMovedEvents = true
        self.ignoresMouseEvents = false
        self.isReleasedWhenClosed = false
        self.hidesOnDeactivate = false
        self.setFrame(snapshot.screenFrame, display: false)
    }

    public override var canBecomeKey: Bool { true }
    public override var canBecomeMain: Bool { true }
}
