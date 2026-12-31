import AppKit
import Carbon.HIToolbox
import SwiftUI

public struct PreferencesView: View {
    @ObservedObject private var settings: AppSettings
    @State private var isRecordingHotKey = false
    @State private var hasPermission = PermissionManager.hasScreenCapturePermission()
    @State private var keyMonitor: Any?

    public init(settings: AppSettings = .shared) {
        self.settings = settings
    }

    public var body: some View {
        Form {
            Section("快捷键") {
                HStack {
                    Text("触发截图快捷键")
                    Spacer()
                    Button {
                        toggleHotKeyRecording()
                    } label: {
                        Text(isRecordingHotKey ? "请按下组合键 (Esc 取消)…" : settings.captureHotKey.displayString)
                            .font(.system(size: 13, weight: .semibold, design: .monospaced))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(isRecordingHotKey ? .orange : .accentColor)

                    if settings.captureHotKey != .defaultCapture {
                        Button("恢复默认") {
                            stopRecording()
                            settings.captureHotKey = .defaultCapture
                        }
                    }
                }

                Text("截图界面内快捷键：Enter / ⌘C 完成复制 · ⌘S 保存 PNG · ⌘Z 撤销 · C 复制像素 HEX 色值 · Esc 取消")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("捕捉与导出") {
                Toggle("单击捕捉窗口时自动应用 macOS 圆角裁剪", isOn: $settings.windowRoundedCorners)
                Toggle("保存 PNG 文件时同步复制到剪贴板", isOn: $settings.autoCopyOnSave)
                Toggle("完成截图时播放快门提示音", isOn: $settings.playSound)

                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("默认保存目录")
                        Text(settings.saveDirectoryPath)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    Spacer()
                    Button("更改…") {
                        chooseSaveDirectory()
                    }
                }
            }

            Section("系统权限") {
                HStack {
                    Image(systemName: hasPermission ? "checkmark.shield.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(hasPermission ? .green : .orange)
                    Text(hasPermission ? "屏幕录制权限已授权" : "尚未授予屏幕录制权限")
                    Spacer()
                    Button(hasPermission ? "刷新状态" : "打开系统设置") {
                        if !hasPermission {
                            PermissionManager.requestScreenCapturePermission()
                            PermissionManager.openScreenCaptureSettings()
                        }
                        hasPermission = PermissionManager.hasScreenCapturePermission()
                    }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 480, height: 390)
        .onAppear {
            hasPermission = PermissionManager.hasScreenCapturePermission()
        }
        .onDisappear {
            stopRecording()
        }
    }

    private func toggleHotKeyRecording() {
        if isRecordingHotKey {
            stopRecording()
        } else {
            isRecordingHotKey = true
            keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
                if event.keyCode == 53 { // Esc
                    stopRecording()
                    return nil
                }
                let flags = event.modifierFlags.intersection([.command, .shift, .option, .control])
                guard !flags.isEmpty else {
                    NSSound.beep()
                    return nil
                }
                let mods = HotKeyCombo.carbonModifiers(from: flags)
                settings.captureHotKey = HotKeyCombo(keyCode: UInt32(event.keyCode), carbonModifiers: mods)
                stopRecording()
                return nil
            }
        }
    }

    private func stopRecording() {
        isRecordingHotKey = false
        if let monitor = keyMonitor {
            NSEvent.removeMonitor(monitor)
            keyMonitor = nil
        }
    }

    private func chooseSaveDirectory() {
        let panel = NSOpenPanel()
        panel.title = "选择截图默认保存目录"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = URL(fileURLWithPath: settings.saveDirectoryPath, isDirectory: true)
        if panel.runModal() == .OK, let url = panel.url {
            settings.saveDirectoryPath = url.path
        }
    }
}

@MainActor
public final class PreferencesWindowController {
    private var window: NSWindow?

    public init() {}

    public func showWindow() {
        if let existing = window {
            NSApp.activate(ignoringOtherApps: true)
            existing.makeKeyAndOrderFront(nil)
            return
        }

        let hosting = NSHostingController(rootView: PreferencesView())
        let win = NSWindow(contentViewController: hosting)
        win.title = "Kacha 偏好设置"
        win.styleMask = [.titled, .closable, .miniaturizable]
        win.isReleasedWhenClosed = false
        win.center()

        self.window = win
        NSApp.activate(ignoringOtherApps: true)
        win.makeKeyAndOrderFront(nil)
    }
}
