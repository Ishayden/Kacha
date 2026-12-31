import AppKit
import CoreGraphics
import Foundation
import UniformTypeIdentifiers

public enum ImageExporter {
    /// 将冻结底图选区、马赛克层与矢量标注按物理像素分辨率无损离屏合成
    public static func renderCompositeImage(
        snapshot: ScreenSnapshot,
        selectionRect: CGRect,
        annotations: [AnnotationItem],
        pixellatedImage: CGImage?,
        roundCorners: Bool,
        cornerRadiusPoints: CGFloat = 11.0
    ) -> CGImage? {
        let imagePixelSize = CGSize(width: snapshot.cgImage.width, height: snapshot.cgImage.height)
        let pixelCrop = CoordinateConverter.localFlippedToPixelCropRect(
            selectionRect,
            viewSize: snapshot.screenFrame.size,
            imagePixelSize: imagePixelSize
        )

        let outWidth = Int(pixelCrop.width.rounded())
        let outHeight = Int(pixelCrop.height.rounded())
        guard outWidth > 0, outHeight > 0,
              selectionRect.width > 0, selectionRect.height > 0 else {
            return nil
        }

        let colorSpace = snapshot.cgImage.colorSpace
            ?? CGColorSpace(name: CGColorSpace.sRGB)
            ?? CGColorSpaceCreateDeviceRGB()

        guard let ctx = CGContext(
            data: nil,
            width: outWidth,
            height: outHeight,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }

        ctx.interpolationQuality = .high

        // 变换到 Flipped 逻辑点空间（左上角 (0,0)，Y 向下，自动映射到物理像素网格）
        let scaleX = CGFloat(outWidth) / selectionRect.width
        let scaleY = CGFloat(outHeight) / selectionRect.height
        ctx.translateBy(x: 0, y: CGFloat(outHeight))
        ctx.scaleBy(x: scaleX, y: -scaleY)

        if roundCorners {
            let localClip = CGRect(origin: .zero, size: selectionRect.size)
            let radius = min(cornerRadiusPoints, min(localClip.width, localClip.height) / 2)
            let roundedPath = CGPath(
                roundedRect: localClip,
                cornerWidth: radius,
                cornerHeight: radius,
                transform: nil
            )
            ctx.addPath(roundedPath)
            ctx.clip()
        }

        // 平移使 selectionRect.origin 对齐导出画布左上角
        ctx.translateBy(x: -selectionRect.minX, y: -selectionRect.minY)

        // 1. 绘制原图底图
        let fullCanvasRect = CGRect(origin: .zero, size: snapshot.screenFrame.size)
        ctx.drawImageInFlippedContext(snapshot.cgImage, in: fullCanvasRect)

        // 2. 绘制马赛克与全部矢量标注
        AnnotationRenderer.renderAll(
            items: annotations,
            activeDraft: nil,
            selectedItemID: nil,
            in: ctx,
            clipRect: selectionRect,
            canvasSize: snapshot.screenFrame.size,
            pixellatedImage: pixellatedImage
        )

        return ctx.makeImage()
    }

    /// 编码为带 Retina DPI 逻辑尺寸元数据的 PNG 数据（确保粘贴与预览保持 1:1 物理清晰度与逻辑大小）
    public static func encodePNGData(cgImage: CGImage, logicalSize: CGSize) -> Data? {
        let rep = NSBitmapImageRep(cgImage: cgImage)
        rep.size = logicalSize
        return rep.representation(using: .png, properties: [:])
    }

    /// 将合成图像写入 macOS 系统剪贴板（同时提供 PNG 与 TIFF/NSImage 双表示以兼容所有聊天与文档软件）
    @discardableResult
    public static func copyToPasteboard(cgImage: CGImage, logicalSize: CGSize) -> Bool {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()

        if let pngData = encodePNGData(cgImage: cgImage, logicalSize: logicalSize) {
            let item = NSPasteboardItem()
            item.setData(pngData, forType: .png)
            let nsImage = NSImage(cgImage: cgImage, size: logicalSize)
            if let tiffData = nsImage.tiffRepresentation {
                item.setData(tiffData, forType: .tiff)
            }
            return pasteboard.writeObjects([item])
        } else {
            let nsImage = NSImage(cgImage: cgImage, size: logicalSize)
            return pasteboard.writeObjects([nsImage])
        }
    }

    /// 生成带时间戳的默认截图文件名
    public static func defaultFileName(date: Date = Date()) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd_HH.mm.ss"
        return "Kacha_\(formatter.string(from: date)).png"
    }

    /// 弹出保存面板保存高清 PNG 文件
    @MainActor
    @discardableResult
    public static func promptAndSavePNG(
        cgImage: CGImage,
        logicalSize: CGSize,
        settings: AppSettings = .shared
    ) -> URL? {
        guard let pngData = encodePNGData(cgImage: cgImage, logicalSize: logicalSize) else {
            return nil
        }

        NSApp.activate(ignoringOtherApps: true)
        let savePanel = NSSavePanel()
        savePanel.title = "保存截图"
        savePanel.allowedContentTypes = [.png]
        savePanel.canCreateDirectories = true
        savePanel.nameFieldStringValue = defaultFileName()

        let defaultDir = URL(fileURLWithPath: settings.saveDirectoryPath, isDirectory: true)
        if FileManager.default.fileExists(atPath: defaultDir.path) {
            savePanel.directoryURL = defaultDir
        }

        guard savePanel.runModal() == .OK, let targetURL = savePanel.url else {
            return nil
        }

        do {
            try pngData.write(to: targetURL, options: .atomic)
            settings.saveDirectoryPath = targetURL.deletingLastPathComponent().path
            return targetURL
        } catch {
            let alert = NSAlert(error: error)
            alert.runModal()
            return nil
        }
    }

    /// 播放 macOS 原生截图快门声（若开启）
    public static func playShutterSoundIfEnabled(settings: AppSettings = .shared) {
        guard settings.playSound else { return }
        let systemGrabPath = "/System/Library/Components/CoreAudio.component/Contents/SharedSupport/SystemSounds/system/Grab.aif"
        if FileManager.default.fileExists(atPath: systemGrabPath),
           let grabSound = NSSound(contentsOfFile: systemGrabPath, byReference: true) {
            grabSound.play()
        } else {
            NSSound(named: NSSound.Name("Tink"))?.play()
        }
    }
}
