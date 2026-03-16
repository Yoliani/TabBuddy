import AppKit
struct NotionTabPlugin: TabProviderPlugin {
    let bundleIdentifier = "notion.id"
    let displayName = "Notion"
    func fetchTabs(for window: WindowInfo) async throws -> [TabInfo] { axTabTitles(pid: window.processID, prefix: "notion") }
}
