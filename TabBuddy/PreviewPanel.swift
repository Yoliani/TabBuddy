// TabBuddy/PreviewPanel.swift
import AppKit
import SwiftUI

/// A non-activating floating panel at shield level that shows a window thumbnail.
final class PreviewPanel: NSPanel {

    init() {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 280, height: 176),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isOpaque = false
        backgroundColor = .clear
        level = NSWindow.Level(rawValue: Int(CGShieldingWindowLevel()))
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        isMovable = false
        hasShadow = true
        contentView = NSHostingView(rootView: WindowPreviewView(image: nil))
    }

    func showPreview(image: NSImage?, anchorRect: NSRect, side: TabSide) {
        let gap: CGFloat = 12
        let maxW: CGFloat = 280
        let maxH: CGFloat = 200

        // Size panel to the image's aspect ratio; fall back to 16:10 placeholder size.
        let (pw, ph): (CGFloat, CGFloat)
        if let img = image {
            let ir = img.size.width / max(img.size.height, 1)
            let cw = min(maxW, maxH * ir)
            let ch = cw / ir
            pw = max(cw, 100); ph = max(ch, 60)
        } else {
            pw = maxW; ph = maxW * 10 / 16
        }

        let x: CGFloat = side == .right
            ? anchorRect.minX - pw - gap
            : anchorRect.maxX + gap
        let y = anchorRect.midY - ph / 2

        setFrame(NSRect(x: x, y: y, width: pw, height: ph), display: false)
        (contentView as? NSHostingView<WindowPreviewView>)?.rootView = WindowPreviewView(image: image)
        orderFront(nil)
    }

    func hide() { orderOut(nil) }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

// MARK: - SwiftUI content view

struct WindowPreviewView: View {
    let image: NSImage?

    var body: some View {
        ZStack {
            VisualEffectView(material: .underPageBackground, blendingMode: .behindWindow)
            Color(red: 0.08, green: 0.08, blue: 0.10).opacity(0.80)
            if let img = image {
                Image(nsImage: img)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
            } else {
                Image(systemName: "rectangle.on.rectangle.slash")
                    .font(.system(size: 28, weight: .light))
                    .foregroundColor(.white.opacity(0.25))
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .shadow(color: .black.opacity(0.45), radius: 20, x: 0, y: 8)
    }
}
