//
//  WindowManager.swift
//  TabBuddy
//
//  Created by Edgardo Yoliani on 1/03/26.
//

import AppKit
import ApplicationServices
import Combine
import SwiftUI
import CoreGraphics
import ServiceManagement

// Stable private function (available since macOS 10.6) that returns the CG window ID
// for an AXUIElement — the only reliable way to map between the two without position heuristics.
@_silgen_name("_AXUIElementGetWindow")
private func _AXUIElementGetWindow(_ element: AXUIElement, _ wid: UnsafeMutablePointer<CGWindowID>) -> AXError

// Private CGS API to get the Space (virtual desktop) a window belongs to.
// These symbols may not be available on all macOS versions — resolve lazily and
// fall back gracefully when missing.
private let _CGSDefaultConnection: (() -> Int32)? = {
    typealias CGSDefaultConnectionFunc = @convention(c) () -> Int32
    let handle = dlopen(nil, RTLD_LAZY)
    guard let sym = dlsym(handle, "CGSDefaultConnection") ?? dlsym(handle, "_CGSDefaultConnection") else { return nil }
    return unsafeBitCast(sym, to: CGSDefaultConnectionFunc.self)
}()

private let _CGSGetWindowWorkspace: ((Int32, CGWindowID, UnsafeMutablePointer<Int32>) -> OSStatus)? = {
    typealias Func = @convention(c) (Int32, CGWindowID, UnsafeMutablePointer<Int32>) -> OSStatus
    let handle = dlopen(nil, RTLD_LAZY)
    guard let sym = dlsym(handle, "CGSGetWindowWorkspace") ?? dlsym(handle, "CGSGetWorkspace") else { return nil }
    return unsafeBitCast(sym, to: Func.self)
}()

// CGSCopySpacesForWindows is more reliable than CGSGetWindowWorkspace on modern macOS
// for determining which Space a window belongs to, especially for windows on other desktops.
private let _CGSCopySpacesForWindows: ((Int32, Int32, CFArray) -> CFArray?)? = {
    typealias Func = @convention(c) (Int32, Int32, CFArray) -> Unmanaged<CFArray>?
    let handle = dlopen(nil, RTLD_LAZY)
    guard let sym = dlsym(handle, "CGSCopySpacesForWindows") else { return nil }
    let f = unsafeBitCast(sym, to: Func.self)
    return { conn, mask, wids in
        f(conn, mask, wids)?.takeRetainedValue()
    }
}()

/// Returns the Space (virtual desktop) ID for a given CG window, or nil if unavailable.
private func spaceForWindow(_ windowID: CGWindowID) -> Int? {
    guard let defaultConn = _CGSDefaultConnection else { return nil }
    let conn = defaultConn()

    // Prefer CGSCopySpacesForWindows — works reliably across all spaces on modern macOS.
    if let copySpaces = _CGSCopySpacesForWindows {
        let wids = [windowID] as CFArray
        if let spaces = copySpaces(conn, 0x7, wids) as? [Int], let first = spaces.first, first > 0 {
            return first
        }
    }

    // Fallback to CGSGetWindowWorkspace (less reliable for cross-space windows).
    if let getWorkspace = _CGSGetWindowWorkspace {
        var workspace: Int32 = 0
        let result = getWorkspace(conn, windowID, &workspace)
        if result == noErr && workspace > 0 {
            return Int(workspace)
        }
    }

    return nil
}

struct WindowInfo: Identifiable, Hashable {
    let id: String
    let appName: String
    let windowTitle: String
    let appIcon: NSImage?
    let processID: pid_t
    /// The bundle identifier of the owning app (e.g. "com.google.Chrome").
    /// More reliable than `appName` for classifying apps across locales/renames.
    let bundleIdentifier: String?
    let axWindow: AXUIElement?
    let cgWindowID: CGWindowID?
    let windowBounds: CGRect
    /// Whether this window is on the currently visible Space (desktop).
    let isOnCurrentSpace: Bool
    /// 1-based z-order index among all windows of this app (front = 1).
    /// Matches AppleScript's window index, enabling reliable tab matching across spaces.
    let windowIndex: Int?
    /// Virtual Desktop/Space identifier from CGSGetWindowWorkspace.
    /// Critical for tracking windows across multiple Spaces/Desktops.
    let spaceId: Int?
    /// Whether this window is minimized to the Dock.
    let isMinimized: Bool
    /// Whether this window is in native fullscreen mode.
    let isFullscreen: Bool
    
    /// Window title with the app name stripped out for cleaner display.
    /// e.g. "MyProject — Visual Studio Code" → "MyProject"
    var cleanTitle: String {
        var title = windowTitle
        
        // Common separators apps use: " — ", " - ", " – ", " | "
        let separators = [" — ", " - ", " – ", " | "]
        for sep in separators {
            // Strip trailing "<sep>AppName"
            if title.hasSuffix("\(sep)\(appName)") {
                title = String(title.dropLast(sep.count + appName.count))
                break
            }
            // Strip leading "AppName<sep>"  (some apps put name first)
            if title.hasPrefix("\(appName)\(sep)") {
                title = String(title.dropFirst(appName.count + sep.count))
                break
            }
        }
        
        // If after cleaning the title equals the app name or is empty, return empty
        if title == appName || title.trimmingCharacters(in: .whitespaces).isEmpty {
            return ""
        }
        return title
    }

    /// Returns the display name of the screen this window is on.
    /// Only meaningful when multiple displays are connected.
    func screenDescription() -> String? {
        guard windowBounds != .zero else { return nil }
        let screens = NSScreen.screens
        guard screens.count > 1 else { return nil }
        // CG uses top-left origin; NSScreen (Cocoa) uses bottom-left.
        let primaryHeight = screens[0].frame.height
        let cocoaCenter = CGPoint(
            x: windowBounds.midX,
            y: primaryHeight - windowBounds.midY
        )
        for screen in screens {
            if screen.frame.contains(cocoaCenter) {
                return screen.localizedName
            }
        }
        return nil
    }

    // Implement Hashable manually since AXUIElement is not Hashable by default
    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
    
    static func == (lhs: WindowInfo, rhs: WindowInfo) -> Bool {
        return lhs.id == rhs.id
    }
}

enum MenuBarIcon: String, CaseIterable {
    case macwindow      = "macwindow"
    case rectangleStack = "rectangle.stack"
    case command        = "command"
    case squareGrid     = "square.grid.2x2"
    case arrowSwitch    = "arrow.left.arrow.right"

    var label: String {
        switch self {
        case .macwindow:      return "Window"
        case .rectangleStack: return "Stack"
        case .command:        return "Command"
        case .squareGrid:     return "Grid"
        case .arrowSwitch:    return "Switch"
        }
    }
}

enum TabSide: String, CaseIterable {
    case left, center, right
    
    var label: String {
        switch self {
        case .left: return "Left"
        case .center: return "Center"
        case .right: return "Right"
        }
    }
    
    var icon: String {
        switch self {
        case .left: return "align.horizontal.left"
        case .center: return "align.horizontal.center"
        case .right: return "align.horizontal.right"
        }
    }
}

class WindowManager: ObservableObject {
    @Published var windows: [WindowInfo] = []
    @Published var permissionGranted: Bool = false
    @Published var isSandboxed: Bool = false
    
    @Published var selection: WindowInfo.ID?
    @Published var isVisible: Bool = false
    var tabCount: Int = 0
    
    // Tab support
    @Published var windowTabs: [String: [TabInfo]] = [:]
    @Published var expandedWindows: Set<String> = []
    /// In-memory history of recently activated windows, newest first. Max 4 entries.
    @Published var recentWindows: [(id: CGWindowID, activatedAt: Date)] = []
    @Published var loadingTabs: Set<String> = []
    @Published var tabsPrefetched: Bool = false
    
    @Published var useCommandTab: Bool {
        didSet {
            UserDefaults.standard.set(useCommandTab, forKey: "useCommandTab")
            HotKeyManager.shared.updateTap()
        }
    }

    @Published var tabSide: TabSide {
        didSet {
            UserDefaults.standard.set(tabSide.rawValue, forKey: "tabSide")
        }
    }

    @Published var compactMode: Bool = UserDefaults.standard.bool(forKey: "compactMode") {
        didSet { UserDefaults.standard.set(compactMode, forKey: "compactMode") }
    }

    @Published var glassMode: Bool = UserDefaults.standard.bool(forKey: "glassMode") {
        didSet { UserDefaults.standard.set(glassMode, forKey: "glassMode") }
    }

    @Published var windowPreviewEnabled: Bool = {
        let val = UserDefaults.standard.object(forKey: "windowPreviewEnabled")
        return val == nil ? true : UserDefaults.standard.bool(forKey: "windowPreviewEnabled")
    }() {
        didSet { UserDefaults.standard.set(windowPreviewEnabled, forKey: "windowPreviewEnabled") }
    }

    @Published var onboardingCompleted: Bool {
        didSet {
            UserDefaults.standard.set(onboardingCompleted, forKey: "onboardingCompleted")
        }
    }

    @Published var launchAtLogin: Bool {
        didSet {
            do {
                if launchAtLogin {
                    try SMAppService.mainApp.register()
                } else {
                    try SMAppService.mainApp.unregister()
                }
            } catch {
                // Revert on failure
                DispatchQueue.main.async { [weak self] in
                    self?.launchAtLogin = !self!.launchAtLogin
                }
            }
        }
    }

    // Custom shortcut used when useCommandTab is false (default: Option+Tab)
    @Published var customShortcutKeyCode: Int {
        didSet {
            UserDefaults.standard.set(customShortcutKeyCode, forKey: "customShortcutKeyCode")
            HotKeyManager.shared.updateTap()
        }
    }
    @Published var customShortcutModifiers: Int {
        didSet {
            UserDefaults.standard.set(customShortcutModifiers, forKey: "customShortcutModifiers")
            HotKeyManager.shared.updateTap()
        }
    }
    @Published var customShortcutDisplay: String {
        didSet {
            UserDefaults.standard.set(customShortcutDisplay, forKey: "customShortcutDisplay")
        }
    }

    @Published var menuBarIcon: MenuBarIcon {
        didSet {
            UserDefaults.standard.set(menuBarIcon.rawValue, forKey: "menuBarIcon")
            NotificationCenter.default.post(name: .menuBarIconChanged, object: nil)
        }
    }

    @Published var hiddenAppBundleIDs: Set<String> = {
        let stored = UserDefaults.standard.stringArray(forKey: "hiddenAppBundleIDs") ?? []
        return Set(stored)
    }() {
        didSet {
            UserDefaults.standard.set(Array(hiddenAppBundleIDs), forKey: "hiddenAppBundleIDs")
        }
    }

    static let shared = WindowManager()

    var switcherWindow: NSWindow?
    var previewPanel: PreviewPanel?   // strong — WindowManager is the sole owner
    private var previewFetchTask: Task<Void, Never>?
    var settingsWindow: NSWindow?
    var onboardingWindow: NSWindow?
    private var clickOutsideMonitor: Any?

    /// True when onboarding should be skipped: already completed, or permission already granted
    /// (migration path for users who had the app before onboarding was introduced).
    var shouldSkipOnboarding: Bool {
        onboardingCompleted || AXIsProcessTrusted()
    }

    private var spaceChangeObserver: NSObjectProtocol?

    init() {
        self.useCommandTab = UserDefaults.standard.bool(forKey: "useCommandTab")
        let savedSide = UserDefaults.standard.string(forKey: "tabSide") ?? "center"
        self.tabSide = TabSide(rawValue: savedSide) ?? .center
        self.onboardingCompleted = UserDefaults.standard.bool(forKey: "onboardingCompleted")
        // Custom shortcut defaults: Option (524288) + Tab (48) = "⌥ Tab"
        let savedKeyCode = UserDefaults.standard.object(forKey: "customShortcutKeyCode") != nil
            ? UserDefaults.standard.integer(forKey: "customShortcutKeyCode") : 48
        self.customShortcutKeyCode = savedKeyCode
        let savedMods = UserDefaults.standard.object(forKey: "customShortcutModifiers") != nil
            ? UserDefaults.standard.integer(forKey: "customShortcutModifiers") : 524288
        self.customShortcutModifiers = savedMods
        self.customShortcutDisplay = UserDefaults.standard.string(forKey: "customShortcutDisplay") ?? "⌥ Tab"
        let savedIcon = UserDefaults.standard.string(forKey: "menuBarIcon") ?? ""
        self.menuBarIcon = MenuBarIcon(rawValue: savedIcon) ?? .macwindow
        self.launchAtLogin = SMAppService.mainApp.status == .enabled
        checkSandbox()
        checkPermission()

        // Re-enumerate windows when the user switches to a different Space/Desktop.
        // This ensures spaceId and isOnCurrentSpace are always up-to-date.
        spaceChangeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self, self.isVisible else { return }
            Task.detached(priority: .userInitiated) { await self.refreshWindows() }
        }
    }
    
    func setupSwitcherWindow() {
        if switcherWindow == nil {
            // Use NSPanel with .nonactivatingPanel so the overlay can receive key
            // status (and therefore keyboard/mouse events) without activating the
            // owning app.  This is critical for full-screen spaces: activating the
            // app would cause macOS to switch away from the full-screen space.
            let window = SwitcherPanel(
                contentRect: NSRect(x: 0, y: 0, width: 468, height: 568), // 380×480 content + 44pt padding each side
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            window.center()
            // CGShieldingWindowLevel() matches the tier used by the system Cmd+Tab switcher
            // and is high enough to appear above full-screen videos and dedicated full-screen spaces.
            window.level = NSWindow.Level(rawValue: Int(CGShieldingWindowLevel()))
            window.backgroundColor = .clear
            window.isOpaque = false
            window.hasShadow = false // We handle shadow in SwiftUI to avoid system artifacts
            window.appearance = NSAppearance(named: .darkAqua)
            window.hidesOnDeactivate = false // Keep visible even when app is not active
            window.isFloatingPanel = true    // Float above other windows
            window.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary]
            
            // Create the content view
            let hostingController = NSHostingController(rootView: ContentView())
            hostingController.view.layer?.backgroundColor = NSColor.clear.cgColor
            window.contentViewController = hostingController
            
            self.switcherWindow = window
        }
    }

    // Custom panel to ensure it can become key and appear over full-screen spaces.
    // NSPanel with .nonactivatingPanel allows key status without activating the app,
    // which prevents macOS from switching away from the current full-screen space.
    class SwitcherPanel: NSPanel {
        override var canBecomeKey: Bool {
            return true
        }
        
        override var canBecomeMain: Bool {
            return true
        }
    }
    
    func openSettings() {
        if settingsWindow == nil {
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 420, height: 670),
                styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView],
                backing: .buffered,
                defer: false
            )
            window.title = "TabBuddy Settings"
            window.center()
            window.isReleasedWhenClosed = false // Keep window instance alive
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.isMovableByWindowBackground = true
            window.appearance = NSAppearance(named: .darkAqua)

            let hostingController = NSHostingController(rootView: SettingsView())
            window.contentViewController = hostingController

            self.settingsWindow = window
        }

        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
        settingsWindow?.center()
    }
    
    func openOnboardingWindow() {
        if onboardingWindow == nil {
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 480, height: 580),
                styleMask: [.borderless],
                backing: .buffered,
                defer: false
            )
            window.isReleasedWhenClosed = false
            window.isMovableByWindowBackground = true
            window.backgroundColor = .clear
            window.hasShadow = true
            window.appearance = NSAppearance(named: .darkAqua)

            let hostingController = NSHostingController(rootView: OnboardingView())
            window.contentViewController = hostingController

            self.onboardingWindow = window
        }

        NSApp.activate(ignoringOtherApps: true)
        onboardingWindow?.makeKeyAndOrderFront(nil)
        onboardingWindow?.center()
    }

    func completeOnboarding() {
        onboardingCompleted = true
        onboardingWindow?.close()
        onboardingWindow = nil
        // Start intercepting Cmd+Tab now that onboarding and permission are done
        HotKeyManager.shared.start()
    }

    func checkSandbox() {
        let environment = ProcessInfo.processInfo.environment
        isSandboxed = (environment["APP_SANDBOX_CONTAINER_ID"] != nil)
    }
    
    /// Silently checks whether accessibility permission is granted and updates `permissionGranted`.
    func checkPermission() {
        PermissionManager.shared.checkAccessibility()
        permissionGranted = PermissionManager.shared.accessibilityGranted
    }

    /// Checks permission and, if not yet granted, shows the system prompt asking the user to grant access.
    func requestPermission() {
        PermissionManager.shared.requestAccessibility()
        permissionGranted = PermissionManager.shared.accessibilityGranted
    }

    /// Refresh automation permissions for all browsers (call when switcher opens or settings change).
    func refreshAutomationPermissions() {
        PermissionManager.shared.checkAllAutomationPermissions()
    }
    
    func refreshWindows() async {
        if !permissionGranted {
            // Re-check silently — never re-prompt inside the refresh loop.
            let trusted = AXIsProcessTrusted()
            await MainActor.run { self.permissionGranted = trusted }
            if !trusted { return }
        }
        guard permissionGranted else { return }
        
        var newWindows: [WindowInfo] = []
        let runningApps = NSWorkspace.shared.runningApplications
        let myPID = ProcessInfo.processInfo.processIdentifier
        
        // Map PID → RunningApplication for quick lookup (regular apps only)
        var appsByPID: [pid_t: NSRunningApplication] = [:]
        for app in runningApps where app.activationPolicy == .regular && app.processIdentifier != myPID {
            appsByPID[app.processIdentifier] = app
        }
        
        // ── Step 0: Determine which CG window IDs are on the CURRENT Space ──
        // .optionOnScreenOnly returns only windows visible on the active Space.
        let onScreenList = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        var onScreenCGIDs = Set<CGWindowID>()
        for entry in onScreenList {
            if let wid = entry[kCGWindowNumber as String] as? CGWindowID { onScreenCGIDs.insert(wid) }
        }

        // ── Step 1: Build CGWindowList index (layer-0, non-zero alpha, regular apps) ──
        let cgWindowList = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        
        // Keep only layer-0, visible, regular-app entries
        struct CGEntry {
            let windowID: CGWindowID
            let pid: pid_t
            let title: String
            let bounds: CGRect
            /// 1-based front-to-back z-order index among same-PID windows.
            /// CGWindowListCopyWindowInfo returns windows in z-order, so the first
            /// qualifying window for a PID gets zOrder=1, next gets 2, etc.
            /// This matches AppleScript's 1-based window index.
            let zOrder: Int
        }

        var cgEntriesByPID: [pid_t: [CGEntry]] = [:]
        var allCGEntries: [CGWindowID: CGEntry] = [:]
        var perPIDZOrder: [pid_t: Int] = [:]

        for entry in cgWindowList {
            guard let layer = entry[kCGWindowLayer as String] as? Int, layer == 0,
                  let pid = entry[kCGWindowOwnerPID as String] as? pid_t,
                  appsByPID[pid] != nil else { continue }

            // Skip invisible windows
            if let alpha = entry[kCGWindowAlpha as String] as? Double, alpha < 0.01 { continue }

            let windowID = entry[kCGWindowNumber as String] as? CGWindowID ?? 0
            guard windowID != 0 else { continue }

            let title = entry[kCGWindowName as String] as? String ?? ""
            let boundsDict = entry[kCGWindowBounds as String] as? [String: Any]
            let bounds = boundsDict.flatMap { CGRect(dictionaryRepresentation: $0 as CFDictionary) } ?? .zero

            // Skip tiny windows (status-bar items, invisible helpers)
            if bounds.width < 100 || bounds.height < 100 { continue }

            let zOrder = (perPIDZOrder[pid] ?? 0) + 1
            perPIDZOrder[pid] = zOrder
            let cg = CGEntry(windowID: windowID, pid: pid, title: title, bounds: bounds, zOrder: zOrder)
            cgEntriesByPID[pid, default: []].append(cg)
            allCGEntries[windowID] = cg
        }
        
        // ── Step 2: AX windows → primary, accurate list (current space) ──
        var matchedCGWindowIDs = Set<CGWindowID>()   // CG IDs already claimed by an AX window
        var seenWindowIDs = Set<String>()            // Final window IDs to prevent duplicates
        
        for (pid, app) in appsByPID {
            let axApp = AXUIElementCreateApplication(pid)
            var windowsRef: CFTypeRef?
            let result = AXUIElementCopyAttributeValue(axApp, kAXWindowsAttribute as CFString, &windowsRef)
            guard result == .success, let axWindows = windowsRef as? [AXUIElement] else { continue }
            
            for axWin in axWindows {
                // Only real windows
                var roleRef: CFTypeRef?
                AXUIElementCopyAttributeValue(axWin, kAXRoleAttribute as CFString, &roleRef)
                if (roleRef as? String) != "AXWindow" { continue }
                
                // Skip floating panels & system dialogs
                var subRoleRef: CFTypeRef?
                AXUIElementCopyAttributeValue(axWin, kAXSubroleAttribute as CFString, &subRoleRef)
                let subRole = subRoleRef as? String ?? ""
                if subRole == "AXSystemDialog" || subRole == "AXFloatingWindow" { continue }

                // Skip minimized windows — they don't appear as visible CG windows and
                // clutter the switcher when an app has many minimized sessions.
                var minimizedRef: CFTypeRef?
                AXUIElementCopyAttributeValue(axWin, kAXMinimizedAttribute as CFString, &minimizedRef)
                if (minimizedRef as? Bool) == true { continue }

                // Title
                var titleRef: CFTypeRef?
                AXUIElementCopyAttributeValue(axWin, kAXTitleAttribute as CFString, &titleRef)
                let title = (titleRef as? String) ?? ""
                
                // Direct AX→CG mapping via private API — unambiguous and works across spaces.
                // Resolved BEFORE the size check so we can use CG bounds as fallback
                // for windows on other Spaces where AX may not report position/size.
                var matchedCGID: CGWindowID = 0
                if _AXUIElementGetWindow(axWin, &matchedCGID) == .success && matchedCGID != 0 {
                    matchedCGWindowIDs.insert(matchedCGID)
                }

                // Position & Size
                var posValue: CFTypeRef?
                var sizeValue: CFTypeRef?
                AXUIElementCopyAttributeValue(axWin, kAXPositionAttribute as CFString, &posValue)
                AXUIElementCopyAttributeValue(axWin, kAXSizeAttribute as CFString, &sizeValue)
                
                var pos = CGPoint.zero
                var size = CGSize.zero
                if let pv = posValue, CFGetTypeID(pv) == AXValueGetTypeID() {
                    AXValueGetValue(pv as! AXValue, .cgPoint, &pos)
                }
                if let sv = sizeValue, CFGetTypeID(sv) == AXValueGetTypeID() {
                    AXValueGetValue(sv as! AXValue, .cgSize, &size)
                }

                // For windows on other Spaces, AX may fail to report position/size
                // or report small/incorrect values. Fall back to CG bounds when available.
                if (size.width < 100 || size.height < 100), matchedCGID != 0, let cgEntry = allCGEntries[matchedCGID] {
                    pos = cgEntry.bounds.origin
                    size = cgEntry.bounds.size
                }
                
                if size.width < 100 || size.height < 100 { continue }
                
                // Falls back to position/size heuristic only when the private API fails.
                if matchedCGID == 0, let cgEntries = cgEntriesByPID[pid] {
                    // Fallback: position/size heuristic
                    for cg in cgEntries where !matchedCGWindowIDs.contains(cg.windowID) {
                        if abs(cg.bounds.origin.x - pos.x) < 3 &&
                           abs(cg.bounds.origin.y - pos.y) < 3 &&
                           abs(cg.bounds.width - size.width) < 3 &&
                           abs(cg.bounds.height - size.height) < 3 {
                            matchedCGID = cg.windowID
                            matchedCGWindowIDs.insert(cg.windowID)
                            break
                        }
                    }
                    // Title-based fallback for windows on other spaces where positions may be identical.
                    if matchedCGID == 0 && !title.isEmpty {
                        for cg in cgEntries where !matchedCGWindowIDs.contains(cg.windowID) {
                            let ct = cg.title
                            if !ct.isEmpty && (ct == title || title.hasPrefix(ct + " — ") || title.hasPrefix(ct + " - ")) {
                                matchedCGID = cg.windowID
                                matchedCGWindowIDs.insert(cg.windowID)
                                break
                            }
                        }
                    }
                }
                
                let displayTitle = title.isEmpty ? (app.localizedName ?? "Window") : title
                let id = matchedCGID != 0
                    ? "\(pid)-\(matchedCGID)"
                    : "\(pid)-\(displayTitle)-\(Int(pos.x))-\(Int(pos.y))"

                // Dedup by final ID (prevents the same window appearing twice)
                if seenWindowIDs.contains(id) { continue }
                seenWindowIDs.insert(id)

                let onCurrentSpace = matchedCGID != 0 ? onScreenCGIDs.contains(matchedCGID) : true
                let windowSpaceId = matchedCGID != 0 ? spaceForWindow(matchedCGID) : nil

                // Detect fullscreen via AX
                var fullscreenRef: CFTypeRef?
                AXUIElementCopyAttributeValue(axWin, "AXFullScreen" as CFString, &fullscreenRef)
                let isFullscreen = (fullscreenRef as? Bool) == true

                newWindows.append(WindowInfo(
                    id: id,
                    appName: app.localizedName ?? "Unknown",
                    windowTitle: displayTitle,
                    appIcon: app.icon,
                    processID: pid,
                    bundleIdentifier: app.bundleIdentifier,
                    axWindow: axWin,
                    cgWindowID: matchedCGID,
                    windowBounds: CGRect(origin: pos, size: size),
                    isOnCurrentSpace: onCurrentSpace,
                    windowIndex: matchedCGID != 0 ? allCGEntries[matchedCGID]?.zOrder : nil,
                    spaceId: windowSpaceId,
                    isMinimized: false,
                    isFullscreen: isFullscreen
                ))
            }
        }
        
        // ── Step 3: Add windows from OTHER spaces (CG-only, not matched to any AX window) ──
        // Each entry has a unique windowID. Windows not in matchedCGWindowIDs are definitively
        // distinct from any AX window already captured (including same-titled windows on other spaces).

        // Group unmatched CG entries by PID.
        var cgCandidatesByPID: [pid_t: [CGEntry]] = [:]
        for (windowID, cg) in allCGEntries {
            if matchedCGWindowIDs.contains(windowID) { continue }
            cgCandidatesByPID[cg.pid, default: []].append(cg)
        }

        // Build a quick lookup of AX windows by PID for title resolution of CG-only entries.
        var axWindowsByPID: [pid_t: [AXUIElement]] = [:]
        for (pid, _) in cgCandidatesByPID {
            let axApp = AXUIElementCreateApplication(pid)
            var windowsRef: CFTypeRef?
            if AXUIElementCopyAttributeValue(axApp, kAXWindowsAttribute as CFString, &windowsRef) == .success,
               let axWindows = windowsRef as? [AXUIElement] {
                axWindowsByPID[pid] = axWindows
            }
        }

        // Track which PIDs already have windows from the AX pass (Step 2).
        var pidsWithAXWindows = Set<pid_t>()
        for w in newWindows { pidsWithAXWindows.insert(w.processID) }

        for (pid, candidates) in cgCandidatesByPID {
            guard let app = appsByPID[pid] else { continue }
            let appName = app.localizedName ?? ""

            // These CG entries are already confirmed NOT in matchedCGWindowIDs, so they
            // represent windows the AX pass did not capture (typically windows on other spaces).
            // Sort largest-first so the "real" window floats above backing stores.
            let filtered = candidates
                .sorted { ($0.bounds.width * $0.bounds.height) > ($1.bounds.width * $1.bounds.height) }

            for cg in filtered {
                let id = "\(pid)-\(cg.windowID)"
                // Prevent duplicate IDs
                if seenWindowIDs.contains(id) { continue }

                // Try to resolve the title and AX handle via the CG window ID
                var resolvedTitle = cg.title
                var resolvedAX: AXUIElement? = nil

                if let axWindows = axWindowsByPID[pid] {
                    for axWin in axWindows {
                        var wid: CGWindowID = 0
                        if _AXUIElementGetWindow(axWin, &wid) == .success && wid == cg.windowID {
                            resolvedAX = axWin
                            // Get the real title from AX if CG title was empty
                            if resolvedTitle.isEmpty {
                                var titleRef: CFTypeRef?
                                AXUIElementCopyAttributeValue(axWin, kAXTitleAttribute as CFString, &titleRef)
                                resolvedTitle = (titleRef as? String) ?? ""
                            }
                            break
                        }
                    }
                }

                // If no AX handle could be resolved, this CG window might be:
                // (a) a backing store / rendering surface / helper — skip these, OR
                // (b) a real window on another Space that AX didn't enumerate
                //     (kAXWindowsAttribute can miss other-Space windows on some macOS versions).
                // Allow the window through if it has a valid Space ID or a non-empty CG title.
                if resolvedAX == nil {
                    let cgSpaceId = spaceForWindow(cg.windowID)
                    let hasCGTitle = !cg.title.isEmpty && cg.title != appName
                    if cgSpaceId == nil && !hasCGTitle { continue }
                }
                let hasMeaningfulTitle = !resolvedTitle.isEmpty && resolvedTitle != appName
                if !hasMeaningfulTitle {
                    if pidsWithAXWindows.contains(pid)
                        && !TabProvider.shared.supportsTabs(appName: appName, bundleIdentifier: app.bundleIdentifier) { continue }
                }

                let displayTitle = resolvedTitle.isEmpty ? (appName.isEmpty ? "Window" : appName) : resolvedTitle

                seenWindowIDs.insert(id)

                // Detect fullscreen from resolved AX element if available
                var cgFullscreen = false
                if let ax = resolvedAX {
                    var fsRef: CFTypeRef?
                    AXUIElementCopyAttributeValue(ax, "AXFullScreen" as CFString, &fsRef)
                    cgFullscreen = (fsRef as? Bool) == true
                }

                newWindows.append(WindowInfo(
                    id: id,
                    appName: app.localizedName ?? "Unknown",
                    windowTitle: displayTitle,
                    appIcon: app.icon,
                    processID: pid,
                    bundleIdentifier: app.bundleIdentifier,
                    axWindow: resolvedAX,
                    cgWindowID: cg.windowID,
                    windowBounds: cg.bounds,
                    isOnCurrentSpace: onScreenCGIDs.contains(cg.windowID),
                    windowIndex: cg.zOrder,
                    spaceId: spaceForWindow(cg.windowID),
                    isMinimized: false,
                    isFullscreen: cgFullscreen
                ))
            }
        }

        // ── Step 4: Collapse native macOS tabbed windows ──
        // Apps using native window tabs (NSWindow.tab) expose each tab as its
        // own AXWindow / CG window, but they all share the exact same on-screen
        // frame.  Group by (PID, bounds) and keep one representative per group.
        do {
            var tabbedGroups: [String: [Int]] = [:]
            for (idx, w) in newWindows.enumerated() {
                let b = w.windowBounds
                guard b.width >= 100 && b.height >= 100 else { continue }
                // Include spaceId in the key so windows on DIFFERENT virtual desktops
                // are never collapsed together — they share bounds but are distinct windows.
                let spaceKey = w.spaceId.map { String($0) } ?? (w.isOnCurrentSpace ? "cur" : "oth-\(w.cgWindowID ?? 0)")
                let key = "\(w.processID)-\(spaceKey)-\(Int(b.origin.x))-\(Int(b.origin.y))-\(Int(b.width))-\(Int(b.height))"
                tabbedGroups[key, default: []].append(idx)
            }

            var indicesToRemove = Set<Int>()
            for (_, indices) in tabbedGroups where indices.count > 1 {
                // Prefer the window on the current space; otherwise keep the first.
                let sorted = indices.sorted()
                let keeper = sorted.first(where: { newWindows[$0].isOnCurrentSpace }) ?? sorted[0]
                for idx in sorted where idx != keeper {
                    indicesToRemove.insert(idx)
                }
            }

            if !indicesToRemove.isEmpty {
                print("[WindowManager] Collapsing \(indicesToRemove.count) native-tab windows into their tab groups")
                newWindows = newWindows.enumerated()
                    .filter { !indicesToRemove.contains($0.offset) }
                    .map(\.element)
            }
        }

        // ── Step 5: Recompute windowIndex based only on final real windows ──
        // allCGEntries.zOrder counts ALL qualifying CG windows (including browser
        // chrome helpers/overlays). AppleScript only enumerates real app windows.
        // Re-rank by PID using the raw CG z-order among windows that survived into
        // our final list, giving an accurate 1-based index that matches AppleScript.
        do {
            var pidEntries: [pid_t: [(rawZOrder: Int, arrayIdx: Int)]] = [:]
            for (i, w) in newWindows.enumerated() {
                guard let cgID = w.cgWindowID, let cge = allCGEntries[cgID] else { continue }
                pidEntries[w.processID, default: []].append((cge.zOrder, i))
            }
            for (_, entries) in pidEntries {
                let sorted = entries.sorted { $0.rawZOrder < $1.rawZOrder }
                for (rank, entry) in sorted.enumerated() {
                    let w = newWindows[entry.arrayIdx]
                    newWindows[entry.arrayIdx] = WindowInfo(
                        id: w.id, appName: w.appName, windowTitle: w.windowTitle,
                        appIcon: w.appIcon, processID: w.processID,
                        bundleIdentifier: w.bundleIdentifier,
                        axWindow: w.axWindow, cgWindowID: w.cgWindowID,
                        windowBounds: w.windowBounds, isOnCurrentSpace: w.isOnCurrentSpace,
                        windowIndex: rank + 1,
                        spaceId: w.spaceId, isMinimized: w.isMinimized,
                        isFullscreen: w.isFullscreen
                    )
                }
            }
        }

        let newIDs = newWindows.map(\.id)
        await MainActor.run {
            // Only re-render and re-prefetch tabs if the window set actually changed.
            guard newIDs != self.windows.map(\.id) else { return }
            self.windows = newWindows.filter { w in
                guard let bid = w.bundleIdentifier else { return true }
                return !self.hiddenAppBundleIDs.contains(bid)
            }
            // Prune recent entries for windows that no longer exist
            let liveIDs = Set(self.windows.compactMap(\.cgWindowID))
            self.recentWindows = self.recentWindows.filter { liveIDs.contains($0.id) }
            WindowPreviewCache.shared.invalidate()
            self.prefetchTabs()
        }
    }
    
    // MARK: - Window Display Subtitles

    /// Computes a meaningful display subtitle for a window.
    /// For apps with multiple windows sharing the same (or empty) clean title,
    /// returns differentiating info like screen name, desktop, and/or window number.
    func displaySubtitle(for window: WindowInfo) -> String {
        let cleanTitle = window.cleanTitle
        let siblings = windows.filter { $0.appName == window.appName }

        // Build location tag: "Desktop N" or "Other Desktop" and/or screen name
        var locationParts: [String] = []
        if !window.isOnCurrentSpace {
            if let sid = window.spaceId {
                locationParts.append("Desktop \(sid)")
            } else {
                locationParts.append("Other Desktop")
            }
        }
        if let screenName = window.screenDescription() { locationParts.append(screenName) }
        let locationTag = locationParts.joined(separator: " · ")

        // Single window for this app → use clean title + location
        guard siblings.count > 1 else {
            if cleanTitle.isEmpty { return locationTag }
            if locationTag.isEmpty { return cleanTitle }
            return "\(cleanTitle) — \(locationTag)"
        }

        // If this window's cleanTitle is unique among siblings, just append location
        if !cleanTitle.isEmpty {
            let sameCleanTitle = siblings.filter { $0.cleanTitle == cleanTitle }
            if sameCleanTitle.count == 1 {
                if locationTag.isEmpty { return cleanTitle }
                return "\(cleanTitle) — \(locationTag)"
            }
        }

        // Group siblings with same cleanTitle and sort for stable numbering
        let sameTitleSiblings = siblings
            .filter { $0.cleanTitle == cleanTitle }
            .sorted { $0.id < $1.id }

        guard let myIndex = sameTitleSiblings.firstIndex(where: { $0.id == window.id }) else {
            return cleanTitle
        }

        let windowNumber = myIndex + 1

        // Try to disambiguate by location alone first
        if !locationTag.isEmpty {
            let onSameLocation = sameTitleSiblings.filter {
                var parts: [String] = []
                if !$0.isOnCurrentSpace { parts.append("Other Desktop") }
                if let s = $0.screenDescription() { parts.append(s) }
                return parts.joined(separator: " · ") == locationTag
            }
            if onSameLocation.count == 1 {
                return cleanTitle.isEmpty ? locationTag : "\(cleanTitle) — \(locationTag)"
            }
            return cleanTitle.isEmpty
                ? "\(locationTag) · Window \(windowNumber)"
                : "\(cleanTitle) — \(locationTag) · \(windowNumber)"
        }

        // Fallback: just number them
        return cleanTitle.isEmpty
            ? "Window \(windowNumber)"
            : "\(cleanTitle) · \(windowNumber)"
    }

    // MARK: - Tab Support
    
    func toggleExpansion(for window: WindowInfo) {
        if expandedWindows.contains(window.id) {
            expandedWindows.remove(window.id)
        } else {
            expandedWindows.insert(window.id)
            loadTabsIfNeeded(for: window)
        }
    }
    
    func loadTabsIfNeeded(for window: WindowInfo) {
        guard windowTabs[window.id] == nil else { return }
        loadingTabs.insert(window.id)
        let windowSpaceId = window.spaceId

        TabProvider.shared.fetchTabs(for: window) { [weak self] tabs in
            guard let self = self else { return }
            // Propagate spaceId from parent window to all tabs
            let stampedTabs = tabs.map { tab in
                TabInfo(
                    id: tab.id, title: tab.title, url: tab.url,
                    index: tab.index, isActive: tab.isActive,
                    axElement: tab.axElement, spaceId: windowSpaceId
                )
            }
            self.windowTabs[window.id] = stampedTabs
            self.loadingTabs.remove(window.id)
        }
    }
    
    func activateTab(_ tab: TabInfo, in window: WindowInfo) {
        // Stamp recency before any async work — called on main thread from tap gesture.
        TabRecencyStore.shared.stamp(url: tab.url)

        let axWin: AXUIElement?
        if let stored = window.axWindow {
            axWin = stored
        } else if let cgID = window.cgWindowID, cgID != 0 {
            axWin = resolveAXWindow(pid: window.processID, cgWindowID: cgID)
        } else {
            axWin = nil
        }

        let performTabSwitch = {
            TabProvider.shared.activateTab(tab, in: window)
        }
        
        if let ax = axWin {
            var minimizedRef: CFTypeRef?
            AXUIElementCopyAttributeValue(ax, kAXMinimizedAttribute as CFString, &minimizedRef)
            if (minimizedRef as? Bool) == true {
                AXUIElementSetAttributeValue(ax, kAXMinimizedAttribute as CFString, false as CFTypeRef)
            }

            AXUIElementPerformAction(ax, kAXRaiseAction as CFString)

            if !window.isOnCurrentSpace {
                if let app = NSRunningApplication(processIdentifier: window.processID) {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                        AXUIElementPerformAction(ax, kAXRaiseAction as CFString)
                        app.activate(options: [])
                        performTabSwitch()
                    }
                } else {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                        performTabSwitch()
                    }
                }
            } else {
                performTabSwitch()
            }
        } else {
            performTabSwitch()
        }

        if let app = NSRunningApplication(processIdentifier: window.processID) {
            app.activate(options: [])
        }
        
        DispatchQueue.main.async {
            self.isVisible = false
            self.switcherWindow?.orderOut(nil)
            self.previewPanel?.hide()
            self.stopClickOutsideMonitor()
        }
    }

    /// Prefetch tabs for all supported apps in the background.
    private func prefetchTabs() {
        windowTabs.removeAll()
        expandedWindows.removeAll()
        loadingTabs.removeAll()
        tabsPrefetched = false
        
        let supportedWindows = windows.filter { TabProvider.shared.supportsTabs(appName: $0.appName) }
        print("[WindowManager] prefetchTabs: \(supportedWindows.count) supported windows out of \(windows.count) total")
        for w in supportedWindows {
            print("[WindowManager]   - \(w.appName): '\(w.windowTitle)' hasAX=\(w.axWindow != nil)")
        }
        guard !supportedWindows.isEmpty else {
            tabsPrefetched = true
            return
        }
        
        let group = DispatchGroup()
        var results: [(String, [TabInfo])] = []
        let lock = NSLock()
        
        for window in supportedWindows {
            group.enter()
            let windowSpaceId = window.spaceId
            TabProvider.shared.fetchTabs(for: window) { tabs in
                // Propagate the parent window's spaceId to all its tabs
                let stampedTabs = tabs.map { tab in
                    TabInfo(
                        id: tab.id, title: tab.title, url: tab.url,
                        index: tab.index, isActive: tab.isActive,
                        axElement: tab.axElement, spaceId: windowSpaceId
                    )
                }
                lock.lock()
                results.append((window.id, stampedTabs))
                lock.unlock()
                group.leave()
            }
        }

        group.notify(queue: .main) { [weak self] in
            guard let self = self else { return }
            for (id, tabs) in results {
                self.windowTabs[id] = tabs
                print("[WindowManager] prefetch result: id=\(id) tabs=\(tabs.count)")
            }
            self.tabsPrefetched = true
            print("[WindowManager] prefetchTabs complete. Total entries: \(self.windowTabs.count)")
        }
    }
    
    // MARK: - Window Activation

    /// Returns the AXUIElement whose underlying CG window ID matches `cgWindowID`.
    /// Uses the private _AXUIElementGetWindow to compare IDs, avoiding ambiguity when
    /// multiple windows share the same title or screen position.
    private func resolveAXWindow(pid: pid_t, cgWindowID: CGWindowID) -> AXUIElement? {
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

    private func unminimizeIfNeeded(_ axWindow: AXUIElement) {
        var minimizedRef: CFTypeRef?
        AXUIElementCopyAttributeValue(axWindow, kAXMinimizedAttribute as CFString, &minimizedRef)
        if (minimizedRef as? Bool) == true {
            AXUIElementSetAttributeValue(axWindow, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
        }
    }

    /// Raises and focuses an AX window using multiple focus mechanisms because
    /// different apps/spaces respond to different attributes/actions.
    private func focusAXWindow(_ axWindow: AXUIElement, pid: pid_t) {
        unminimizeIfNeeded(axWindow)
        AXUIElementPerformAction(axWindow, kAXRaiseAction as CFString)
        AXUIElementSetAttributeValue(axWindow, kAXMainAttribute as CFString, kCFBooleanTrue)

        let axApp = AXUIElementCreateApplication(pid)
        AXUIElementSetAttributeValue(axApp, kAXFocusedWindowAttribute as CFString, axWindow)
        AXUIElementSetAttributeValue(axApp, kAXFrontmostAttribute as CFString, kCFBooleanTrue)
    }

    @MainActor
    func showWindowPreview(for window: WindowInfo, anchorRect: NSRect) {
        guard windowPreviewEnabled else { return }
        previewFetchTask?.cancel()
        if previewPanel == nil { previewPanel = PreviewPanel() }
        previewPanel?.showPreview(image: nil, anchorRect: anchorRect, side: tabSide)
        guard let wid = window.cgWindowID else { return }
        previewFetchTask = Task {
            let img = await WindowPreviewCache.shared.preview(for: wid)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                self.previewPanel?.showPreview(image: img, anchorRect: anchorRect, side: self.tabSide)
            }
        }
    }

    @MainActor
    func hideWindowPreview() {
        previewFetchTask?.cancel()
        previewFetchTask = nil
        previewPanel?.hide()
    }

    @MainActor
    func activateWindow(_ window: WindowInfo) {
        // Record in recency history (only if window has a stable CGWindowID)
        if let wid = window.cgWindowID {
            recentWindows.removeAll { $0.id == wid }
            recentWindows.insert((id: wid, activatedAt: Date()), at: 0)
            if recentWindows.count > 4 { recentWindows = Array(recentWindows.prefix(4)) }
        }
        let app = NSRunningApplication(processIdentifier: window.processID)
        let activationOptions: NSApplication.ActivationOptions = window.isOnCurrentSpace
            ? []
            : [.activateAllWindows]
        let retryDelays: [TimeInterval] = window.isOnCurrentSpace ? [] : [0.08, 0.20, 0.35]

        func resolveTargetAXWindow() -> AXUIElement? {
            if let stored = window.axWindow { return stored }
            guard let cgID = window.cgWindowID, cgID != 0 else { return nil }
            return resolveAXWindow(pid: window.processID, cgWindowID: cgID)
        }

        func attemptActivation(remainingRetries: ArraySlice<TimeInterval>) {
            // Activate first so AX can expose windows that were previously hidden
            // while the app lived on another Space.
            if activationOptions.isEmpty {
                _ = app?.activate()
            } else {
                app?.activate(options: activationOptions)
            }

            let resolvedAXWindow = resolveTargetAXWindow()
            if let axWindow = resolvedAXWindow {
                focusAXWindow(axWindow, pid: window.processID)
                if activationOptions.isEmpty {
                    _ = app?.activate()
                } else {
                    app?.activate(options: activationOptions)
                }
            }

            guard let nextDelay = remainingRetries.first else { return }
            let shouldRetry = !window.isOnCurrentSpace || resolvedAXWindow == nil
            guard shouldRetry else { return }

            DispatchQueue.main.asyncAfter(deadline: .now() + nextDelay) {
                attemptActivation(remainingRetries: remainingRetries.dropFirst())
            }
        }

        attemptActivation(remainingRetries: retryDelays[...])

        DispatchQueue.main.async {
            self.isVisible = false
            self.switcherWindow?.orderOut(nil)
            self.previewPanel?.hide()
            self.stopClickOutsideMonitor()
        }
    }

    /// Closes the currently selected window via AXCloseButton.
    /// AX IPC calls run in Task.detached (off main thread) to avoid UI freeze.
    func closeSelectedWindow() {
        guard let id = selection,
              let window = windows.first(where: { $0.id == id }) else { return }

        let pid = window.processID
        let title = window.windowTitle

        Task.detached {
            let axApp = AXUIElementCreateApplication(pid)
            var windowsRef: CFTypeRef?
            guard AXUIElementCopyAttributeValue(axApp, kAXWindowsAttribute as CFString, &windowsRef) == .success,
                  let axWindows = windowsRef as? [AXUIElement] else {
                await MainActor.run { NSSound.beep() }
                return
            }

            var matched: AXUIElement?
            for axWin in axWindows {
                var titleRef: CFTypeRef?
                if AXUIElementCopyAttributeValue(axWin, kAXTitleAttribute as CFString, &titleRef) == .success,
                   (titleRef as? String) == title {
                    matched = axWin; break
                }
            }
            guard let axWin = matched else { await MainActor.run { NSSound.beep() }; return }

            var closeRef: CFTypeRef?
            guard AXUIElementCopyAttributeValue(axWin, kAXCloseButtonAttribute as CFString, &closeRef) == .success,
                  closeRef != nil else {
                await MainActor.run { NSSound.beep() }
                return
            }
            // AX always returns AXUIElement for kAXCloseButtonAttribute; non-nil verified above
            let closeBtn = closeRef as! AXUIElement

            guard AXUIElementPerformAction(closeBtn, kAXPressAction as CFString) == .success else {
                await MainActor.run { NSSound.beep() }
                return
            }

            await MainActor.run {
                guard let idx = self.windows.firstIndex(where: { $0.id == id }) else { return }
                self.windows.remove(at: idx)
                self.selection = self.windows.isEmpty ? nil : self.windows[min(idx, self.windows.count - 1)].id
            }
        }
    }

    func selectNext() {
        guard !windows.isEmpty else { return }
        
        tabCount += 1
        
        if let current = selection, let index = windows.firstIndex(where: { $0.id == current }) {
            let nextIndex = (index + 1) % windows.count
            selection = windows[nextIndex].id
        } else {
            selection = windows.first?.id
        }
    }
    
    func selectPrevious() {
        guard !windows.isEmpty else { return }
        
        if let current = selection, let index = windows.firstIndex(where: { $0.id == current }) {
            let prevIndex = (index - 1 + windows.count) % windows.count
            selection = windows[prevIndex].id
        } else {
            selection = windows.last?.id
        }
    }
    
    private func positionSwitcherWindow() {
        guard let window = switcherWindow else { return }
        // Use the screen under the mouse cursor — this is always the active full-screen space
        // when the user triggers the hotkey. Fall back to the main screen if needed.
        let mouseLocation = NSEvent.mouseLocation
        let screen = NSScreen.screens.first(where: { NSMouseInRect(mouseLocation, $0.frame, false) })
            ?? NSScreen.main
            ?? NSScreen.screens.first
        guard let screen = screen else {
            switcherWindow?.center()
            return
        }
        // Use frame (not visibleFrame) so we center correctly on full-screen spaces
        // where the menu bar is hidden and visibleFrame would mis-position the window.
        let screenFrame = screen.frame

        // Content size (matches SwiftUI .frame)
        let contentW: CGFloat = 380
        let contentH: CGFloat = 480
        let shadowPad: CGFloat = 44  // space around content for shadow rendering

        // For left/right, drop the shadow-pad on the edge side so the panel sits
        // flush against the screen border with no gap.
        let windowWidth: CGFloat
        let windowHeight: CGFloat = contentH + shadowPad * 2
        let origin: CGPoint

        switch tabSide {
        case .left:
            windowWidth = contentW + shadowPad          // no left pad
            let y = screenFrame.minY + (screenFrame.height - windowHeight) / 2
            origin = CGPoint(x: screenFrame.minX, y: y)
        case .right:
            windowWidth = contentW + shadowPad          // no right pad
            let y = screenFrame.minY + (screenFrame.height - windowHeight) / 2
            origin = CGPoint(x: screenFrame.maxX - windowWidth, y: y)
        case .center:
            windowWidth = contentW + shadowPad * 2
            let x = screenFrame.minX + (screenFrame.width - windowWidth) / 2
            let y = screenFrame.minY + (screenFrame.height - windowHeight) / 2
            origin = CGPoint(x: x, y: y)
        }

        window.setFrame(NSRect(origin: origin, size: CGSize(width: windowWidth, height: windowHeight)), display: true, animate: false)
    }
    
    func toggleVisibility() {
        if isVisible {
            isVisible = false
            switcherWindow?.orderOut(nil)
            previewPanel?.hide()
            tabCount = 0
            stopClickOutsideMonitor()
        } else {
            // Lazy load switcher window
            if switcherWindow == nil {
                setupSwitcherWindow()
            }
            
            // Always re-check permission + sandbox before showing
            checkSandbox()
            checkPermission()
            isVisible = true
            Task.detached(priority: .userInitiated) { await self.refreshWindows() }
            tabCount = 1 // Initial open counts as 1
            
            // Show the window and position based on tabSide preference.
            // We use orderFrontRegardless() instead of NSApp.activate + makeKeyAndOrderFront
            // because activating the app can cause macOS to switch away from a full-screen
            // space.  The non-activating panel can become key without activation.
            positionSwitcherWindow()
            switcherWindow?.orderFrontRegardless()
            // Re-assert the level after ordering front — some macOS versions reset it.
            switcherWindow?.level = NSWindow.Level(rawValue: Int(CGShieldingWindowLevel()))
            switcherWindow?.makeKey()
            startClickOutsideMonitor()

            // Select second window (previous app) by default if available
            // If the user wants "quick switch" to previous app, they expect the second item to be selected.
            // But if they want to "search", maybe first item is better?
            // Standard macOS Cmd+Tab selects the second item initially.
            // Let's stick to standard behavior: Select second item.
            if windows.count > 1 {
                selection = windows[1].id
            } else {
                selection = windows.first?.id
            }
        }
    }

    private func startClickOutsideMonitor() {
        guard clickOutsideMonitor == nil else { return }
        clickOutsideMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            guard let self, let window = self.switcherWindow, self.isVisible else { return }
            let clickPoint = NSEvent.mouseLocation
            if !NSPointInRect(clickPoint, window.frame) {
                DispatchQueue.main.async { self.toggleVisibility() }
            }
        }
    }

    private func stopClickOutsideMonitor() {
        if let monitor = clickOutsideMonitor {
            NSEvent.removeMonitor(monitor)
            clickOutsideMonitor = nil
        }
    }
}

extension Notification.Name {
    static let menuBarIconChanged = Notification.Name("menuBarIconChanged")
}
