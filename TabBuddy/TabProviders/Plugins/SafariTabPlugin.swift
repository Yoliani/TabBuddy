// TabBuddy/TabProviders/Plugins/SafariTabPlugin.swift
//
// Handles Safari, Safari Technology Preview, and Orion (WebKit family).
// Primary strategy: AppleScript. Fallback: AX API.
import AppKit

struct SafariTabPlugin: TabProviderPlugin {
    let bundleIdentifier: String
    let displayName: String

    func fetchTabs(for window: WindowInfo) async throws -> [TabInfo] {
        return await withCheckedContinuation { cont in
            DispatchQueue.global(qos: .userInitiated).async {
                if !PermissionManager.shared.isAutomationAvailable(for: window.bundleIdentifier) {
                    print("[SafariTabPlugin] \(window.appName): Automation denied, using AX fallback")
                    cont.resume(returning: fetchBrowserTabsViaAX(for: window))
                    return
                }
                let tabs = fetchViaSafariAppleScript(window: window)
                if !tabs.isEmpty { cont.resume(returning: tabs); return }
                print("[SafariTabPlugin] \(window.appName): AppleScript empty, trying AX fallback")
                cont.resume(returning: fetchBrowserTabsViaAX(for: window))
            }
        }
    }
}

private func fetchViaSafariAppleScript(window: WindowInfo) -> [TabInfo] {
    let appName = window.appName
    let script = """
    tell application "\(appName)"
        set d to (ASCII character 9)
        set n to (ASCII character 10)
        set output to ""
        set wCount to count of windows
        repeat with wIdx from 1 to wCount
            set w to window wIdx
            try
                set wName to name of w
                set tabIdx to 1
                set activeTab to current tab of w
                repeat with t in tabs of w
                    set tabTitle to name of t
                    set tabURL to URL of t
                    set isActive to (t is equal to activeTab)
                    set output to output & tabTitle & d & tabURL & d & tabIdx & d & isActive & d & wIdx & d & wName & n
                    set tabIdx to tabIdx + 1
                end repeat
            end try
        end repeat
        return output
    end tell
    """
    let result = runAppleScript(script)
    return parseTabOutput(result, windowId: window.id, windowTitle: window.windowTitle,
                          appName: window.appName, windowIndex: window.windowIndex)
}
