// TabBuddy/TabProviders/Plugins/ChromiumTabPlugin.swift
//
// Handles all Chromium-family browsers (Chrome, Brave, Edge, Arc, Vivaldi, Opera, Dia, …).
// Primary strategy: AppleScript. Fallback: AX API.
import AppKit

struct ChromiumTabPlugin: TabProviderPlugin {
    let bundleIdentifier: String
    let displayName: String

    func fetchTabs(for window: WindowInfo) async throws -> [TabInfo] {
        return await withCheckedContinuation { cont in
            DispatchQueue.global(qos: .userInitiated).async {
                if !PermissionManager.shared.isAutomationAvailable(for: window.bundleIdentifier) {
                    print("[ChromiumTabPlugin] \(window.appName): Automation denied, using AX fallback")
                    cont.resume(returning: fetchBrowserTabsViaAX(for: window))
                    return
                }
                let tabs = fetchViaChromiumAppleScript(window: window)
                if !tabs.isEmpty { cont.resume(returning: tabs); return }
                print("[ChromiumTabPlugin] \(window.appName): AppleScript empty, trying AX fallback")
                cont.resume(returning: fetchBrowserTabsViaAX(for: window))
            }
        }
    }
}

private func fetchViaChromiumAppleScript(window: WindowInfo) -> [TabInfo] {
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
                set wName to title of w
                -- activeIdx may not be supported in all browsers (e.g. Dia uses isFocused per tab)
                set activeIdx to -1
                try
                    set activeIdx to active tab index of w
                end try
                set tabIdx to 1
                repeat with t in tabs of w
                    try
                        set tabTitle to name of t
                    on error
                        try
                            set tabTitle to title of t
                        on error
                            set tabTitle to ""
                        end try
                    end try
                    set tabURL to ""
                    try
                        set tabURL to URL of t
                    end try
                    -- fall back to isFocused when active tab index is unavailable
                    set isActive to false
                    if activeIdx is not -1 then
                        set isActive to (tabIdx = activeIdx)
                    else
                        try
                            set isActive to isFocused of t
                        end try
                    end if
                    if tabTitle is not "" then
                        set output to output & tabTitle & d & tabURL & d & tabIdx & d & isActive & d & wIdx & d & wName & n
                    end if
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
