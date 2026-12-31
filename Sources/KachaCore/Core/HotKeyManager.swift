import AppKit
import Carbon.HIToolbox
import Foundation

private func carbonHotKeyHandler(
    nextHandler: EventHandlerCallRef?,
    event: EventRef?,
    userData: UnsafeMutableRawPointer?
) -> OSStatus {
    guard let userData = userData, let event = event else {
        return OSStatus(eventNotHandledErr)
    }

    var hotKeyID = EventHotKeyID()
    let status = GetEventParameter(
        event,
        EventParamName(kEventParamDirectObject),
        EventParamType(typeEventHotKeyID),
        nil,
        MemoryLayout<EventHotKeyID>.size,
        nil,
        &hotKeyID
    )

    if status == noErr && hotKeyID.signature == HotKeyManager.signature {
        let manager = Unmanaged<HotKeyManager>.fromOpaque(userData).takeUnretainedValue()
        DispatchQueue.main.async {
            manager.handleHotKey(id: hotKeyID.id)
        }
        return noErr
    }

    return OSStatus(eventNotHandledErr)
}

public final class HotKeyManager {
    fileprivate static let signature: OSType = 0x4B43_4841 // "KCHA"

    private var eventHandlerRef: EventHandlerRef?
    private var captureHotKeyRef: EventHotKeyRef?

    public var onCaptureTriggered: (() -> Void)?

    public init() {
        installHandlerIfNeeded()
    }

    deinit {
        unregisterCaptureHotKey()
        if let handler = eventHandlerRef {
            RemoveEventHandler(handler)
        }
    }

    private func installHandlerIfNeeded() {
        guard eventHandlerRef == nil else { return }
        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(
            GetApplicationEventTarget(),
            carbonHotKeyHandler,
            1,
            &eventType,
            selfPtr,
            &eventHandlerRef
        )
    }

    @discardableResult
    public func registerCaptureHotKey(_ combo: HotKeyCombo) -> Bool {
        unregisterCaptureHotKey()
        let hotKeyID = EventHotKeyID(signature: Self.signature, id: 1)
        let status = RegisterEventHotKey(
            combo.keyCode,
            combo.carbonModifiers,
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &captureHotKeyRef
        )
        return status == noErr
    }

    public func unregisterCaptureHotKey() {
        if let ref = captureHotKeyRef {
            UnregisterEventHotKey(ref)
            captureHotKeyRef = nil
        }
    }

    fileprivate func handleHotKey(id: UInt32) {
        if id == 1 {
            onCaptureTriggered?()
        }
    }
}
