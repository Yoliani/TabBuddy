// TabBuddy/TabProviders/Plugins/AXTabHelper.swift
import AppKit

/// Reads AXTabs from the first window of the given app PID.
/// Returns [] if AXTabs is unavailable — never throws.
/// Access: internal (visible to all plugin files in the same module).
func axTabTitles(pid: pid_t, prefix: String) -> [TabInfo] {
    let app = AXUIElementCreateApplication(pid)
    var windowsRef: CFTypeRef?
    guard AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &windowsRef) == .success,
          let windows = windowsRef as? [AXUIElement], let first = windows.first else { return [] }
    var tabsRef: CFTypeRef?
    guard AXUIElementCopyAttributeValue(first, kAXTabsAttribute as CFString, &tabsRef) == .success,
          let axTabs = tabsRef as? [AXUIElement] else { return [] }
    return axTabs.enumerated().compactMap { i, axTab in
        var titleRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(axTab, kAXTitleAttribute as CFString, &titleRef) == .success,
              let title = titleRef as? String, !title.isEmpty else { return nil }
        var selectedRef: CFTypeRef?
        let isActive = AXUIElementCopyAttributeValue(axTab, kAXSelectedAttribute as CFString, &selectedRef) == .success
            && (selectedRef as? Bool) == true
        return TabInfo(id: "\(prefix)-\(i)", title: title, url: nil,
                       index: i, isActive: isActive, axElement: axTab, spaceId: nil)
    }
}
