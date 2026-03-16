// TabBuddy/TabProviders/BrowserTabHelpers.swift
//
// Shared utilities for browser tab extraction.
// All declarations are internal — visible to every plugin in the module.
import AppKit

// MARK: - AppleScript runner

@discardableResult
func runAppleScript(_ source: String) -> String? {
    var error: NSDictionary?
    let script = NSAppleScript(source: source)
    let result = script?.executeAndReturnError(&error)
    if let error = error {
        let msg = error[NSAppleScript.errorMessage] as? String ?? "Unknown"
        let num = error[NSAppleScript.errorNumber] as? Int ?? -1
        print("[BrowserTabHelpers] AppleScript error (\(num)): \(msg)")
        if num == -1743 {
            print("[BrowserTabHelpers] ⚠️ Automation denied — open System Settings → Privacy & Security → Automation.")
            DispatchQueue.main.async { PermissionManager.shared.checkAllAutomationPermissions() }
        }
        return nil
    }
    return result?.stringValue.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
}

// MARK: - Tab output parser

/// Parses the TSV output produced by the Safari / Chromium AppleScript templates.
/// Format per line: title ⇥ url ⇥ tabIdx ⇥ isActive ⇥ windowIdx ⇥ windowName
func parseTabOutput(
    _ output: String?,
    windowId: String,
    windowTitle: String = "",
    appName: String = "",
    windowIndex: Int? = nil
) -> [TabInfo] {
    guard let output, !output.isEmpty else {
        print("[BrowserTabHelpers] parseTabOutput: empty output")
        return []
    }

    struct RawTab {
        let title: String; let url: String?; let index: Int
        let isActive: Bool; let windowIndex: Int; let windowName: String
    }

    var tabsByWindow: [Int: [RawTab]] = [:]
    var windowNames: [Int: String] = [:]

    for line in output.components(separatedBy: "\n") {
        let t = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { continue }
        let f = t.components(separatedBy: "\t")
        guard f.count >= 3 else { continue }
        let title = f[0]
        let url = f[1]
        let index = Int(f[2]) ?? 0
        let isActive = f.count > 3 && f[3] == "true"
        let wIdx = f.count > 4 ? (Int(f[4]) ?? 1) : 1
        let wName = f.count > 5 ? f[5] : ""
        let raw = RawTab(title: title,
                         url: (url == "missing value" || url.isEmpty) ? nil : url,
                         index: index, isActive: isActive, windowIndex: wIdx, windowName: wName)
        tabsByWindow[wIdx, default: []].append(raw)
        if !wName.isEmpty { windowNames[wIdx] = wName }
    }

    // Match by z-order index first, then title, then single-window fallback
    var matchedIdx: Int? = nil
    if let widx = windowIndex, tabsByWindow[widx] != nil { matchedIdx = widx }

    if matchedIdx == nil && !windowTitle.isEmpty && windowTitle != appName {
        outer: for (idx, name) in windowNames {
            let candidates = [name, windowTitle]
            if name == windowTitle { matchedIdx = idx; break }
            if windowTitle.contains(name) || name.contains(windowTitle) { matchedIdx = idx; break }
            for sep in [" — ", " - ", " – ", " | "] {
                let stripped = windowTitle.replacingOccurrences(of: "\(sep)\(appName)", with: "")
                if name == stripped || name.contains(stripped) || stripped.contains(name) {
                    matchedIdx = idx; break outer
                }
            }
            _ = candidates
        }
    }
    if matchedIdx == nil && tabsByWindow.count == 1 { matchedIdx = tabsByWindow.keys.first }

    let rawTabs: [RawTab]
    if let idx = matchedIdx {
        rawTabs = tabsByWindow[idx] ?? []
        print("[BrowserTabHelpers] parseTabOutput: matched window \(idx) ('\(windowNames[idx] ?? "")') for '\(windowTitle)'")
    } else {
        rawTabs = tabsByWindow.sorted(by: { $0.key < $1.key }).flatMap { $0.value }
        print("[BrowserTabHelpers] parseTabOutput: no match for '\(windowTitle)', returning all \(rawTabs.count) tabs")
    }

    print("[BrowserTabHelpers] parseTabOutput: \(rawTabs.count) tabs from \(tabsByWindow.count) windows")
    return rawTabs.map { raw in
        TabInfo(id: "\(windowId)-tab-\(raw.index)-\(raw.title.prefix(40))",
                title: raw.title, url: raw.url, index: raw.index,
                isActive: raw.isActive, axElement: nil, spaceId: nil)
    }
}

// MARK: - AX helpers

func axStringAttr(_ element: AXUIElement, _ attribute: CFString) -> String {
    var ref: CFTypeRef?
    AXUIElementCopyAttributeValue(element, attribute, &ref)
    return ((ref as? String) ?? "").trimmingCharacters(in: .whitespaces)
}

/// Collect every AXTabGroup / AXTabBar reachable from `element`.
func collectTabGroups(
    element: AXUIElement,
    groups: inout [(element: AXUIElement, depth: Int)],
    depth: Int
) {
    guard depth < 25 else { return }
    let role = axStringAttr(element, kAXRoleAttribute as CFString)
    if role == "AXTabGroup" || role == "AXTabBar" { groups.append((element, depth)) }
    var childrenRef: CFTypeRef?
    AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &childrenRef)
    for child in (childrenRef as? [AXUIElement]) ?? [] {
        collectTabGroups(element: child, groups: &groups, depth: depth + 1)
    }
}

/// Collect every element of a specific role anywhere in the subtree.
func collectElements(
    element: AXUIElement,
    role targetRole: String,
    results: inout [(element: AXUIElement, depth: Int)],
    depth: Int,
    maxDepth: Int
) {
    guard depth < maxDepth else { return }
    if axStringAttr(element, kAXRoleAttribute as CFString) == targetRole { results.append((element, depth)) }
    var childrenRef: CFTypeRef?
    AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &childrenRef)
    for child in (childrenRef as? [AXUIElement]) ?? [] {
        collectElements(element: child, role: targetRole, results: &results, depth: depth + 1, maxDepth: maxDepth)
    }
}

/// Extract tab-like children directly from `element` into `tabs`.
func extractTabsFromGroup(
    element: AXUIElement,
    tabs: inout [TabInfo],
    windowId: String,
    appName: String,
    allowedRoles: Set<String>? = nil
) {
    var childrenRef: CFTypeRef?
    AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &childrenRef)
    guard let children = childrenRef as? [AXUIElement] else { return }
    let roles: Set<String> = allowedRoles ?? ["AXRadioButton","AXButton","AXTab","AXMenuItem","AXStaticText","AXCell"]
    let skip: Set<String> = ["Close","close","Pin","pin","More","more","×","...","+" ,"New Tab","Add"]
    var idx = tabs.count
    for child in children {
        guard roles.contains(axStringAttr(child, kAXRoleAttribute as CFString)) else { continue }
        var title = axStringAttr(child, kAXTitleAttribute as CFString)
        if title.isEmpty { title = axStringAttr(child, kAXDescriptionAttribute as CFString) }
        if title.isEmpty { title = axStringAttr(child, kAXHelpAttribute as CFString) }
        guard !title.isEmpty, !skip.contains(title) else { continue }
        var isActive = false
        var valRef: CFTypeRef?
        AXUIElementCopyAttributeValue(child, kAXValueAttribute as CFString, &valRef)
        if let iv = valRef as? Int { isActive = iv == 1 }
        else if let sv = valRef as? String { isActive = sv == "1" }
        if !isActive {
            var selRef: CFTypeRef?
            AXUIElementCopyAttributeValue(child, "AXSelected" as CFString, &selRef)
            if let bv = selRef as? Bool { isActive = bv }
        }
        tabs.append(TabInfo(id: "\(windowId)-tab-\(idx)-\(title.prefix(40))",
                            title: title, url: nil, index: idx,
                            isActive: isActive, axElement: child, spaceId: nil))
        idx += 1
    }
}

/// Recursively extract tab-like elements; stops as soon as any are found at a given level.
func extractTabsRecursive(
    element: AXUIElement,
    tabs: inout [TabInfo],
    windowId: String,
    appName: String,
    depth: Int,
    maxDepth: Int,
    allowedRoles: Set<String>? = nil
) {
    guard depth < maxDepth else { return }
    extractTabsFromGroup(element: element, tabs: &tabs, windowId: windowId, appName: appName, allowedRoles: allowedRoles)
    guard tabs.isEmpty else { return }
    var childrenRef: CFTypeRef?
    AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &childrenRef)
    for child in (childrenRef as? [AXUIElement]) ?? [] {
        extractTabsRecursive(element: child, tabs: &tabs, windowId: windowId, appName: appName,
                             depth: depth + 1, maxDepth: maxDepth, allowedRoles: allowedRoles)
        if !tabs.isEmpty { return }
    }
}

/// Brute-force scan — walks the entire AX subtree collecting anything tab-like.
/// - Parameter extraRoles: additional AX roles to accept beyond the default conservative set.
///   Pass `["AXButton"]` for AI/non-standard browsers like Dia that use buttons as tab items.
func collectAllTabLikeElements(
    element: AXUIElement,
    tabs: inout [TabInfo],
    windowId: String,
    appName: String,
    depth: Int,
    maxDepth: Int,
    extraRoles: Set<String> = []
) {
    guard depth < maxDepth else { return }
    // AXButton/AXMenuItem are UI controls in standard browsers, but some AI browsers (Dia)
    // use AXButton for their page/tab items — callers can add them via extraRoles.
    var tabRoles: Set<String> = ["AXRadioButton", "AXTab", "AXCell"]
    tabRoles.formUnion(extraRoles)
    let skipTitles: Set<String> = [
        "Close","close","Pin","pin","More","more","×","...","+" ,"New Tab","Add",
        "Back","Forward","Reload","Home","Downloads","Bookmarks","Menu",
        "Extensions","Library","Application Menu","Navigation","Toolbar","Tab","",
        "Mute","Unmute","Duplicate","Move to","Copy","Paste","Share","Print",
    ]
    let role = axStringAttr(element, kAXRoleAttribute as CFString)
    if tabRoles.contains(role) {
        var title = axStringAttr(element, kAXTitleAttribute as CFString)
        if title.isEmpty { title = axStringAttr(element, kAXDescriptionAttribute as CFString) }
        if title.isEmpty { title = axStringAttr(element, kAXHelpAttribute as CFString) }
        if !title.isEmpty && !skipTitles.contains(title) && title.count > 1 {
            var isActive = false
            var valRef: CFTypeRef?
            AXUIElementCopyAttributeValue(element, kAXValueAttribute as CFString, &valRef)
            if let iv = valRef as? Int { isActive = iv == 1 }
            else if let sv = valRef as? String { isActive = sv == "1" }
            if !isActive {
                var selRef: CFTypeRef?
                AXUIElementCopyAttributeValue(element, "AXSelected" as CFString, &selRef)
                if let bv = selRef as? Bool { isActive = bv }
            }
            let idx = tabs.count
            tabs.append(TabInfo(id: "\(windowId)-tab-\(idx)-\(title.prefix(40))",
                                title: title, url: nil, index: idx,
                                isActive: isActive, axElement: element, spaceId: nil))
        }
    }
    var childrenRef: CFTypeRef?
    AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &childrenRef)
    for child in (childrenRef as? [AXUIElement]) ?? [] {
        collectAllTabLikeElements(element: child, tabs: &tabs, windowId: windowId, appName: appName,
                                  depth: depth + 1, maxDepth: maxDepth, extraRoles: extraRoles)
    }
}

// MARK: - AX fallback for browsers

/// AX-tree tab extraction for browsers — used when AppleScript is unavailable or returns empty.
/// Both Chrome and Safari expose their tab bar as AXTabGroup → AXRadioButton children.
func fetchBrowserTabsViaAX(for window: WindowInfo) -> [TabInfo] {
    guard let axWindow = window.axWindow else {
        print("[BrowserTabHelpers] AX fallback: no AX handle for \(window.appName)")
        return []
    }
    let browserTabRoles: Set<String> = ["AXRadioButton", "AXTab"]
    print("[BrowserTabHelpers] AX fallback for \(window.appName) '\(window.windowTitle)'")

    // Strategy 1: AXTabGroup / AXTabBar
    var allGroups: [(element: AXUIElement, depth: Int)] = []
    collectTabGroups(element: axWindow, groups: &allGroups, depth: 0)
    print("[BrowserTabHelpers] AX fallback \(window.appName): \(allGroups.count) AXTabGroup(s)")
    var bestTabs: [TabInfo] = []
    for (group, d) in allGroups {
        var candidate: [TabInfo] = []
        extractTabsFromGroup(element: group, tabs: &candidate,
                             windowId: window.id, appName: window.appName,
                             allowedRoles: browserTabRoles)
        print("[BrowserTabHelpers]   group depth=\(d): \(candidate.count) tabs")
        if candidate.count > bestTabs.count { bestTabs = candidate }
    }
    if !bestTabs.isEmpty { return bestTabs }

    // Strategy 2: AXToolbar
    var allToolbars: [(element: AXUIElement, depth: Int)] = []
    collectElements(element: axWindow, role: "AXToolbar", results: &allToolbars, depth: 0, maxDepth: 10)
    for (toolbar, d) in allToolbars {
        var candidate: [TabInfo] = []
        extractTabsFromGroup(element: toolbar, tabs: &candidate,
                             windowId: window.id, appName: window.appName,
                             allowedRoles: browserTabRoles)
        if candidate.isEmpty {
            extractTabsRecursive(element: toolbar, tabs: &candidate,
                                 windowId: window.id, appName: window.appName,
                                 depth: 0, maxDepth: 3, allowedRoles: browserTabRoles)
        }
        print("[BrowserTabHelpers]   toolbar depth=\(d): \(candidate.count) tabs")
        if candidate.count > bestTabs.count { bestTabs = candidate }
    }
    // Strategy 3: Brute-force full-window scan.
    // Used for browsers with non-standard AX hierarchies (e.g. Dia) that don't use
    // AXTabGroup or AXToolbar for their tab strip.
    // Dia uses AXButton for its page/tab items — include it only for known AI browsers
    // to avoid false positives (toolbar control buttons) in standard Chromium browsers.
    if bestTabs.isEmpty {
        let axButtonBundles: Set<String> = ["company.thebrowser.dia"]
        let extra: Set<String> = axButtonBundles.contains(window.bundleIdentifier ?? "") ? ["AXButton"] : []
        var bruteTabs: [TabInfo] = []
        collectAllTabLikeElements(element: axWindow, tabs: &bruteTabs,
                                  windowId: window.id, appName: window.appName,
                                  depth: 0, maxDepth: 12, extraRoles: extra)
        print("[BrowserTabHelpers] AX brute-force \(window.appName): \(bruteTabs.count) tab-like elements")
        bestTabs = bruteTabs
    }

    print("[BrowserTabHelpers] AX fallback \(window.appName): returning \(bestTabs.count) tabs")
    return bestTabs
}
