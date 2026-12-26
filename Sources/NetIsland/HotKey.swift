import AppKit
import Carbon.HIToolbox

/// Global ⌥⌘N: expands or collapses the card. Carbon RegisterEventHotKey —
/// no permission needed. The callback is a C function pointer (it must not
/// capture context), so it hops to the main actor through a Task.
@MainActor
enum HotKey {
    private static var eventHandler: EventHandlerRef?
    private static var hotKeyRef: EventHotKeyRef?
    /// 'NETS' as a FourCharCode.
    private static let signature: OSType = OSType(0x4E455453)
    /// Hot-key ID for the trampoline (internal: read from the C callback).
    nonisolated static let hotKeyID: UInt32 = 1

    static var registered = false

    static func register() {
        guard eventHandler == nil else { return }
        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard),
                                      eventKind: UInt32(kEventHotKeyPressed))
        let installStatus = InstallEventHandler(GetApplicationEventTarget(),
                                                hotKeyCallback, 1, &eventType, nil, &eventHandler)
        guard installStatus == noErr else {
            print("HOTKEY InstallEventHandler failed: \(installStatus)")
            return
        }
        let id = EventHotKeyID(signature: signature, id: hotKeyID)
        let keyStatus = RegisterEventHotKey(UInt32(kVK_ANSI_N),
                                            UInt32(optionKey | cmdKey),
                                            id,
                                            GetApplicationEventTarget(),
                                            0,
                                            &hotKeyRef)
        guard keyStatus == noErr else {
            print("HOTKEY RegisterEventHotKey failed: \(keyStatus)")
            return
        }
        registered = true
    }

    static func toggle() {
        let model = IslandWindowController.shared.model
        guard model.displayMode.showsNSPanelFlanks || model.expanded else { return }
        model.toggleExpanded()
    }
}

/// C-callback trampoline: reads the hot-key ID and hops to the main actor.
nonisolated private func hotKeyCallback(_ handlerCall: EventHandlerCallRef?,
                            _ event: EventRef?,
                            _ userData: UnsafeMutableRawPointer?) -> OSStatus {
    guard let event else { return OSStatus(eventNotHandledErr) }
    var id = EventHotKeyID()
    let status = GetEventParameter(event, EventParamName(kEventParamDirectObject),
                                   EventParamType(typeEventHotKeyID), nil,
                                   MemoryLayout<EventHotKeyID>.size, nil, &id)
    guard status == noErr else { return status }
    guard id.id == HotKey.hotKeyID else { return OSStatus(eventNotHandledErr) }
    Task { @MainActor in HotKey.toggle() }
    return noErr
}
