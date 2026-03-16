// TabBuddy/TabProviders/Plugins/FirefoxTabPlugin.swift
//
// Handles Firefox, Firefox Developer Edition, and Zen Browser.
// Strategy: AX API only (no AppleScript support in Firefox).
import AppKit

struct FirefoxTabPlugin: TabProviderPlugin {
    let bundleIdentifier: String
    let displayName: String

    func fetchTabs(for window: WindowInfo) async throws -> [TabInfo] {
        return await withCheckedContinuation { cont in
            DispatchQueue.global(qos: .userInitiated).async {
                cont.resume(returning: fetchFirefoxTabsViaAX(window: window))
            }
        }
    }
}

private func fetchFirefoxTabsViaAX(window: WindowInfo) -> [TabInfo] {
    guard let axWindow = window.axWindow else {
        print("[FirefoxTabPlugin] No AX handle for \(window.appName)")
        return []
    }
    var bestTabs: [TabInfo] = []

    // Strategy 1: AXTabGroup / AXTabBar
    var allGroups: [(element: AXUIElement, depth: Int)] = []
    collectTabGroups(element: axWindow, groups: &allGroups, depth: 0)
    print("[FirefoxTabPlugin] \(window.appName): \(allGroups.count) AXTabGroup(s)")
    for (group, d) in allGroups {
        var candidate: [TabInfo] = []
        extractTabsFromGroup(element: group, tabs: &candidate, windowId: window.id, appName: window.appName)
        print("[FirefoxTabPlugin]   group depth=\(d): \(candidate.count) tabs")
        if candidate.count > bestTabs.count { bestTabs = candidate }
    }
    bestTabs = bestTabs.filter { !isZenFolderElement($0) }
    if !bestTabs.isEmpty { return bestTabs }

    // Strategy 2: AXToolbar
    var allToolbars: [(element: AXUIElement, depth: Int)] = []
    collectElements(element: axWindow, role: "AXToolbar", results: &allToolbars, depth: 0, maxDepth: 10)
    print("[FirefoxTabPlugin] \(window.appName): \(allToolbars.count) AXToolbar(s)")
    for (toolbar, d) in allToolbars {
        var candidate: [TabInfo] = []
        extractTabsFromGroup(element: toolbar, tabs: &candidate, windowId: window.id, appName: window.appName)
        if candidate.isEmpty {
            extractTabsRecursive(element: toolbar, tabs: &candidate,
                                 windowId: window.id, appName: window.appName, depth: 0, maxDepth: 3)
        }
        print("[FirefoxTabPlugin]   toolbar depth=\(d): \(candidate.count) tabs")
        if candidate.count > bestTabs.count { bestTabs = candidate }
    }
    bestTabs = bestTabs.filter { !isZenFolderElement($0) }
    if !bestTabs.isEmpty { return bestTabs }

    // Strategy 3: AXList
    var allLists: [(element: AXUIElement, depth: Int)] = []
    collectElements(element: axWindow, role: "AXList", results: &allLists, depth: 0, maxDepth: 10)
    for (list, d) in allLists {
        var candidate: [TabInfo] = []
        extractTabsRecursive(element: list, tabs: &candidate,
                             windowId: window.id, appName: window.appName, depth: 0, maxDepth: 3)
        print("[FirefoxTabPlugin]   list depth=\(d): \(candidate.count) tabs")
        if candidate.count > bestTabs.count { bestTabs = candidate }
    }
    if !bestTabs.isEmpty { return bestTabs }

    // Strategy 4: Brute-force
    print("[FirefoxTabPlugin] \(window.appName): brute-force scan")
    var brute: [TabInfo] = []
    collectAllTabLikeElements(element: axWindow, tabs: &brute,
                              windowId: window.id, appName: window.appName,
                              depth: 0, maxDepth: 15)
    print("[FirefoxTabPlugin] \(window.appName): brute-force found \(brute.count)")
    return brute
}

/// Returns true if the tab's AX element is a Zen Browser folder container rather than a real page.
private func isZenFolderElement(_ tab: TabInfo) -> Bool {
    guard let axEl = tab.axElement else { return false }
    // Folder containers carry AXExpanded; plain tabs do not
    var expandedRef: CFTypeRef?
    if AXUIElementCopyAttributeValue(axEl, kAXExpandedAttribute as CFString, &expandedRef) == .success {
        return true
    }
    // Disclosure triangle child is another sign of a folder
    var childrenRef: CFTypeRef?
    AXUIElementCopyAttributeValue(axEl, kAXChildrenAttribute as CFString, &childrenRef)
    for child in (childrenRef as? [AXUIElement]) ?? [] {
        if axStringAttr(child, kAXRoleAttribute as CFString) == "AXDisclosureTriangle" { return true }
    }
    return false
}
