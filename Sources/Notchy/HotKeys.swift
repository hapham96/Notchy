import Carbon
import Foundation

/// Global shortcuts via Carbon RegisterEventHotKey (no Accessibility permission needed).
/// They are registered only while an approval card is showing, so ⌃⌥Y/N stay free otherwise.
final class HotKeys {
    static let shared = HotKeys()
    private var handlers: [UInt32: () -> Void] = [:]
    private var refs: [EventHotKeyRef] = []
    private var installed = false

    static let ctrlOpt = UInt32(controlKey | optionKey)

    func register(_ id: UInt32, keyCode: Int, handler: @escaping () -> Void) {
        installIfNeeded()
        var ref: EventHotKeyRef?
        let hkID = EventHotKeyID(signature: OSType(0x4E54_4348), id: id) // 'NTCH'
        if RegisterEventHotKey(UInt32(keyCode), Self.ctrlOpt, hkID, GetApplicationEventTarget(), 0, &ref) == noErr,
           let ref {
            refs.append(ref)
            handlers[id] = handler
        }
    }

    func unregisterAll() {
        refs.forEach { UnregisterEventHotKey($0) }
        refs.removeAll()
        handlers.removeAll()
    }

    var isRegistered: Bool { !refs.isEmpty }

    fileprivate func fire(_ id: UInt32) { handlers[id]?() }

    private func installIfNeeded() {
        guard !installed else { return }
        installed = true
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var hk = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                              nil, MemoryLayout<EventHotKeyID>.size, nil, &hk)
            DispatchQueue.main.async { HotKeys.shared.fire(hk.id) }
            return noErr
        }, 1, &spec, nil, nil)
    }
}
