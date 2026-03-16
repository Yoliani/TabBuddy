// TabBuddy/TabRecencyStore.swift
import Foundation

/// Persists per-URL last-visited timestamps so tabs can be sorted by recency.
@MainActor
final class TabRecencyStore {
    static let shared = TabRecencyStore()
    private let key = "tabRecency"
    private let maxEntries = 500
    private var store: [String: Double]

    private init() {
        store = UserDefaults.standard.dictionary(forKey: key) as? [String: Double] ?? [:]
    }

    /// Records the current time for the given URL. No-ops if url is nil or empty.
    func stamp(url: String?) {
        guard let url = url, !url.isEmpty else { return }
        store[url] = Date().timeIntervalSince1970
        prune()
        UserDefaults.standard.set(store, forKey: key)
    }

    /// Returns the stored timestamp for url, or 0.0 if nil/missing.
    func timestamp(for url: String?) -> Double {
        guard let url = url else { return 0.0 }
        return store[url] ?? 0.0
    }

    private func prune() {
        guard store.count > maxEntries else { return }
        let sorted = store.sorted { $0.value > $1.value }
        store = Dictionary(uniqueKeysWithValues: sorted.prefix(maxEntries).map { ($0.key, $0.value) })
    }
}
