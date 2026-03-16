// TabBuddy/WindowPreviewCache.swift
import AppKit
import ScreenCaptureKit

/// Caches window thumbnail screenshots by CGWindowID.
@MainActor
final class WindowPreviewCache {
    static let shared = WindowPreviewCache()
    private let cache = NSCache<NSNumber, NSImage>()

    private init() { cache.countLimit = 8 }

    /// Returns a cached or freshly captured thumbnail, or nil if capture fails / not authorized.
    func preview(for windowID: CGWindowID) async -> NSImage? {
        let key = NSNumber(value: windowID)
        if let cached = cache.object(forKey: key) { return cached }

        // CGWindowListCopyWindowInfo gives us the *actual* window size regardless of Stage Manager.
        // scWindow.frame for an SM-inactive window reflects the thumbnail strip size, not the real window.
        let realBounds = windowBounds(for: windowID)

        var scContent = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        if scContent?.windows.first(where: { $0.windowID == windowID }) == nil {
            scContent = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
        }
        guard let scWindow = scContent?.windows.first(where: { $0.windowID == windowID }) else { return nil }

        // Use actual window dimensions, falling back to scWindow.frame when unavailable.
        let contentSize = realBounds ?? scWindow.frame.size
        let maxSide: CGFloat = 560
        let scale = min(maxSide / max(contentSize.width, 1), maxSide / max(contentSize.height, 1), 1.0)
        let captureW = max(Int(contentSize.width  * scale), 1)
        let captureH = max(Int(contentSize.height * scale), 1)

        let config = SCStreamConfiguration()
        config.width  = captureW
        config.height = captureH
        config.scalesToFit = true
        config.showsCursor = false

        // desktopIndependentWindow renders the window's backing store directly — not the SM thumbnail.
        let filter = SCContentFilter(desktopIndependentWindow: scWindow)
        guard let cgImage = try? await SCScreenshotManager.captureImage(contentFilter: filter,
                                                                         configuration: config) else { return nil }
        let img = NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
        cache.setObject(img, forKey: key)
        return img
    }

    func invalidate() { cache.removeAllObjects() }

    // MARK: - Helpers

    /// Returns the on-screen bounds of the window from CGWindowList (actual size, SM-independent).
    private nonisolated func windowBounds(for windowID: CGWindowID) -> CGSize? {
        guard let list = CGWindowListCopyWindowInfo([.optionIncludingWindow], windowID) as? [[String: Any]],
              let info = list.first,
              let bounds = info[kCGWindowBounds as String] as? [String: CGFloat],
              let w = bounds["Width"], let h = bounds["Height"],
              w > 0, h > 0 else { return nil }
        return CGSize(width: w, height: h)
    }
}
