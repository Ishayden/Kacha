import AppKit
import CoreGraphics
import Foundation

/// 统筹多显示器截图会话生命周期、焦点切换与导出闭环
@MainActor
public final class CaptureCoordinator: CaptureCanvasViewDelegate {
    private let engine = CaptureEngine()
    private let settings: AppSettings
    private var activePanels: [CaptureOverlayPanel] = []
    private var activeCanvases: [CaptureCanvasView] = []
    public private(set) var isCapturing: Bool = false

    public init(settings: AppSettings = .shared) {
        self.settings = settings
    }

    public func startCaptureSession() {
        guard !isCapturing else {
            activePanels.first?.makeKeyAndOrderFront(nil)
            return
        }

        isCapturing = true
        Task { @MainActor in
            do {
                let snapshots = try await engine.captureAllScreens()
                presentOverlays(for: snapshots)
            } catch CaptureError.permissionDenied {
                isCapturing = false
                PermissionManager.requestScreenCapturePermission()
                PermissionManager.showPermissionDeniedAlert()
            } catch {
                isCapturing = false
                let alert = NSAlert()
                alert.messageText = "无法启动截图"
                alert.informativeText = error.localizedDescription
                alert.runModal()
            }
        }
    }

    private func presentOverlays(for snapshots: [ScreenSnapshot]) {
        closeAllOverlays()

        let mouseGlobalLocation = NSEvent.mouseLocation
        var targetKeyPanel: CaptureOverlayPanel?

        for snapshot in snapshots {
            let panel = CaptureOverlayPanel(snapshot: snapshot)
            let canvas = CaptureCanvasView(snapshot: snapshot)
            canvas.delegate = self
            panel.contentView = canvas

            activePanels.append(panel)
            activeCanvases.append(canvas)

            if snapshot.screenFrame.contains(mouseGlobalLocation) {
                targetKeyPanel = panel
            }
        }

        NSApp.activate(ignoringOtherApps: true)
        for panel in activePanels {
            panel.orderFrontRegardless()
        }

        let keyPanel = targetKeyPanel ?? activePanels.first
        keyPanel?.makeKeyAndOrderFront(nil)
        if let canvas = keyPanel?.contentView as? CaptureCanvasView {
            keyPanel?.makeFirstResponder(canvas)
        }
        NSCursor.crosshair.set()
    }

    public func endCaptureSession() {
        guard isCapturing || !activePanels.isEmpty else { return }
        NSCursor.arrow.set()
        closeAllOverlays()
        isCapturing = false
    }

    private func closeAllOverlays() {
        for panel in activePanels {
            panel.orderOut(nil)
            panel.close()
        }
        activePanels.removeAll()
        activeCanvases.removeAll()
    }

    // MARK: - CaptureCanvasViewDelegate

    public func canvasDidActivate(_ canvas: CaptureCanvasView) {
        if let panel = canvas.window as? CaptureOverlayPanel, !panel.isKeyWindow {
            panel.makeKey()
            panel.makeFirstResponder(canvas)
        }
        for other in activeCanvases where other !== canvas {
            other.clearHoverState()
        }
    }

    public func canvasDidBeginSelection(_ canvas: CaptureCanvasView) {
        for other in activeCanvases where other !== canvas {
            other.clearSelectionFromOtherScreen()
        }
    }

    public func canvasRequestCopyAndFinish(
        _ canvas: CaptureCanvasView,
        selectionRect: CGRect,
        annotations: [AnnotationItem],
        pixellatedImage: CGImage?,
        roundCorners: Bool
    ) {
        let snapshot = canvas.snapshot
        endCaptureSession()

        guard let composite = ImageExporter.renderCompositeImage(
            snapshot: snapshot,
            selectionRect: selectionRect,
            annotations: annotations,
            pixellatedImage: pixellatedImage,
            roundCorners: roundCorners
        ) else {
            return
        }

        ImageExporter.copyToPasteboard(cgImage: composite, logicalSize: selectionRect.size)
        ImageExporter.playShutterSoundIfEnabled(settings: settings)
    }

    public func canvasRequestSave(
        _ canvas: CaptureCanvasView,
        selectionRect: CGRect,
        annotations: [AnnotationItem],
        pixellatedImage: CGImage?,
        roundCorners: Bool
    ) {
        let snapshot = canvas.snapshot
        endCaptureSession()

        guard let composite = ImageExporter.renderCompositeImage(
            snapshot: snapshot,
            selectionRect: selectionRect,
            annotations: annotations,
            pixellatedImage: pixellatedImage,
            roundCorners: roundCorners
        ) else {
            return
        }

        if settings.autoCopyOnSave {
            ImageExporter.copyToPasteboard(cgImage: composite, logicalSize: selectionRect.size)
        }
        if ImageExporter.promptAndSavePNG(cgImage: composite, logicalSize: selectionRect.size, settings: settings) != nil {
            ImageExporter.playShutterSoundIfEnabled(settings: settings)
        }
    }

    public func canvasRequestCancel(_ canvas: CaptureCanvasView) {
        endCaptureSession()
    }

    public func canvasDidCopyColorHex(_ canvas: CaptureCanvasView, hex: String) {
        endCaptureSession()
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(hex, forType: .string)
        ImageExporter.playShutterSoundIfEnabled(settings: settings)
    }
}
