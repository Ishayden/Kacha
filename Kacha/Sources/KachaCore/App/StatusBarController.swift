import AppKit
import Combine
import Foundation

@MainActor
public final class StatusBarController: NSObject {
    private let statusItem: NSStatusItem
    private let settings: AppSettings
    private var cancellables = Set<AnyCancellable>()

    private var captureMenuItem: NSMenuItem?

    public var onStartCapture: (() -> Void)?
    public var onOpenPreferences: (() -> Void)?

    public init(settings: AppSettings = .shared) {
        self.settings = settings
        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        super.init()
        configureButton()
        configureMenu()
        bindSettings()
    }

    private func configureButton() {
        guard let button = statusItem.button else { return }
        button.image = Self.makeKachaStatusIcon()
        button.toolTip = "Kacha 咔嚓截图 (\(settings.captureHotKey.displayString))"
    }

    /// 绘制极简圆角裁剪取景框 + 中心四芒棱镜焦点专属菜单栏矢量图标（isTemplate 自适应深浅色）
    public static func makeKachaStatusIcon() -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let image = NSImage(size: size, flipped: false) { _ in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            NSColor.black.setStroke()
            NSColor.black.setFill()

            let minV: CGFloat = 2.6
            let maxV: CGFloat = 15.4
            let arm: CGFloat = 4.0
            let r: CGFloat = 2.1

            let brackets = CGMutablePath()
            // 左上取景角
            brackets.move(to: CGPoint(x: minV, y: maxV - arm))
            brackets.addArc(tangent1End: CGPoint(x: minV, y: maxV), tangent2End: CGPoint(x: minV + arm, y: maxV), radius: r)
            brackets.addLine(to: CGPoint(x: minV + arm, y: maxV))

            // 右上取景角
            brackets.move(to: CGPoint(x: maxV - arm, y: maxV))
            brackets.addArc(tangent1End: CGPoint(x: maxV, y: maxV), tangent2End: CGPoint(x: maxV, y: maxV - arm), radius: r)
            brackets.addLine(to: CGPoint(x: maxV, y: maxV - arm))

            // 右下取景角
            brackets.move(to: CGPoint(x: maxV, y: minV + arm))
            brackets.addArc(tangent1End: CGPoint(x: maxV, y: minV), tangent2End: CGPoint(x: maxV - arm, y: minV), radius: r)
            brackets.addLine(to: CGPoint(x: maxV - arm, y: minV))

            // 左下取景角
            brackets.move(to: CGPoint(x: minV + arm, y: minV))
            brackets.addArc(tangent1End: CGPoint(x: minV, y: minV), tangent2End: CGPoint(x: minV, y: minV + arm), radius: r)
            brackets.addLine(to: CGPoint(x: minV, y: minV + arm))

            ctx.saveGState()
            ctx.addPath(brackets)
            ctx.setLineWidth(1.65)
            ctx.setLineCap(.round)
            ctx.setLineJoin(.round)
            ctx.strokePath()

            // 中心微缩四芒棱镜焦点
            let cx: CGFloat = 9.0
            let cy: CGFloat = 9.0
            let tip: CGFloat = 2.45
            let ctrl: CGFloat = 0.60
            let spark = CGMutablePath()
            spark.move(to: CGPoint(x: cx, y: cy + tip))
            spark.addQuadCurve(to: CGPoint(x: cx + tip, y: cy), control: CGPoint(x: cx + ctrl, y: cy + ctrl))
            spark.addQuadCurve(to: CGPoint(x: cx, y: cy - tip), control: CGPoint(x: cx + ctrl, y: cy - ctrl))
            spark.addQuadCurve(to: CGPoint(x: cx - tip, y: cy), control: CGPoint(x: cx - ctrl, y: cy - ctrl))
            spark.addQuadCurve(to: CGPoint(x: cx, y: cy + tip), control: CGPoint(x: cx - ctrl, y: cy + ctrl))
            spark.closeSubpath()
            ctx.addPath(spark)
            ctx.fillPath()
            ctx.restoreGState()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Kacha 截图"
        return image
    }

    private func configureMenu() {
        let menu = NSMenu()

        let captureItem = NSMenuItem(
            title: "开始截图",
            action: #selector(handleStartCapture),
            keyEquivalent: settings.captureHotKey.keyEquivalentString
        )
        captureItem.keyEquivalentModifierMask = settings.captureHotKey.appKitModifiers
        captureItem.target = self
        menu.addItem(captureItem)
        self.captureMenuItem = captureItem

        let delayedItem = NSMenuItem(
            title: "延时 3 秒截图（便于截取弹出菜单）",
            action: #selector(handleDelayedCapture),
            keyEquivalent: ""
        )
        delayedItem.target = self
        menu.addItem(delayedItem)

        menu.addItem(.separator())

        let openFolderItem = NSMenuItem(
            title: "打开截图保存目录",
            action: #selector(handleOpenSaveFolder),
            keyEquivalent: ""
        )
        openFolderItem.target = self
        menu.addItem(openFolderItem)

        let prefsItem = NSMenuItem(
            title: "偏好设置…",
            action: #selector(handleOpenPreferences),
            keyEquivalent: ","
        )
        prefsItem.keyEquivalentModifierMask = [.command]
        prefsItem.target = self
        menu.addItem(prefsItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(
            title: "退出 Kacha",
            action: #selector(handleQuit),
            keyEquivalent: "q"
        )
        quitItem.keyEquivalentModifierMask = [.command]
        quitItem.target = self
        menu.addItem(quitItem)

        statusItem.menu = menu
    }

    private func bindSettings() {
        settings.$captureHotKey
            .receive(on: RunLoop.main)
            .sink { [weak self] combo in
                guard let self = self else { return }
                self.captureMenuItem?.keyEquivalent = combo.keyEquivalentString
                self.captureMenuItem?.keyEquivalentModifierMask = combo.appKitModifiers
                self.statusItem.button?.toolTip = "Kacha 咔嚓截图 (\(combo.displayString))"
            }
            .store(in: &cancellables)
    }

    @objc private func handleStartCapture() {
        // 延迟一帧让顶部菜单完全收起后再截取干净屏幕
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in
            self?.onStartCapture?()
        }
    }

    @objc private func handleDelayedCapture() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) { [weak self] in
            self?.onStartCapture?()
        }
    }

    @objc private func handleOpenSaveFolder() {
        let url = URL(fileURLWithPath: settings.saveDirectoryPath, isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        NSWorkspace.shared.open(url)
    }

    @objc private func handleOpenPreferences() {
        onOpenPreferences?()
    }

    @objc private func handleQuit() {
        NSApp.terminate(nil)
    }
}
