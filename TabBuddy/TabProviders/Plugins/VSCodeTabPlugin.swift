// TabBuddy/TabProviders/Plugins/VSCodeTabPlugin.swift
import AppKit

struct VSCodeTabPlugin: TabProviderPlugin {
    let bundleIdentifier = "com.microsoft.VSCode"
    let displayName = "Visual Studio Code"

    func fetchTabs(for window: WindowInfo) async throws -> [TabInfo] {
        let pid = window.processID
        let app = AXUIElementCreateApplication(pid)
        var windowsRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &windowsRef) == .success,
              let windows = windowsRef as? [AXUIElement] else { return [] }

        var tabs: [TabInfo] = []
        for (winIndex, win) in windows.enumerated() {
            var tabsRef: CFTypeRef?
            guard AXUIElementCopyAttributeValue(win, kAXTabsAttribute as CFString, &tabsRef) == .success,
                  let axTabs = tabsRef as? [AXUIElement] else { continue }
            for (i, axTab) in axTabs.enumerated() {
                var titleRef: CFTypeRef?
                guard AXUIElementCopyAttributeValue(axTab, kAXTitleAttribute as CFString, &titleRef) == .success,
                      let title = titleRef as? String, !title.isEmpty else { continue }
                let skip: Set<String> = ["Explorer","Search","Source Control","Run and Debug",
                                         "Extensions","Testing","Problems","Output","Debug Console"]
                guard !skip.contains(title) else { continue }
                var selectedRef: CFTypeRef?
                let isActive = AXUIElementCopyAttributeValue(axTab, kAXSelectedAttribute as CFString, &selectedRef) == .success
                    && (selectedRef as? Bool) == true
                tabs.append(TabInfo(id: "vscode-\(winIndex)-\(i)", title: title, url: nil,
                                    index: i, isActive: isActive, axElement: axTab, spaceId: nil))
            }
        }
        return tabs
    }
}
