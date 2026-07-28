// HotkeyManager.swift
// IO-SHIM (excluded from the coverage gate): registers a global hotkey via Carbon
// and fires a callback on press. The Hotkey value (keycode + modifiers) and its
// display string are the pure, covered Hotkey type; this maps our modifiers to
// Carbon's mask and owns the event handler.

import AppKit
import Carbon.HIToolbox

final class HotkeyManager {
    var onPressed: (() -> Void)?
    private var hotKeyRef: EventHotKeyRef?
    private var eventHandler: EventHandlerRef?

    func register(_ hotkey: Hotkey) {
        unregister()
        installHandlerIfNeeded()
        let hotKeyID = EventHotKeyID(signature: OSType(0x4E_4F_44_5A), id: 1)  // 'NODZ'
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(
            hotkey.keyCode,
            hotkey.mask(command: UInt32(cmdKey), option: UInt32(optionKey), control: UInt32(controlKey), shift: UInt32(shiftKey)),
            hotKeyID,
            GetEventDispatcherTarget(),
            0,
            &ref
        )
        if status == noErr {
            hotKeyRef = ref
        }
    }

    func unregister() {
        if let hotKeyRef {
            UnregisterEventHotKey(hotKeyRef)
            self.hotKeyRef = nil
        }
    }

    private func installHandlerIfNeeded() {
        if eventHandler != nil {
            return
        }
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(
            GetEventDispatcherTarget(),
            { _, _, userData in
                guard let userData else { return noErr }
                let manager = Unmanaged<HotkeyManager>.fromOpaque(userData).takeUnretainedValue()
                manager.onPressed?()
                return noErr
            },
            1,
            &spec,
            selfPtr,
            &eventHandler
        )
    }

}
