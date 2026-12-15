import Carbon

/// Owned by the workspace, independent of the window and recording process.
@MainActor
final class DictationShortcut {
    private var key: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private let changed: (Bool) -> Void
    private var held = false
    private static let signature: OSType = 0x66736370 // fscp

    init(changed: @escaping (Bool) -> Void) {
        self.changed = changed
    }

    func register() -> String? {
        guard key == nil else { return nil }
        let target = GetApplicationEventTarget()
        var types = [kEventHotKeyPressed, kEventHotKeyReleased].map {
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32($0))
        }
        let status = InstallEventHandler(target, { _, event, context in
            guard let event, let context else { return OSStatus(eventNotHandledErr) }
            return MainActor.assumeIsolated {
                var id = EventHotKeyID()
                guard GetEventParameter(event, EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &id) == noErr,
                    id.signature == DictationShortcut.signature, id.id == 1 else { return OSStatus(eventNotHandledErr) }
                let owner = Unmanaged<DictationShortcut>.fromOpaque(context).takeUnretainedValue()
                let down = GetEventKind(event) == UInt32(kEventHotKeyPressed)
                if owner.held != down {
                    owner.held = down
                    owner.changed(down)
                }
                return noErr
            }
        }, 2, &types, Unmanaged.passUnretained(self).toOpaque(), &handler)
        guard status == noErr else { return nil }
        let id = EventHotKeyID(signature: Self.signature, id: 1)
        for (code, label) in [(kVK_Space, "Space"), (kVK_ANSI_D, "D"), (kVK_ANSI_Period, "Period")] {
            if RegisterEventHotKey(UInt32(code), UInt32(controlKey | shiftKey), id, target,
                OptionBits(kEventHotKeyExclusive), &key) == noErr {
                return "Control-Shift-\(label)"
            }
        }
        if let handler { RemoveEventHandler(handler) }
        handler = nil
        return nil
    }

    deinit {
        if let key { UnregisterEventHotKey(key) }
        if let handler { RemoveEventHandler(handler) }
    }
}
