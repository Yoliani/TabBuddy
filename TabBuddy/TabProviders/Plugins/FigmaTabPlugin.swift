import AppKit
struct FigmaTabPlugin: TabProviderPlugin {
    let bundleIdentifier = "com.figma.Desktop"
    let displayName = "Figma"
    func fetchTabs(for window: WindowInfo) async throws -> [TabInfo] { axTabTitles(pid: window.processID, prefix: "figma") }
}
