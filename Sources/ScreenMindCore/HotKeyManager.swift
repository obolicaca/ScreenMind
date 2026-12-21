import Carbon
import Foundation

/// Native macOS global hotkey center backed by Carbon RegisterEventHotKey.
/// Works system-wide without requiring Accessibility permissions.
@MainActor
public final class HotKeyManager {
    private nonisolated(unsafe) var hotKeyRefs: [UInt32: EventHotKeyRef] = [:]
    private var idToAction: [UInt32: HotkeyAction] = [:]
    private var activeCombos: [HotkeyAction: KeyCombo] = [:]
    private var isSuspended: Bool = false
    private nonisolated(unsafe) var eventHandlerRef: EventHandlerRef?
    private var onTrigger: (@MainActor (HotkeyAction) -> Void)?

    private static let signature: OSType = 0x534D4E44 // 'SMND'

    public init() {}

    deinit {
        for (_, ref) in hotKeyRefs {
            UnregisterEventHotKey(ref)
        }
        if let handler = eventHandlerRef {
            RemoveEventHandler(handler)
        }
    }

    public func registerDefaults(
        handler: @escaping @MainActor (HotkeyAction) -> Void
    ) {
        let defaults = Dictionary(uniqueKeysWithValues: HotkeyAction.allCases.map { ($0, $0.defaultKeyCombo) })
        register(combos: defaults, handler: handler)
    }

    public func register(
        combos: [HotkeyAction: KeyCombo],
        handler: @escaping @MainActor (HotkeyAction) -> Void
    ) {
        self.onTrigger = handler
        self.activeCombos = combos
        installEventHandlerIfNeeded()
        if !isSuspended {
            applyActiveCombos()
        }
    }

    public func updateCombos(_ combos: [HotkeyAction: KeyCombo]) {
        self.activeCombos = combos
        installEventHandlerIfNeeded()
        if !isSuspended {
            applyActiveCombos()
        }
    }

    /// Temporarily suspends Carbon hotkeys while the user is recording a new shortcut
    /// so pressing an existing ScreenMind combo is captured instead of triggering the action.
    public func setSuspended(_ suspended: Bool) {
        guard isSuspended != suspended else { return }
        isSuspended = suspended
        if suspended {
            unregisterAll()
        } else {
            applyActiveCombos()
        }
    }

    private func applyActiveCombos() {
        unregisterAll()
        for (index, action) in HotkeyAction.allCases.enumerated() {
            let id = UInt32(index + 1)
            let combo = activeCombos[action] ?? action.defaultKeyCombo
            register(action: action, combo: combo, id: id)
        }
    }

    public func unregisterAll() {
        for (_, ref) in hotKeyRefs {
            UnregisterEventHotKey(ref)
        }
        hotKeyRefs.removeAll()
        idToAction.removeAll()
    }

    /// Unregisters all hotkeys and removes the Carbon application event handler so no unretained pointer remains registered.
    public func teardown() {
        unregisterAll()
        if let handler = eventHandlerRef {
            RemoveEventHandler(handler)
            eventHandlerRef = nil
        }
        onTrigger = nil
    }

    private func register(action: HotkeyAction, combo: KeyCombo, id: UInt32) {
        var hotKeyRef: EventHotKeyRef?
        let hotKeyID = EventHotKeyID(signature: Self.signature, id: id)
        let status = RegisterEventHotKey(
            combo.keyCode,
            combo.carbonModifiers,
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &hotKeyRef
        )
        if status == noErr, let hotKeyRef {
            hotKeyRefs[id] = hotKeyRef
            idToAction[id] = action
        } else {
            NSLog("[ScreenMind][HotKey] Failed to register %@ (%@): OSStatus=%d", action.rawValue, combo.displayString, status)
        }
    }

    private func installEventHandlerIfNeeded() {
        guard eventHandlerRef == nil else { return }

        var eventSpec = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )

        let userData = Unmanaged.passUnretained(self).toOpaque()
        let callback: EventHandlerUPP = { _, eventRef, userData in
            guard let eventRef, let userData else { return noErr }
            var hotKeyID = EventHotKeyID()
            let status = GetEventParameter(
                eventRef,
                EventParamName(kEventParamDirectObject),
                EventParamType(typeEventHotKeyID),
                nil,
                MemoryLayout<EventHotKeyID>.size,
                nil,
                &hotKeyID
            )
            guard status == noErr, hotKeyID.signature == HotKeyManager.signature else {
                return noErr
            }
            let manager = Unmanaged<HotKeyManager>.fromOpaque(userData).takeUnretainedValue()
            let id = hotKeyID.id
            Task { @MainActor in
                manager.dispatch(hotKeyID: id)
            }
            return noErr
        }

        InstallEventHandler(
            GetApplicationEventTarget(),
            callback,
            1,
            &eventSpec,
            userData,
            &eventHandlerRef
        )
    }

    private func dispatch(hotKeyID: UInt32) {
        guard let action = idToAction[hotKeyID] else { return }
        onTrigger?(action)
    }
}
