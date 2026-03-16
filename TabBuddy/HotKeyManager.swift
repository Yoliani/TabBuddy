//
//  HotKeyManager.swift
//  TabBuddy
//
//  Created by Edgardo Yoliani on 1/03/26.
//

import AppKit
import Carbon

class HotKeyManager {
    static let shared = HotKeyManager()
    
    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    
    private init() {}
    
    func updateTap() {
        // Restart tap to pick up new settings if needed
        stop()
        start()
    }
    
    func start() {
        guard eventTap == nil else { return }
        
        // Interest in KeyDown and FlagsChanged
        let eventMask = (1 << CGEventType.keyDown.rawValue) | (1 << CGEventType.flagsChanged.rawValue)
        
        // Create the tap
        // kCGHIDEventTap places it at the HID level (hardware input), before system handles it.
        // .headInsert inserts it at the beginning of the list.
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: CGEventMask(eventMask),
            callback: { (proxy, type, event, refcon) -> Unmanaged<CGEvent>? in
                return HotKeyManager.shared.handle(proxy: proxy, type: type, event: event)
            },
            userInfo: nil
        ) else {
            print("Failed to create event tap. Check accessibility permissions.")
            return
        }
        
        eventTap = tap
        runLoopSource = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetCurrent(), runLoopSource, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        print("Event tap started")
    }
    
    func stop() {
        if let runLoopSource = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetCurrent(), runLoopSource, .commonModes)
            self.runLoopSource = nil
        }
        if let eventTap = eventTap {
            CGEvent.tapEnable(tap: eventTap, enable: false)
            self.eventTap = nil
        }
    }
    
    private func handle(proxy: CGEventTapProxy, type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        // macOS disables the tap after long idle periods. Re-enable it immediately
        // so the very next keypress is caught without a missed trigger.
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap = eventTap { CGEvent.tapEnable(tap: tap, enable: true) }
            return nil
        }

        let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
        let flags = event.flags

        // Resolve trigger key and modifiers from settings
        let useCommand = WindowManager.shared.useCommandTab
        let triggerKeyCode: Int64
        let triggerModifierMask: UInt64

        if useCommand {
            triggerKeyCode = 48 // Tab
            triggerModifierMask = CGEventFlags.maskCommand.rawValue
        } else {
            triggerKeyCode = Int64(WindowManager.shared.customShortcutKeyCode)
            triggerModifierMask = UInt64(WindowManager.shared.customShortcutModifiers)
        }

        let isTriggerModifierSet = triggerModifierMask == 0
            || (flags.rawValue & triggerModifierMask == triggerModifierMask)

        // Handle KeyDown
        if type == .keyDown {
            if keyCode == triggerKeyCode && isTriggerModifierSet {
                DispatchQueue.main.async {
                    if !WindowManager.shared.isVisible {
                        WindowManager.shared.toggleVisibility()
                    } else {
                        WindowManager.shared.selectNext()
                    }
                }
                return nil
            }

            if keyCode == 53 && WindowManager.shared.isVisible { // Escape
                DispatchQueue.main.async { WindowManager.shared.toggleVisibility() }
                return nil
            }

            if keyCode == 36 && WindowManager.shared.isVisible && isTriggerModifierSet { // Enter
                DispatchQueue.main.async { WindowManager.shared.tabCount = 0 }
                return nil
            }
        }

        // Handle FlagsChanged — detect trigger modifier release to auto-switch
        if type == .flagsChanged && WindowManager.shared.isVisible {
            let triggerModsGone = triggerModifierMask != 0
                && (flags.rawValue & triggerModifierMask == 0)

            if triggerModsGone {
                // Check if the key that just changed is the trigger modifier key
                let isTriggerModKey: Bool
                if triggerModifierMask & CGEventFlags.maskCommand.rawValue != 0 {
                    isTriggerModKey = (keyCode == 55 || keyCode == 54)     // ⌘ L/R
                } else if triggerModifierMask & CGEventFlags.maskAlternate.rawValue != 0 {
                    isTriggerModKey = (keyCode == 58 || keyCode == 61)     // ⌥ L/R
                } else if triggerModifierMask & CGEventFlags.maskControl.rawValue != 0 {
                    isTriggerModKey = (keyCode == 59 || keyCode == 60 || keyCode == 62)
                } else {
                    isTriggerModKey = false
                }

                if isTriggerModKey {
                    DispatchQueue.main.async {
                        // Only auto-switch if the user cycled (tabCount > 1);
                        // a single press opens the panel for search and stays open.
                        if WindowManager.shared.tabCount > 1 {
                            if let selectedId = WindowManager.shared.selection,
                               let window = WindowManager.shared.windows.first(where: { $0.id == selectedId }) {
                                WindowManager.shared.activateWindow(window)
                            } else {
                                WindowManager.shared.toggleVisibility()
                            }
                        }
                        WindowManager.shared.tabCount = 0
                    }
                }
            }
        }

        return Unmanaged.passUnretained(event)
    }
}
