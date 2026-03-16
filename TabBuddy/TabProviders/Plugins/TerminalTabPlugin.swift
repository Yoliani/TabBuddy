// TabBuddy/TabProviders/Plugins/TerminalTabPlugin.swift
import AppKit

struct TerminalTabPlugin: TabProviderPlugin {
    let bundleIdentifier = "com.apple.Terminal"
    let displayName = "Terminal"

    func fetchTabs(for window: WindowInfo) async throws -> [TabInfo] {
        let script = """
        tell application "Terminal"
            set tabTitles to {}
            repeat with aWindow in windows
                repeat with aTab in tabs of aWindow
                    set tabTitles to tabTitles & {custom title of aTab}
                end repeat
            end repeat
            return tabTitles
        end tell
        """
        return await withCheckedContinuation { cont in
            DispatchQueue.global(qos: .userInitiated).async {
                var err: NSDictionary?
                let result = NSAppleScript(source: script)?.executeAndReturnError(&err)
                guard let list = result, list.numberOfItems > 0 else { cont.resume(returning: []); return }
                var tabs: [TabInfo] = []
                for i in 1...list.numberOfItems {
                    let name = list.atIndex(i)?.stringValue ?? "Tab \(i)"
                    tabs.append(TabInfo(id: "terminal-\(i)", title: name.isEmpty ? "Tab \(i)" : name,
                                        url: nil, index: i - 1, isActive: i == 1,
                                        axElement: nil, spaceId: nil))
                }
                cont.resume(returning: tabs)
            }
        }
    }
}
