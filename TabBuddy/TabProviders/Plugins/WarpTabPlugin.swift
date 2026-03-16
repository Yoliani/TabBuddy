import AppKit
struct WarpTabPlugin: TabProviderPlugin {
    let bundleIdentifier = "dev.warp.Warp-Stable"
    let displayName = "Warp"
    func fetchTabs(for window: WindowInfo) async throws -> [TabInfo] { axTabTitles(pid: window.processID, prefix: "warp") }
}
