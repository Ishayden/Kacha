import AppKit
import KachaCore

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = KachaAppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    app.run()
}
