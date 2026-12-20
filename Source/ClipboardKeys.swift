import AppKit
import Carbon

// Carbon hot keys let the passive panel respond without becoming the key window
// or requiring a second keyboard event tap. Only Option-4 is registered at rest.
final class ClipboardKeys {
    enum Key: UInt32, CaseIterable {
        case toggle, previous, next, confirm, keypadEnter, cancel, search, copy
        var binding: (Int, Int) {
            switch self {
            case .toggle: return (kVK_ANSI_4, optionKey)
            case .previous: return (kVK_UpArrow, 0)
            case .next: return (kVK_DownArrow, 0)
            case .confirm: return (kVK_Return, 0)
            case .keypadEnter: return (kVK_ANSI_KeypadEnter, 0)
            case .cancel: return (kVK_Escape, 0)
            case .search: return (kVK_ANSI_F, cmdKey)
            case .copy: return (kVK_Return, optionKey)
            }
        }
    }

    private static let signature: OSType = 0x57484342 // WHCB
    private var handler: EventHandlerRef?
    private var registered: [Key: EventHotKeyRef] = [:]
    var action: ((Key) -> Void)?
    var available: Bool { registered[.toggle] != nil }
    var hasNavigation: Bool { registered[.confirm] != nil && registered[.previous] != nil && registered[.next] != nil }

    func update(enabled: Bool, browsing: Bool) {
        if enabled, handler == nil {
            var types = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            InstallEventHandler(GetApplicationEventTarget(), { _, event, pointer in
                guard let event, let pointer else { return OSStatus(eventNotHandledErr) }
                var id = EventHotKeyID()
                guard GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                            nil, MemoryLayout<EventHotKeyID>.size, nil, &id) == noErr,
                      id.signature == ClipboardKeys.signature, let key = Key(rawValue: id.id)
                else { return OSStatus(eventNotHandledErr) }
                let owner = Unmanaged<ClipboardKeys>.fromOpaque(pointer).takeUnretainedValue()
                if owner.registered[key] != nil { owner.action?(key) }
                return noErr
            }, 1, &types, Unmanaged.passUnretained(self).toOpaque(), &handler)
        }
        for key in Key.allCases {
            let needed = enabled && handler != nil && (key == .toggle || browsing)
            if needed, registered[key] == nil {
                let (code, modifiers) = key.binding
                let id = EventHotKeyID(signature: Self.signature, id: key.rawValue)
                var reference: EventHotKeyRef?
                if RegisterEventHotKey(UInt32(code), UInt32(modifiers), id, GetApplicationEventTarget(), 0, &reference) == noErr {
                    registered[key] = reference
                }
            } else if !needed, let reference = registered.removeValue(forKey: key) {
                UnregisterEventHotKey(reference)
            }
        }
    }

    deinit {
        for ref in registered.values { UnregisterEventHotKey(ref) }
        if let handler { RemoveEventHandler(handler) }
    }
}
