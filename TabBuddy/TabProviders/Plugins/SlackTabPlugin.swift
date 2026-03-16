import AppKit
struct SlackTabPlugin: TabProviderPlugin {
    let bundleIdentifier = "com.tinyspeck.slackmacgap"
    let displayName = "Slack"
    func fetchTabs(for window: WindowInfo) async throws -> [TabInfo] { axTabTitles(pid: window.processID, prefix: "slack") }
}
