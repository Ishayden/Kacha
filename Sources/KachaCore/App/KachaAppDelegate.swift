import AppKit
import Combine
import Foundation

@MainActor
public final class KachaAppDelegate: NSObject, NSApplicationDelegate {
    private let settings = AppSettings.shared
    private let hotKeyManager = HotKeyManager()
    private lazy var captureCoordinator = CaptureCoordinator(settings: settings)
    private lazy var preferencesController = PreferencesWindowController()
    private var statusBarController: StatusBarController?
    private var cancellables = Set<AnyCancellable>()

    public override init() {
        super.init()
    }

    public func applicationDidFinishLaunching(_ notification: Notification) {
        let statusBar = StatusBarController(settings: settings)
        statusBar.onStartCapture = { [weak self] in
            self?.triggerCapture()
        }
        statusBar.onOpenPreferences = { [weak self] in
            self?.openPreferences()
        }
        self.statusBarController = statusBar

        hotKeyManager.onCaptureTriggered = { [weak self] in
            Task { @MainActor in
                self?.triggerCapture()
            }
        }

        settings.$captureHotKey
            .receive(on: RunLoop.main)
            .sink { [weak self] combo in
                self?.hotKeyManager.registerCaptureHotKey(combo)
            }
            .store(in: &cancellables)
    }

    public func triggerCapture() {
        captureCoordinator.startCaptureSession()
    }

    public func openPreferences() {
        preferencesController.showWindow()
    }
}
