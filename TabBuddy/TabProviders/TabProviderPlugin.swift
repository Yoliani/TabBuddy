// TabBuddy/TabProviders/TabProviderPlugin.swift
import Foundation

/// Implement this protocol to add tab support for any macOS app.
/// Each plugin handles exactly one app (identified by bundle ID).
protocol TabProviderPlugin {
    /// The bundle identifier of the app this plugin handles (e.g. "com.microsoft.VSCode").
    var bundleIdentifier: String { get }
    /// Human-readable name — used for the `supportsTabs(appName:)` fallback.
    var displayName: String { get }
    /// Fetch tabs for a specific window.
    /// Returns empty array if no tabs accessible. Throws only for hard permission errors.
    func fetchTabs(for window: WindowInfo) async throws -> [TabInfo]
}
