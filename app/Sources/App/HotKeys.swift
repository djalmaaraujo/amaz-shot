import Carbon.HIToolbox
import Foundation

final class HotKeyCenter {
    static let shared = HotKeyCenter()

    var onTrigger: ((CaptureAction) -> Void)?

    private var refs: [EventHotKeyRef] = []
    private var handlerInstalled = false
    private var suspended = false
    private var current: [CaptureAction: KeyCombo] = [:]
    private let signature: OSType = 0x414D_5A53

    @discardableResult
    func apply(_ shortcuts: [CaptureAction: KeyCombo]) -> [CaptureAction] {
        installHandlerIfNeeded()
        current = shortcuts
        unregisterAll()
        guard !suspended else { return [] }
        var failed: [CaptureAction] = []
        for action in CaptureAction.allCases {
            guard let combo = shortcuts[action] else { continue }
            var ref: EventHotKeyRef?
            let id = EventHotKeyID(signature: signature, id: action.hotKeyID)
            let status = RegisterEventHotKey(combo.keyCode, combo.modifiers, id, GetApplicationEventTarget(), 0, &ref)
            if status == noErr, let ref { refs.append(ref) } else { failed.append(action) }
        }
        return failed
    }

    func suspend() {
        suspended = true
        unregisterAll()
    }

    func resume() {
        suspended = false
        apply(current)
    }

    private func unregisterAll() {
        refs.forEach { UnregisterEventHotKey($0) }
        refs.removeAll()
    }

    fileprivate func fire(_ id: UInt32) {
        guard let action = CaptureAction.forHotKeyID(id) else { return }
        DispatchQueue.main.async { self.onTrigger?(action) }
    }

    private func installHandlerIfNeeded() {
        guard !handlerInstalled else { return }
        handlerInstalled = true
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ -> OSStatus in
            var hotKeyID = EventHotKeyID()
            let status = GetEventParameter(
                event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                nil, MemoryLayout<EventHotKeyID>.size, nil, &hotKeyID
            )
            if status == noErr { HotKeyCenter.shared.fire(hotKeyID.id) }
            return noErr
        }, 1, &spec, nil, nil)
    }
}
