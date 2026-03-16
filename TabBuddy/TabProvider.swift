//
//  TabProvider.swift
//  TabBuddy
//
//  Created by Edgardo Yoliani on 1/03/26.
//

import Foundation
import AppKit

// Same private API used in WindowManager — maps an AXUIElement to its CG window ID.
@_silgen_name("_AXUIElementGetWindow")
private func _AXUIElementGetWindow(_ element: AXUIElement, _ wid: UnsafeMutablePointer<CGWindowID>) -> AXError

struct TabInfo: Identifiable, Hashable {
    let id: String
    let title: String
    let url: String?
    let index: Int
    let isActive: Bool
    let axElement: AXUIElement?
    /// Inherited from the parent window's spaceId for tab-space consistency.
    let spaceId: Int?

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }

    static func == (lhs: TabInfo, rhs: TabInfo) -> Bool {
        lhs.id == rhs.id
    }
}

/// Strategy used to extract tabs from an application.
enum TabExtractionStrategy {
    case accessibility    // Default for all apps — walks the AX tree
    case appleScript      // Safari, System apps, Chromium (in-process NSAppleScript)
    case devToolsProtocol // Chrome, Edge, Brave (CDP via localhost:9222) — future
    case remoteDebug      // Firefox (Remote Debugging Protocol) — future
    case unsupported      // Arc, custom browsers with non-native tabs
}

/// Describes how to extract tabs from a specific browser or app.
struct BrowserCapabilities {
    let bundleId: String
    let primaryStrategy: TabExtractionStrategy
    let fallbackStrategy: TabExtractionStrategy?
    let requiresPermission: Bool
    let knownIssues: [String]
}

class TabProvider {
    static let shared = TabProvider()

    // MARK: - Plugin Registry (non-browser apps)

    private let plugins: [any TabProviderPlugin]
    /// Keyed by bundle ID for O(1) lookup. Built once at init time.
    private let pluginsByBundleID: [String: any TabProviderPlugin]

    init() {
        let allPlugins: [any TabProviderPlugin] = [
            // Browsers — WebKit family
            SafariTabPlugin(bundleIdentifier: "com.apple.Safari",                     displayName: "Safari"),
            SafariTabPlugin(bundleIdentifier: "com.apple.SafariTechnologyPreview",    displayName: "Safari Technology Preview"),
            SafariTabPlugin(bundleIdentifier: "com.kagi.orion",                       displayName: "Orion"),
            // Browsers — Chromium family
            ChromiumTabPlugin(bundleIdentifier: "com.google.Chrome",                  displayName: "Google Chrome"),
            ChromiumTabPlugin(bundleIdentifier: "com.google.Chrome.beta",             displayName: "Google Chrome Beta"),
            ChromiumTabPlugin(bundleIdentifier: "com.google.Chrome.canary",           displayName: "Google Chrome Canary"),
            ChromiumTabPlugin(bundleIdentifier: "com.brave.Browser",                  displayName: "Brave Browser"),
            ChromiumTabPlugin(bundleIdentifier: "com.microsoft.edgemac",              displayName: "Microsoft Edge"),
            ChromiumTabPlugin(bundleIdentifier: "company.thebrowsercompany.arc",      displayName: "Arc"),
            DiaTabPlugin(),
            ChromiumTabPlugin(bundleIdentifier: "com.vivaldi.Vivaldi",                displayName: "Vivaldi"),
            ChromiumTabPlugin(bundleIdentifier: "com.operasoftware.Opera",            displayName: "Opera"),
            ChromiumTabPlugin(bundleIdentifier: "org.chromium.Chromium",              displayName: "Chromium"),
            ChromiumTabPlugin(bundleIdentifier: "net.imput.helium",                   displayName: "Helium"),
            ChromiumTabPlugin(bundleIdentifier: "com.perplexity.comet",               displayName: "Comet"),
            // Browsers — Firefox family
            FirefoxTabPlugin(bundleIdentifier: "org.mozilla.firefox",                 displayName: "Firefox"),
            FirefoxTabPlugin(bundleIdentifier: "org.mozilla.firefoxdeveloperedition", displayName: "Firefox Developer Edition"),
            FirefoxTabPlugin(bundleIdentifier: "app.zen-browser.zen",                 displayName: "Zen Browser"),
            // Non-browser apps
            VSCodeTabPlugin(),
            iTermTabPlugin(),
            TerminalTabPlugin(),
            WarpTabPlugin(),
            FigmaTabPlugin(),
            SlackTabPlugin(),
            NotionTabPlugin(),
        ]
        plugins = allPlugins
        pluginsByBundleID = Dictionary(uniqueKeysWithValues: allPlugins.map { ($0.bundleIdentifier, $0) })
    }

    // MARK: - Browser Capabilities Registry

    static let browserCapabilities: [String: BrowserCapabilities] = [
        "com.apple.Safari": BrowserCapabilities(
            bundleId: "com.apple.Safari",
            primaryStrategy: .appleScript,
            fallbackStrategy: .accessibility,
            requiresPermission: true,
            knownIssues: ["Private browsing windows may not expose tabs", "Requires Automation permission"]
        ),
        "com.google.Chrome": BrowserCapabilities(
            bundleId: "com.google.Chrome",
            primaryStrategy: .appleScript,
            fallbackStrategy: .accessibility,
            requiresPermission: true,
            knownIssues: ["Requires Automation permission"]
        ),
        "org.mozilla.firefox": BrowserCapabilities(
            bundleId: "org.mozilla.firefox",
            primaryStrategy: .accessibility,
            fallbackStrategy: nil,
            requiresPermission: false,
            knownIssues: ["Multi-process isolation can limit AX visibility"]
        ),
        "company.thebrowsercompany.arc": BrowserCapabilities(
            bundleId: "company.thebrowsercompany.arc",
            primaryStrategy: .appleScript,
            fallbackStrategy: .accessibility,
            requiresPermission: true,
            knownIssues: ["Custom UI — tab extraction may be unreliable"]
        ),
        "company.thebrowser.dia": BrowserCapabilities(
            bundleId: "company.thebrowser.dia",
            primaryStrategy: .appleScript,
            fallbackStrategy: .accessibility,
            requiresPermission: true,
            knownIssues: ["Uses same AppleScript tab model as Arc — URL-based tab focusing"]
        ),
        "company.thebrowser.Browser": BrowserCapabilities(
            bundleId: "company.thebrowser.Browser",
            primaryStrategy: .appleScript,
            fallbackStrategy: .accessibility,
            requiresPermission: true,
            knownIssues: ["Arc alternate bundle ID (newer builds)"]
        ),
        "com.brave.Browser": BrowserCapabilities(
            bundleId: "com.brave.Browser",
            primaryStrategy: .appleScript,
            fallbackStrategy: .accessibility,
            requiresPermission: true,
            knownIssues: ["Same as Chrome"]
        ),
        "com.microsoft.edgemac": BrowserCapabilities(
            bundleId: "com.microsoft.edgemac",
            primaryStrategy: .appleScript,
            fallbackStrategy: .accessibility,
            requiresPermission: true,
            knownIssues: ["Same as Chrome"]
        ),
        "app.zen-browser.zen": BrowserCapabilities(
            bundleId: "app.zen-browser.zen",
            primaryStrategy: .accessibility,
            fallbackStrategy: nil,
            requiresPermission: false,
            knownIssues: ["Folder/group items may appear as fake tabs"]
        ),
        "com.kagi.orion": BrowserCapabilities(
            bundleId: "com.kagi.orion",
            primaryStrategy: .appleScript,
            fallbackStrategy: .accessibility,
            requiresPermission: true,
            knownIssues: ["Hybrid native/web tabs — test both AX and AppleScript"]
        ),
    ]

    /// Returns the extraction strategy for a given app.
    func extractionStrategy(for bundleId: String?) -> TabExtractionStrategy {
        guard let bid = bundleId else { return .accessibility }
        return Self.browserCapabilities[bid]?.primaryStrategy ?? .accessibility
    }
    
    // MARK: - Browser classification by bundle identifier (preferred)
    // Falls back to app-name matching when bundleIdentifier is nil.

    private static let chromiumBundleIDs: Set<String> = [
        "com.google.Chrome",
        "com.google.Chrome.beta",
        "com.google.Chrome.canary",
        "com.brave.Browser",
        "com.microsoft.edgemac",
        "company.thebrowsercompany.arc",   // Arc
        "company.thebrowser.dia",          // Dia by The Browser Company
        "net.imput.helium",                // Helium browser
        "com.vivaldi.Vivaldi",
        "com.operasoftware.Opera",
        "org.chromium.Chromium",
        "com.perplexity.comet",            // Comet (Perplexity)
    ]

    private static let firefoxBundleIDs: Set<String> = [
        "org.mozilla.firefox",
        "org.mozilla.firefoxdeveloperedition",
        "app.zen-browser.zen",             // Zen Browser
    ]

    private static let webkitBundleIDs: Set<String> = [
        "com.apple.Safari",
        "com.apple.SafariTechnologyPreview",
        "com.kagi.orion",                  // Orion by Kagi
    ]

    private static let browserBundleIDs: Set<String> =
        chromiumBundleIDs.union(firefoxBundleIDs).union(webkitBundleIDs)

    // MARK: - Browser classification by app name (fallback)

    private static let chromiumNames: Set<String> = [
        "Google Chrome", "Brave Browser", "Microsoft Edge",
        "Arc", "Vivaldi", "Opera", "Chromium",
        "Comet", "Helium", "Dia",
    ]

    private static let firefoxNames: Set<String> = [
        "Firefox", "Zen Browser", "Zen",
    ]

    private static let webkitNames: Set<String> = [
        "Safari", "Orion",
    ]

    private static let browserNames: Set<String> =
        chromiumNames.union(firefoxNames).union(webkitNames)
    
    private static let editorNames: Set<String> = [
        "Xcode", "Visual Studio Code", "VSCodium", "Cursor", "Code",
    ]
    
    /// Non-browser, non-editor apps that expose tabs via the native AX tab API.
    private static let genericTabAppNames: Set<String> = [
        // macOS native apps
        "Finder",
        "Preview",
        "Terminal",
        // Git / design / productivity
        "Fork",
        "Figma",
        "Notion",
    ]
    
    /// Known sidebar / navigator / panel tab names to SKIP (not editor files).
    private static let nonFileTitles: Set<String> = [
        // Xcode navigators
        "Project Navigator", "Source Control Navigator",
        "Debug Navigator", "Breakpoint Navigator",
        "Find Navigator", "Issue Navigator",
        "Test Navigator", "Report Navigator",
        "Changes Navigator",
        "Project", "Bookmarks",
        "Find", "Issue", "Test", "Debug", "Breakpoint", "Report", "Changes",
        // VS Code sidebar / panel
        "Explorer", "Search", "Run and Debug",
        "Extensions", "Testing", "Problems",
        "Output", "Debug Console",
        "Source Control",
        // VS Code special tabs
        "Welcome", "Get Started", "Walkthrough",
        "Settings", "Keyboard Shortcuts", "Release Notes",
    ]
    
    func supportsTabs(appName: String, bundleIdentifier: String? = nil) -> Bool {
        if let bid = bundleIdentifier {
            if Self.browserBundleIDs.contains(bid) { return true }
            if pluginsByBundleID[bid] != nil { return true }
        }
        return Self.browserNames.contains(appName)
            || Self.editorNames.contains(appName)
            || Self.genericTabAppNames.contains(appName)
            || plugins.contains(where: { $0.displayName == appName })
    }

    func isBrowser(appName: String, bundleIdentifier: String? = nil) -> Bool {
        if let bid = bundleIdentifier { return Self.browserBundleIDs.contains(bid) }
        return Self.browserNames.contains(appName)
    }

    private func isChromium(_ window: WindowInfo) -> Bool {
        if let bid = window.bundleIdentifier { return Self.chromiumBundleIDs.contains(bid) }
        return Self.chromiumNames.contains(window.appName)
    }

    private func isFirefox(_ window: WindowInfo) -> Bool {
        if let bid = window.bundleIdentifier { return Self.firefoxBundleIDs.contains(bid) }
        return Self.firefoxNames.contains(window.appName)
    }

    private func isWebKit(_ window: WindowInfo) -> Bool {
        if let bid = window.bundleIdentifier { return Self.webkitBundleIDs.contains(bid) }
        return Self.webkitNames.contains(window.appName)
    }

    func isEditor(_ appName: String) -> Bool {
        Self.editorNames.contains(appName)
    }

    func isGenericTabApp(_ appName: String) -> Bool {
        Self.genericTabAppNames.contains(appName)
    }
    
    // MARK: - Fetch Tabs
    
    func fetchTabs(for window: WindowInfo, completion: @escaping ([TabInfo]) -> Void) {
        // Check plugin registry (browsers + non-browser apps).
        // Browser plugins handle AX resolution internally when needed.
        if let bid = window.bundleIdentifier, let plugin = pluginsByBundleID[bid] {
            Task {
                let tabs = (try? await plugin.fetchTabs(for: window)) ?? []
                DispatchQueue.main.async { completion(tabs) }
            }
            return
        }

        // For AX-based fetchers (Firefox, editors, generic), try to recover an AX handle when
        // the window was captured without one (common for windows on other spaces where
        // kAXWindowsAttribute may have returned only the current-space window).
        // Try title match first, then fall back to the more robust CG window ID match.
        let effectiveWindow: WindowInfo
        // Always try to resolve an AX handle when missing — AX is used as fallback
        // for Chromium/WebKit when AppleScript fails (e.g. Automation permission denied).
        let needsAXHandle = window.axWindow == nil
        if needsAXHandle {
            let resolved = resolveAXWindow(pid: window.processID, title: window.windowTitle)
                ?? (window.cgWindowID.flatMap { $0 != 0 ? resolveAXWindowByCGID(pid: window.processID, cgWindowID: $0) : nil })
            if let resolved = resolved {
                effectiveWindow = WindowInfo(
                    id: window.id, appName: window.appName, windowTitle: window.windowTitle,
                    appIcon: window.appIcon, processID: window.processID,
                    bundleIdentifier: window.bundleIdentifier,
                    axWindow: resolved, cgWindowID: window.cgWindowID,
                    windowBounds: window.windowBounds,
                    isOnCurrentSpace: window.isOnCurrentSpace,
                    windowIndex: window.windowIndex,
                    spaceId: window.spaceId, isMinimized: window.isMinimized,
                    isFullscreen: window.isFullscreen
                )
            } else {
                effectiveWindow = window
            }
        } else {
            effectiveWindow = window
        }

        let appName = effectiveWindow.appName
        print("[TabProvider] fetchTabs for \(appName) '\(effectiveWindow.windowTitle)' hasAX=\(effectiveWindow.axWindow != nil)")

        if isEditor(appName) {
            DispatchQueue.global(qos: .userInitiated).async {
                let tabs = self.fetchEditorTabs(for: effectiveWindow)
                print("[TabProvider] Editor \(appName): found \(tabs.count) tabs")
                DispatchQueue.main.async { completion(tabs) }
            }
        } else if isGenericTabApp(appName) {
            DispatchQueue.global(qos: .userInitiated).async {
                let tabs = self.fetchGenericAXTabs(for: effectiveWindow)
                print("[TabProvider] \(appName) (generic AX): found \(tabs.count) tabs")
                DispatchQueue.main.async { completion(tabs) }
            }
        } else {
            completion([])
        }
    }

    /// Finds the AX window element for a given PID whose title matches exactly.
    /// Used as a fallback when the WindowInfo has no axWindow (e.g. other-space windows).
    private func resolveAXWindow(pid: pid_t, title: String) -> AXUIElement? {
        let axApp = AXUIElementCreateApplication(pid)
        var windowsRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(axApp, kAXWindowsAttribute as CFString, &windowsRef) == .success,
              let axWindows = windowsRef as? [AXUIElement] else { return nil }
        return axWindows.first { axWin in
            var titleRef: CFTypeRef?
            AXUIElementCopyAttributeValue(axWin, kAXTitleAttribute as CFString, &titleRef)
            return (titleRef as? String) == title
        }
    }

    /// Finds the AX window element for a given PID whose underlying CG window ID matches.
    /// More reliable than title matching for windows on other spaces because it uses the
    /// same private API (_AXUIElementGetWindow) that WindowManager uses to build the list.
    private func resolveAXWindowByCGID(pid: pid_t, cgWindowID: CGWindowID) -> AXUIElement? {
        let axApp = AXUIElementCreateApplication(pid)
        var windowsRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(axApp, kAXWindowsAttribute as CFString, &windowsRef) == .success,
              let axWindows = windowsRef as? [AXUIElement] else { return nil }
        for axWin in axWindows {
            var wid: CGWindowID = 0
            if _AXUIElementGetWindow(axWin, &wid) == .success && wid == cgWindowID {
                return axWin
            }
        }
        return nil
    }
    
    // MARK: - Generic Native-Tab Apps (Finder, Preview, Terminal, Figma, Fork, Notion)
    
    /// Fetch tabs for apps that expose native AX tabs but are not browsers or editors.
    /// Uses the same multi-strategy approach as the Firefox AX fetcher.
    private func fetchGenericAXTabs(for window: WindowInfo) -> [TabInfo] {
        guard let axWindow = window.axWindow else {
            print("[TabProvider] No AX handle for \(window.appName)")
            return []
        }
        
        print("[TabProvider] AX tree dump for \(window.appName):")
        
        // Strategy 1: AXTabGroup / AXTabBar
        var allGroups: [(element: AXUIElement, depth: Int)] = []
        collectTabGroups(element: axWindow, groups: &allGroups, depth: 0)
        print("[TabProvider] \(window.appName): found \(allGroups.count) AXTabGroup(s)")
        
        var bestTabs: [TabInfo] = []
        for (group, d) in allGroups {
            var candidate: [TabInfo] = []
            extractTabsFromGroup(
                element: group,
                tabs: &candidate,
                windowId: window.id,
                appName: window.appName
            )
            print("[TabProvider]   group depth=\(d): \(candidate.count) tabs")
            if candidate.count > bestTabs.count { bestTabs = candidate }
        }

        if !bestTabs.isEmpty { return bestTabs }
        
        // Strategy 2: AXToolbar
        var allToolbars: [(element: AXUIElement, depth: Int)] = []
        collectElements(element: axWindow, role: "AXToolbar", results: &allToolbars, depth: 0, maxDepth: 10)
        for (toolbar, d) in allToolbars {
            var candidate: [TabInfo] = []
            extractTabsFromGroup(element: toolbar, tabs: &candidate,
                                 windowId: window.id, appName: window.appName)
            if candidate.isEmpty {
                extractTabsRecursive(element: toolbar, tabs: &candidate,
                                     windowId: window.id, appName: window.appName, depth: 0, maxDepth: 3)
            }
            print("[TabProvider]   toolbar depth=\(d): \(candidate.count) tabs")
            if candidate.count > bestTabs.count { bestTabs = candidate }
        }
        
        if !bestTabs.isEmpty { return bestTabs }
        
        // Strategy 3: AXList
        var allLists: [(element: AXUIElement, depth: Int)] = []
        collectElements(element: axWindow, role: "AXList", results: &allLists, depth: 0, maxDepth: 10)
        for (list, d) in allLists {
            var candidate: [TabInfo] = []
            extractTabsRecursive(element: list, tabs: &candidate,
                                 windowId: window.id, appName: window.appName, depth: 0, maxDepth: 3)
            print("[TabProvider]   list depth=\(d): \(candidate.count) tabs")
            if candidate.count > bestTabs.count { bestTabs = candidate }
        }
        
        if !bestTabs.isEmpty { return bestTabs }
        
        // Strategy 4: Brute-force
        print("[TabProvider] \(window.appName): fallback brute-force scan")
        var bruteForceTabs: [TabInfo] = []
        collectAllTabLikeElements(
            element: axWindow, tabs: &bruteForceTabs,
            windowId: window.id, appName: window.appName,
            depth: 0, maxDepth: 15
        )
        print("[TabProvider] \(window.appName): brute-force found \(bruteForceTabs.count) tab-like elements")
        return bruteForceTabs
    }
    
    // MARK: - Zen Browser Folder Detection
    
    /// Returns `true` if a tab's AX element appears to be a Zen Browser
    /// folder / tab-group container rather than a real page tab.
    private func isZenFolder(_ tab: TabInfo) -> Bool {
        guard let axEl = tab.axElement else { return false }
        
        // Folder containers carry the AXExpanded attribute; plain tabs do not.
        var expandedRef: CFTypeRef?
        let err = AXUIElementCopyAttributeValue(axEl, kAXExpandedAttribute as CFString, &expandedRef)
        if err == .success {
            return true
        }
        
        // A disclosure triangle child is another sign of a folder.
        var childrenRef: CFTypeRef?
        AXUIElementCopyAttributeValue(axEl, kAXChildrenAttribute as CFString, &childrenRef)
        if let children = childrenRef as? [AXUIElement] {
            for child in children {
                let childRole = axStringAttr(child, kAXRoleAttribute as CFString)
                if childRole == "AXDisclosureTriangle" { return true }
            }
        }
        
        return false
    }
    
    // MARK: - Editor Tabs (Xcode, VS Code) via AX API
    
    private func fetchEditorTabs(for window: WindowInfo) -> [TabInfo] {
        guard let axWindow = window.axWindow else {
            print("[TabProvider] No AX handle for \(window.appName)")
            return []
        }

        // Dump tree for debugging
        print("[TabProvider] AX tree dump for \(window.appName):")

        // Strategy 1: Collect ALL AXTabGroup / AXTabBar elements in the tree
        var allGroups: [(element: AXUIElement, depth: Int)] = []
        collectTabGroups(element: axWindow, groups: &allGroups, depth: 0)

        print("[TabProvider] Found \(allGroups.count) tab group(s) for \(window.appName)")

        var bestTabs: [TabInfo] = []
        var bestScore = Int.min

        for (group, d) in allGroups {
            var candidate: [TabInfo] = []
            extractTabsFromGroup(
                element: group,
                tabs: &candidate,
                windowId: window.id,
                appName: window.appName
            )

            let score = scoreTabGroup(candidate)
            print("[TabProvider]   group depth=\(d): \(candidate.count) tabs, score=\(score)")
            for t in candidate { print("[TabProvider]     '\(t.title)'") }

            if score > bestScore {
                bestScore = score
                bestTabs = candidate
            }
        }

        // Strategy 2: AXToolbar (VS Code / Electron editors often put tabs here)
        if bestTabs.isEmpty {
            var allToolbars: [(element: AXUIElement, depth: Int)] = []
            collectElements(element: axWindow, role: "AXToolbar", results: &allToolbars, depth: 0, maxDepth: 10)
            print("[TabProvider] \(window.appName): found \(allToolbars.count) AXToolbar(s)")

            for (toolbar, d) in allToolbars {
                var candidate: [TabInfo] = []
                extractTabsFromGroup(element: toolbar, tabs: &candidate,
                                     windowId: window.id, appName: window.appName)
                if candidate.isEmpty {
                    extractTabsRecursive(element: toolbar, tabs: &candidate,
                                         windowId: window.id, appName: window.appName, depth: 0, maxDepth: 3)
                }
                let score = scoreTabGroup(candidate)
                print("[TabProvider]   toolbar depth=\(d): \(candidate.count) tabs, score=\(score)")
                if score > bestScore {
                    bestScore = score
                    bestTabs = candidate
                }
            }
        }

        // Strategy 3: AXList
        if bestTabs.isEmpty {
            var allLists: [(element: AXUIElement, depth: Int)] = []
            collectElements(element: axWindow, role: "AXList", results: &allLists, depth: 0, maxDepth: 10)
            for (list, d) in allLists {
                var candidate: [TabInfo] = []
                extractTabsRecursive(element: list, tabs: &candidate,
                                     windowId: window.id, appName: window.appName, depth: 0, maxDepth: 3)
                let score = scoreTabGroup(candidate)
                print("[TabProvider]   list depth=\(d): \(candidate.count) tabs, score=\(score)")
                if score > bestScore {
                    bestScore = score
                    bestTabs = candidate
                }
            }
        }

        // Strategy 4: Brute-force scan
        if bestTabs.isEmpty {
            print("[TabProvider] \(window.appName): fallback brute-force scan")
            var bruteForceTabs: [TabInfo] = []
            collectAllTabLikeElements(
                element: axWindow, tabs: &bruteForceTabs,
                windowId: window.id, appName: window.appName,
                depth: 0, maxDepth: 15
            )
            let score = scoreTabGroup(bruteForceTabs)
            print("[TabProvider] \(window.appName): brute-force found \(bruteForceTabs.count) tab-like elements, score=\(score)")
            if score > bestScore {
                bestTabs = bruteForceTabs
            }
        }

        // Final filter — remove non-file tabs from the winner
        let filtered = bestTabs.filter { !Self.nonFileTitles.contains($0.title) }

        print("[TabProvider] Best group: \(bestTabs.count) raw → \(filtered.count) filtered")
        return filtered
    }
    
    /// Score a tab group: higher = more likely to be the EDITOR tab group.
    private func scoreTabGroup(_ tabs: [TabInfo]) -> Int {
        if tabs.isEmpty { return -1000 }
        
        var score = 0
        let fileExtensions = [
            ".swift", ".h", ".m", ".c", ".cpp", ".mm",
            ".ts", ".tsx", ".js", ".jsx", ".json", ".md",
            ".py", ".rb", ".go", ".rs", ".java", ".kt",
            ".html", ".css", ".scss", ".yaml", ".yml",
            ".xml", ".plist", ".xcodeproj", ".storyboard",
            ".xib", ".entitlements", ".pbxproj", ".txt",
            ".sh", ".bash", ".zsh", ".toml", ".lock",
            ".vue", ".svelte", ".astro", ".sql",
        ]
        
        for tab in tabs {
            let t = tab.title.lowercased()
            if fileExtensions.contains(where: { t.hasSuffix($0) }) {
                score += 20 // strong: file extension
            } else if t.contains(".") && !t.hasPrefix("get started") {
                score += 10 // medium: has a dot, likely filename
            } else if Self.nonFileTitles.contains(tab.title) {
                score -= 15 // negative: known sidebar/nav item
            } else {
                score += 1 // weak positive
            }
        }
        
        score += min(tabs.count, 5) // mild bonus for more tabs
        return score
    }
    

    // MARK: - Tab Activation
    
    func activateTab(_ tab: TabInfo, in window: WindowInfo) {
        if let axElement = tab.axElement {
            AXUIElementPerformAction(axElement, kAXPressAction as CFString)
        } else if isBrowser(appName: window.appName, bundleIdentifier: window.bundleIdentifier) {
            activateBrowserTab(tab, in: window)
        }
    }
    
    private func activateBrowserTab(_ tab: TabInfo, in window: WindowInfo) {
        let appName = window.appName
        let tabIndex = tab.index  // 1-based from AppleScript

        // Dia uses the `focus` verb on a tab looked up by AppleScript ID.
        // Tab IDs are encoded in TabInfo.id as "dia-<windowAsId>-<tabAsId>" by DiaTabPlugin.
        if window.bundleIdentifier == "company.thebrowser.dia",
           tab.id.hasPrefix("dia-") {
            let parts = tab.id.dropFirst(4).components(separatedBy: "-")
            if parts.count >= 2 {
                let windowAsId = parts[0]
                let tabAsId    = parts[1]
                let script = """
                tell application "Dia"
                    activate
                    repeat with w in every window
                        if (id of w as string) is "\(windowAsId)" then
                            repeat with t in every tab of w
                                if (id of t as string) is "\(tabAsId)" then
                                    focus t
                                    exit repeat
                                end if
                            end repeat
                            exit repeat
                        end if
                    end repeat
                end tell
                """
                DispatchQueue.global(qos: .userInitiated).async {
                    runAppleScript(script)
                }
                return
            }
        }

        let script: String
        if isWebKit(window) {
            script = """
            tell application "\(appName)"
                try
                    set current tab of window 1 to tab \(tabIndex) of window 1
                end try
            end tell
            """
        } else {
            script = """
            tell application "\(appName)"
                try
                    set active tab index of window 1 to \(tabIndex)
                end try
            end tell
            """
        }

        DispatchQueue.global(qos: .userInitiated).async {
            runAppleScript(script)
        }
    }
    
}
