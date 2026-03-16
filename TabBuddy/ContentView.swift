//
//  ContentView.swift
//  TabBuddy
//
//  Created by Edgardo Yoliani on 1/03/26.
//

import SwiftUI
import AppKit
import Combine

// MARK: - Accent colour (matches TabBuddy blue icon)
private let kAccent: Color = .tbPrimary

// MARK: - Edge-aware panel shape

/// Rounded rectangle whose edge-side corners are squared off so the panel
/// looks flush-attached when positioned against the left or right screen border.
private struct PanelShape: Shape {
    let side: TabSide
    var radius: CGFloat = 20

    func path(in rect: CGRect) -> Path {
        switch side {
        case .left:
            return UnevenRoundedRectangle(
                topLeadingRadius: 0,
                bottomLeadingRadius: 0,
                bottomTrailingRadius: radius,
                topTrailingRadius: radius
            ).path(in: rect)
        case .right:
            return UnevenRoundedRectangle(
                topLeadingRadius: radius,
                bottomLeadingRadius: radius,
                bottomTrailingRadius: 0,
                topTrailingRadius: 0
            ).path(in: rect)
        case .center:
            return RoundedRectangle(cornerRadius: radius).path(in: rect)
        }
    }
}

// MARK: - Glass effect modifier

/// Applies `.glassEffect()` on macOS 26+ when enabled.
/// Must be placed AFTER `.clipShape()` so the glass material inherits
/// the panel's clipped bounds instead of rendering its default circle.
private struct GlassEffectModifier: ViewModifier {
    let enabled: Bool
    func body(content: Content) -> some View {
        if #available(macOS 26.0, *), enabled {
            content.glassEffect()
        } else {
            content
        }
    }
}

// MARK: - ContentView

struct ContentView: View {
    @ObservedObject var windowManager = WindowManager.shared
    @State private var searchText = ""
    @FocusState private var isSearchFocused: Bool
    @State private var panelAppeared = false
    @State private var emptyIconOffset: CGFloat = 0

    var filteredWindows: [WindowInfo] {
        guard !searchText.isEmpty else { return windowManager.windows }
        return windowManager.windows.filter { window in
            if window.appName.localizedCaseInsensitiveContains(searchText) ||
               window.windowTitle.localizedCaseInsensitiveContains(searchText) { return true }
            if let tabs = windowManager.windowTabs[window.id] {
                return tabs.contains {
                    $0.title.localizedCaseInsensitiveContains(searchText) ||
                    ($0.url ?? "").localizedCaseInsensitiveContains(searchText)
                }
            }
            return false
        }
    }

    private var panelEdgeInsets: EdgeInsets {
        let pad: CGFloat = 44
        switch windowManager.tabSide {
        case .left:   return EdgeInsets(top: pad, leading: 0,   bottom: pad, trailing: pad)
        case .right:  return EdgeInsets(top: pad, leading: pad, bottom: pad, trailing: 0)
        case .center: return EdgeInsets(top: pad, leading: pad, bottom: pad, trailing: pad)
        }
    }

    private var panelShape: PanelShape { PanelShape(side: windowManager.tabSide) }

    private var panelScaleAnchor: UnitPoint {
        switch windowManager.tabSide {
        case .left:   return .leading
        case .right:  return .trailing
        case .center: return .center
        }
    }

    func shouldAutoExpand(_ window: WindowInfo) -> Bool {
        guard !searchText.isEmpty else { return false }
        if window.appName.localizedCaseInsensitiveContains(searchText) ||
           window.windowTitle.localizedCaseInsensitiveContains(searchText) { return false }
        return true
    }

    func displayedTabs(for window: WindowInfo) -> [TabInfo] {
        let tabs = windowManager.windowTabs[window.id] ?? []
        // Sort: active tab first, then by recency descending (nil URLs sort last at 0.0)
        let sorted = tabs.sorted { a, b in
            if a.isActive != b.isActive { return a.isActive }
            return TabRecencyStore.shared.timestamp(for: a.url)
                 > TabRecencyStore.shared.timestamp(for: b.url)
        }
        guard !searchText.isEmpty else { return sorted }
        let matching = sorted.filter {
            $0.title.localizedCaseInsensitiveContains(searchText) ||
            ($0.url ?? "").localizedCaseInsensitiveContains(searchText)
        }
        return matching.isEmpty ? sorted : matching
    }

    var body: some View {
        switcherView
    }

    // MARK: Main switcher

    private var switcherView: some View {
        VStack(spacing: 0) {

            // ── Search pill ──────────────────────────────────────
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(kAccent.opacity(windowManager.glassMode ? 0.90 : 0.75))
                    .shadow(color: windowManager.glassMode ? Color.black.opacity(0.30) : .clear, radius: 2, x: 0, y: 1)
                TextField("Search windows & tabs…", text: $searchText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 14, weight: .regular, design: .rounded))
                    .focused($isSearchFocused)
                    .foregroundColor(.white)
                    .shadow(color: windowManager.glassMode ? Color.black.opacity(0.30) : .clear, radius: 2, x: 0, y: 1)
                    .onSubmit { activateSelectedWindow() }
                if !searchText.isEmpty {
                    Button { searchText = "" } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 13))
                            .foregroundColor(.white.opacity(0.35))
                    }
                    .buttonStyle(.plain)
                    .transition(.scale(scale: 0.6).combined(with: .opacity))
                }
            }
            .animation(.spring(response: 0.22, dampingFraction: 0.75), value: searchText.isEmpty)
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(
                Capsule()
                    .fill(Color.white.opacity(windowManager.glassMode ? 0.15 : 0.09))
                    .overlay(Capsule().stroke(
                        isSearchFocused
                            ? kAccent.opacity(windowManager.glassMode ? 0.65 : 0.45)
                            : Color.white.opacity(windowManager.glassMode ? 0.28 : 0.13),
                        lineWidth: 1
                    ))
            )
            .shadow(color: isSearchFocused ? kAccent.opacity(windowManager.glassMode ? 0.35 : 0.22) : .clear, radius: 10, x: 0, y: 0)
            .animation(.easeInOut(duration: 0.2), value: isSearchFocused)
            .padding(.horizontal, 16)
            .padding(.top, 16)
            .padding(.bottom, 10)

            // ── Window list ──────────────────────────────────────
            ScrollViewReader { proxy in
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVStack(spacing: windowManager.compactMode ? 1 : 2) {
                        windowListContent
                    }
                    .padding(.horizontal, 8)
                    .padding(.bottom, 12)
                }
                .onChange(of: filteredWindows) { _, newWindows in
                    if let first = newWindows.first { windowManager.selection = first.id }
                }
                .onChange(of: windowManager.selection) { _, newSelection in
                    if let id = newSelection { proxy.scrollTo(id, anchor: .center) }
                }
            }
        }
        // Panel dimensions – narrower, taller like TabTab
        .frame(width: 380, height: 480)
        .background(panelBackground.clipShape(panelShape))
        .clipShape(panelShape)
        .modifier(GlassEffectModifier(enabled: windowManager.glassMode))
        .shadow(color: Color.black.opacity(windowManager.glassMode ? 0.28 : 0.55), radius: windowManager.glassMode ? 40 : 30, x: 0, y: windowManager.glassMode ? 12 : 18)
        .overlay(panelShape.stroke(Color.white.opacity(windowManager.glassMode ? 0.22 : 0.08), lineWidth: 1))
        .animation(.easeInOut(duration: 0.4), value: windowManager.glassMode)
        .padding(panelEdgeInsets)
        .opacity(panelAppeared ? 1 : 0)
        .scaleEffect(panelAppeared ? 1.0 : 0.96, anchor: panelScaleAnchor)
        .onAppear {
            withAnimation(.spring(response: 0.30, dampingFraction: 0.84)) {
                panelAppeared = true
            }
            Task.detached(priority: .userInitiated) { await windowManager.refreshWindows() }
            isSearchFocused = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                isSearchFocused = true
                NSApp.windows
                    .first { $0.contentView?.frame.size.width == 380 }?
                    .makeKey()
            }
            NSApp.activate(ignoringOtherApps: true)
        }
        .background(KeyHandler(
            selection: $windowManager.selection,
            windows: filteredWindows,
            onActivate: activateSelectedWindow,
            onClose: { windowManager.closeSelectedWindow() }
        ))
    }

    @ViewBuilder
    private var windowListContent: some View {
        // ── Resolve recent WindowInfo objects ────────────────
        // Build paired array in one pass — avoids index mismatch from compactMap + zip
        let recentPairs: [(win: WindowInfo, entry: (id: CGWindowID, activatedAt: Date))] =
            windowManager.recentWindows.compactMap { entry in
                guard let win = windowManager.windows.first(where: { $0.cgWindowID == entry.id }) else { return nil }
                return (win: win, entry: entry)
            }
        let recentIDs: Set<String> = searchText.isEmpty ? Set(recentPairs.map(\.win.id)) : []
        let mainWindows = filteredWindows.filter { !recentIDs.contains($0.id) }

        // ── Recent section (only when not searching) ─────────
        if !recentPairs.isEmpty && searchText.isEmpty {
            SectionHeader(title: String(localized: "Recent"), glassMode: windowManager.glassMode)
            ForEach(Array(recentPairs.enumerated()), id: \.element.win.id) { idx, pair in
                recentWindowRow(win: pair.win, entry: pair.entry, delay: Double(idx) * 0.04)
            }
        }

        // ── All Windows header (always shown) ────────────────
        SectionHeader(title: String(localized: "All Windows"), glassMode: windowManager.glassMode)

        // ── Main list (deduplicated when Recent is visible) ──
        if mainWindows.isEmpty && recentPairs.isEmpty {
            emptyStateView.padding(.vertical, 40)
        }
        ForEach(Array(mainWindows.enumerated()), id: \.element.id) { idx, window in
            mainWindowRow(window: window, delay: Double(idx + recentPairs.count) * 0.04)
        }
    }

    @ViewBuilder
    private func recentWindowRow(win: WindowInfo, entry: (id: CGWindowID, activatedAt: Date), delay: Double = 0) -> some View {
        let hasTabs   = TabProvider.shared.supportsTabs(appName: win.appName)
        let isExpanded = windowManager.expandedWindows.contains(win.id) || shouldAutoExpand(win)
        WindowRow(
            window: win,
            isSelected: windowManager.selection == win.id,
            subtitle: relativeTime(from: entry.activatedAt),
            hasTabs: hasTabs,
            isExpanded: isExpanded,
            tabs: isExpanded ? displayedTabs(for: win) : [],
            isLoading: windowManager.loadingTabs.contains(win.id),
            tabCount: windowManager.windowTabs[win.id]?.count ?? 0,
            onWindowTap: { windowManager.selection = win.id; activateSelectedWindow() },
            onToggleExpand: { windowManager.toggleExpansion(for: win) },
            onTabSelect: { tab in windowManager.activateTab(tab, in: win) },
            compact: windowManager.compactMode,
            animationDelay: delay,
            glassMode: windowManager.glassMode
        )
        .id("recent-\(win.id)")
    }

    @ViewBuilder
    private func mainWindowRow(window: WindowInfo, delay: Double = 0) -> some View {
        let hasTabs   = TabProvider.shared.supportsTabs(appName: window.appName)
        let isExpanded = windowManager.expandedWindows.contains(window.id) || shouldAutoExpand(window)
        let tabs       = isExpanded ? displayedTabs(for: window) : []
        let isLoading  = windowManager.loadingTabs.contains(window.id)
        WindowRow(
            window: window,
            isSelected: windowManager.selection == window.id,
            subtitle: windowManager.displaySubtitle(for: window),
            hasTabs: hasTabs,
            isExpanded: isExpanded,
            tabs: tabs,
            isLoading: isLoading,
            tabCount: windowManager.windowTabs[window.id]?.count ?? 0,
            onWindowTap: {
                windowManager.selection = window.id
                activateSelectedWindow()
            },
            onToggleExpand: {
                windowManager.toggleExpansion(for: window)
            },
            onTabSelect: { tab in
                windowManager.activateTab(tab, in: window)
            },
            compact: windowManager.compactMode,
            animationDelay: delay,
            glassMode: windowManager.glassMode
        )
        .id(window.id)
    }

    @ViewBuilder
    private var emptyStateView: some View {
        let isSearch = !searchText.isEmpty
        VStack(spacing: 10) {
            Image(systemName: isSearch ? "magnifyingglass" : "rectangle.on.rectangle.slash")
                .font(.system(size: 26, weight: .light))
                .foregroundColor(.white.opacity(0.18))
                .offset(y: emptyIconOffset)
                .onAppear {
                    withAnimation(.easeInOut(duration: 2.6).repeatForever(autoreverses: true)) {
                        emptyIconOffset = -5
                    }
                }
            Text(isSearch
                    ? String(localized: "Nothing found for \"\(searchText)\"")
                    : String(localized: "No windows open"))
                .font(.system(size: 13, design: .rounded))
                .foregroundColor(.white.opacity(0.32))
            Text(isSearch
                    ? String(localized: "Try a different search")
                    : String(localized: "Open an app and try again"))
                .font(.system(size: 11, design: .rounded))
                .foregroundColor(.white.opacity(0.2))
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private var panelBackground: some View {
        if windowManager.glassMode {
            Color.clear
        } else {
            ZStack {
                VisualEffectView(material: .underWindowBackground, blendingMode: .behindWindow)
                panelShape.fill(Color(red: 0.10, green: 0.10, blue: 0.12).opacity(0.82))
            }
        }
    }

    private func activateSelectedWindow() {
        guard let id = windowManager.selection,
              let win = windowManager.windows.first(where: { $0.id == id }) else { return }
        windowManager.activateWindow(win)
    }
}

// MARK: - Window Row

struct WindowRow: View {
    let window: WindowInfo
    let isSelected: Bool
    let subtitle: String
    let hasTabs: Bool
    let isExpanded: Bool
    let tabs: [TabInfo]
    let isLoading: Bool
    let tabCount: Int
    let onWindowTap: () -> Void
    let onToggleExpand: () -> Void
    let onTabSelect: (TabInfo) -> Void
    let compact: Bool
    var animationDelay: Double = 0
    var glassMode: Bool = false

    private var iconSize: CGFloat   { compact ? 32 : 48 }
    private var iconRadius: CGFloat { compact ? 8  : 12 }
    private var rowVPad: CGFloat    { compact ? 5  : 10 }
    private var appNameFont: Font {
        compact ? .system(size: 13, weight: .semibold, design: .rounded)
                : .system(size: 15, weight: .bold,     design: .rounded)
    }
    private var subtitleFont: Font {
        compact ? .system(size: 11, design: .rounded)
                : .system(size: 12, design: .rounded)
    }

    @State private var isHovered = false
    @State private var previewTask: Task<Void, Never>? = nil
    @State private var rowAnchorRect: NSRect = .zero
    @State private var appeared = false

    private var rowBackground: Color {
        if isSelected {
            return glassMode ? Color.white.opacity(0.13) : Color.tbPrimary.opacity(0.22)
        } else if isHovered {
            return glassMode ? Color.white.opacity(0.07) : Color.tbPrimary.opacity(0.09)
        }
        return Color.clear
    }

    var body: some View {
        VStack(spacing: 0) {
            // ── Main row ─────────────────────────────────────────
            // Split into two sibling tap zones to avoid hit-test conflicts:
            // • Left Button  → activates the window
            // • Right Button → toggles tab expansion
            HStack(spacing: 0) {

                // Window activation zone (icon + text + flexible space)
                Button {
                    onWindowTap()
                } label: {
                    HStack(spacing: 12) {
                        // App icon — dim slightly for other-desktop windows
                        Group {
                            if let icon = window.appIcon {
                                Image(nsImage: icon)
                                    .resizable()
                                    .interpolation(.high)
                            } else {
                                Image(systemName: "app.window.fill")
                                    .resizable()
                                    .foregroundColor(.secondary)
                            }
                        }
                        .frame(width: iconSize, height: iconSize)
                        .clipShape(RoundedRectangle(cornerRadius: iconRadius, style: .continuous))
                        .opacity(window.isOnCurrentSpace ? 1.0 : 0.55)
                        .overlay(alignment: .bottomTrailing) {
                            if !window.isOnCurrentSpace {
                                Image(systemName: "rectangle.on.rectangle")
                                    .font(.system(size: 9, weight: .bold))
                                    .foregroundColor(.white.opacity(0.85))
                                    .padding(2)
                                    .background(
                                        Circle()
                                            .fill(Color(red: 0.15, green: 0.15, blue: 0.18))
                                    )
                                    .offset(x: 4, y: 4)
                            }
                        }

                        // Text block
                        VStack(alignment: .leading, spacing: 3) {
                            Text(window.appName)
                                .font(appNameFont)
                                .foregroundColor(.white)
                                .shadow(color: glassMode ? Color.black.opacity(0.35) : .clear, radius: 2, x: 0, y: 1)
                                .lineLimit(1)

                            if !subtitle.isEmpty {
                                Text(subtitle)
                                    .font(subtitleFont)
                                    .foregroundColor(.white.opacity(glassMode ? 0.70 : 0.55))
                                    .shadow(color: glassMode ? Color.black.opacity(0.25) : .clear, radius: 1.5, x: 0, y: 1)
                                    .lineLimit(1)
                            }
                        }

                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                // Tab count + optional expand toggle (separate tap zone)
                if hasTabs && tabCount > 0 {
                    Button {
                        withAnimation(.spring(response: 0.25, dampingFraction: 0.8)) {
                            onToggleExpand()
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Text("\(tabCount)")
                                .font(.system(size: 11, weight: .bold, design: .rounded))
                                .foregroundColor(.white)
                            Image(systemName: "chevron.down")
                                .font(.system(size: 8, weight: .bold))
                                .foregroundColor(.white.opacity(0.75))
                                .rotationEffect(.degrees(isExpanded ? 180 : 0))
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(kAccent.opacity(isSelected ? (glassMode ? 1.0 : 0.85) : (glassMode ? 0.55 : 0.40))))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .padding(.trailing, 4)
                }

                // Return hint when selected
                if isSelected {
                    HStack(spacing: 3) {
                        Image(systemName: "return")
                            .font(.system(size: 9, weight: .bold))
                    }
                    .foregroundColor(.white)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(kAccent))
                    .padding(.leading, 4)
                    .allowsHitTesting(false)
                    .transition(.scale(scale: 0.7).combined(with: .opacity))
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, rowVPad)
            .background(
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(rowBackground)
                    if isSelected {
                        RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                            .fill(kAccent)
                            .frame(width: 3)
                            .padding(.vertical, 8)
                            .padding(.leading, 3)
                            // In glass mode: radial glow emanates from the bar — light refracting through selection
                            .shadow(color: glassMode ? kAccent.opacity(0.90) : .clear, radius: 8, x: 4, y: 0)
                            .shadow(color: glassMode ? kAccent.opacity(0.45) : .clear, radius: 18, x: 8, y: 0)
                    }
                }
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(
                        isSelected
                            ? (glassMode ? Color.white.opacity(0.30) : kAccent.opacity(0.35))
                            : Color.clear,
                        lineWidth: 1
                    )
            )
            .background(GeometryReader { geo -> Color in
                DispatchQueue.main.async {
                    // Find the SwitcherPanel by type — reliable, title-independent
                    if let switcherPanel = NSApp.windows.first(where: { $0 is WindowManager.SwitcherPanel }) {
                        let swiftuiFrame = geo.frame(in: .global)
                        // SwiftUI global frame uses top-left origin; AppKit uses bottom-left origin. Flip Y.
                        let contentH = switcherPanel.contentView?.bounds.height ?? 0
                        let appkitRect = NSRect(
                            x: swiftuiFrame.minX,
                            y: contentH - swiftuiFrame.maxY,
                            width: swiftuiFrame.width,
                            height: swiftuiFrame.height
                        )
                        rowAnchorRect = switcherPanel.convertToScreen(appkitRect)
                    }
                }
                return Color.clear
            })
            .onHover { hovering in
                isHovered = hovering
                previewTask?.cancel()
                if hovering {
                    previewTask = Task {
                        try? await Task.sleep(nanoseconds: 200_000_000) // 200ms debounce
                        guard !Task.isCancelled else { return }
                        await MainActor.run {
                            WindowManager.shared.showWindowPreview(for: window, anchorRect: rowAnchorRect)
                        }
                    }
                } else {
                    WindowManager.shared.hideWindowPreview()
                }
            }
            .animation(.easeOut(duration: 0.12), value: isSelected)
            .animation(.easeOut(duration: 0.12), value: isHovered)

            // ── Expanded tab list ─────────────────────────────────
            if isExpanded {
                VStack(spacing: 1) {
                    if isLoading {
                        HStack {
                            Spacer()
                            TabLoadingView()
                            Spacer()
                        }
                        .padding(.vertical, 8)
                    } else if tabs.isEmpty {
                        Text("No tabs found")
                            .font(.system(size: 11, design: .rounded))
                            .foregroundColor(.white.opacity(0.35))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                    } else {
                        ForEach(tabs) { tab in
                            TabRow(tab: tab, compact: compact, glassMode: glassMode)
                                .onTapGesture { onTabSelect(tab) }
                        }
                    }
                }
                .padding(.leading, 64)
                .padding(.trailing, 8)
                .padding(.bottom, 4)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .opacity(appeared ? 1 : 0)
        .offset(y: appeared ? 0 : 6)
        .onAppear {
            withAnimation(.spring(response: 0.38, dampingFraction: 0.82).delay(0.12 + animationDelay)) {
                appeared = true
            }
        }
    }
}

// MARK: - Tab Row

struct TabRow: View {
    let tab: TabInfo
    let compact: Bool
    var glassMode: Bool = false

    // Normal size 12.5px matches spec; compact reduces to 11px
    private var tabFont: Font {
        compact ? .system(size: 11, design: .rounded) : .system(size: 12.5, design: .rounded)
    }

    @State private var isHovered = false
    @State private var dotPulse = false

    var body: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(tab.isActive ? kAccent : Color.white.opacity(0.22))
                .frame(width: 6, height: 6)
                .scaleEffect(tab.isActive ? (dotPulse ? 1.6 : 1.0) : 1.0)
                .opacity(tab.isActive ? (dotPulse ? 0.5 : 1.0) : 1.0)
                .onAppear {
                    guard tab.isActive else { return }
                    withAnimation(.easeInOut(duration: 1.5).repeatForever(autoreverses: true)) {
                        dotPulse = true
                    }
                }

            VStack(alignment: .leading, spacing: 1) {
                Text(tab.title)
                    .font(tabFont.weight(tab.isActive ? .semibold : .regular))
                    .foregroundColor(tab.isActive ? .white : .white.opacity(0.70))
                    .shadow(color: glassMode ? Color.black.opacity(0.30) : .clear, radius: 1.5, x: 0, y: 1)
                    .lineLimit(1)

                if let url = tab.url {
                    Text(shortenedURL(url))
                        .font(.system(size: 10.5, design: .rounded))
                        .foregroundColor(.white.opacity(glassMode ? 0.45 : 0.30))
                        .shadow(color: glassMode ? Color.black.opacity(0.25) : .clear, radius: 1, x: 0, y: 1)
                        .lineLimit(1)
                }
            }

            Spacer()
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(isHovered ? Color.white.opacity(glassMode ? 0.14 : 0.08) : Color.clear)
        )
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .animation(.easeOut(duration: 0.12), value: isHovered)
    }

    private func shortenedURL(_ urlString: String) -> String {
        var s = urlString
        for prefix in ["https://", "http://", "www."] {
            if s.hasPrefix(prefix) { s = String(s.dropFirst(prefix.count)) }
        }
        if s.hasSuffix("/") { s = String(s.dropLast()) }
        return s
    }
}

// MARK: - Tab Loading View

private struct TabLoadingView: View {
    @State private var phase = 0
    private let ticker = Timer.publish(every: 0.30, on: .main, in: .common).autoconnect()

    var body: some View {
        HStack(spacing: 5) {
            ForEach(0..<3, id: \.self) { i in
                Circle()
                    .fill(Color.white.opacity(phase == i ? 0.55 : 0.15))
                    .frame(width: 5, height: 5)
                    .scaleEffect(phase == i ? 1.3 : 0.8)
                    .animation(.spring(response: 0.28, dampingFraction: 0.65), value: phase)
            }
        }
        .onReceive(ticker) { _ in phase = (phase + 1) % 3 }
    }
}

// MARK: - Key Handler

struct KeyHandler: NSViewRepresentable {
    @Binding var selection: WindowInfo.ID?
    var windows: [WindowInfo]
    var onActivate: () -> Void
    var onClose: () -> Void

    func makeNSView(context: Context) -> NSView { NSView() }
    func updateNSView(_ nsView: NSView, context: Context) { context.coordinator.parent = self }
    func makeCoordinator() -> Coordinator { Coordinator(self) }

    class Coordinator {
        var parent: KeyHandler
        var monitor: Any?

        init(_ parent: KeyHandler) {
            self.parent = parent
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                self?.handle(event: event) ?? event
            }
        }

        func handle(event: NSEvent) -> NSEvent? {
            guard !parent.windows.isEmpty else { return event }
            switch event.keyCode {
            case 126: // Up
                DispatchQueue.main.async {
                    if let cur = self.parent.selection,
                       let idx = self.parent.windows.firstIndex(where: { $0.id == cur }) {
                        self.parent.selection = self.parent.windows[max(0, idx - 1)].id
                    } else { self.parent.selection = self.parent.windows.last?.id }
                }
                return nil
            case 125: // Down
                DispatchQueue.main.async {
                    if let cur = self.parent.selection,
                       let idx = self.parent.windows.firstIndex(where: { $0.id == cur }) {
                        self.parent.selection = self.parent.windows[min(self.parent.windows.count - 1, idx + 1)].id
                    } else { self.parent.selection = self.parent.windows.first?.id }
                }
                return nil
            case 53: // Escape
                NSApp.hide(nil)
                return nil
            case 13 where event.modifierFlags.contains(.command): // ⌘W
                DispatchQueue.main.async { self.parent.onClose() }
                return nil
            default:
                return event
            }
        }

        deinit { if let m = monitor { NSEvent.removeMonitor(m) } }
    }
}

// MARK: - Section Header

private struct SectionHeader: View {
    let title: String
    var glassMode: Bool = false
    var body: some View {
        Text(title.uppercased())
            .font(.system(size: 10, weight: .bold, design: .rounded))
            .foregroundColor(.white.opacity(glassMode ? 0.50 : 0.28))
            .tracking(0.8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
    }
}

private func relativeTime(from date: Date) -> String {
    let s = Int(-date.timeIntervalSinceNow)
    if s < 5  { return String(localized: "just now") }
    if s < 60 { return String(localized: "\(s)s ago") }
    let m = s / 60
    return String(localized: "\(m)m ago")
}

#Preview {
    ContentView()
}
