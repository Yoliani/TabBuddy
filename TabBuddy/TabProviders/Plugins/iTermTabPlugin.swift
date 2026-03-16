// TabBuddy/TabProviders/Plugins/iTermTabPlugin.swift
import AppKit

struct iTermTabPlugin: TabProviderPlugin {
    let bundleIdentifier = "com.googlecode.iterm2"
    let displayName = "iTerm2"

    func fetchTabs(for window: WindowInfo) async throws -> [TabInfo] {
        let script = """
        tell application "iTerm2"
            set tabList to {}
            repeat with aWindow in windows
                repeat with aTab in tabs of aWindow
                    set tabList to tabList & {name of current session of aTab}
                end repeat
            end repeat
            return tabList
        end tell
        """
        return await withCheckedContinuation { cont in
            DispatchQueue.global(qos: .userInitiated).async {
                var err: NSDictionary?
                let result = NSAppleScript(source: script)?.executeAndReturnError(&err)
                guard let list = result, list.numberOfItems > 0 else { cont.resume(returning: []); return }
                var tabs: [TabInfo] = []
                for i in 1...list.numberOfItems {
                    if let name = list.atIndex(i)?.stringValue {
                        tabs.append(TabInfo(id: "iterm-\(i)", title: name, url: nil,
                                            index: i - 1, isActive: i == 1, axElement: nil, spaceId: nil))
                    }
                }
                cont.resume(returning: tabs)
            }
        }
    }
}
