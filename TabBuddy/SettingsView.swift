//
//  SettingsView.swift
//  TabBuddy
//
//  Created by Edgardo Yoliani on 1/03/26.
//

import SwiftUI
import AppKit

// MARK: - Settings View

struct SettingsView: View {
    @State private var selectedTab: SettingsTab = .preferences
    @Namespace private var tabAnimation

    var body: some View {
        VStack(spacing: 0) {
            SettingsHeader(selectedTab: $selectedTab, tabAnimation: tabAnimation)

            Spacer().frame(height: 1)

            ScrollView {
                tabContent
                    .id(selectedTab)
                    .padding(14)
                    .transition(.asymmetric(
                        insertion: .opacity.combined(with: .offset(y: 6)),
                        removal: .opacity.combined(with: .offset(y: -4))
                    ))
            }
            .animation(.spring(response: 0.35, dampingFraction: 0.85), value: selectedTab)

            Spacer().frame(height: 1)

            SettingsFooter()
        }
        .frame(width: 480, height: 540)
        .background(
            ZStack {
                VisualEffectView(material: .hudWindow, blendingMode: .behindWindow)
                LinearGradient(
                    colors: [
                        Color(red: 0.11, green: 0.09, blue: 0.18).opacity(0.93),
                        Color(red: 0.07, green: 0.06, blue: 0.13).opacity(0.96)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .stroke(
                    LinearGradient(
                        colors: [Color.white.opacity(0.13), Color.white.opacity(0.05)],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 1
                )
        )
        .clipShape(.rect(cornerRadius: 16))
    }

    @ViewBuilder
    private var tabContent: some View {
        switch selectedTab {
        case .preferences: PreferencesTab()
        case .hotkeys:     HotkeysTab()
        case .browsers:    BrowsersTab()
        case .apps:        AppsTab()
        case .about:       AboutTab()
        }
    }
}

// MARK: - Header

private struct SettingsHeader: View {
    @Binding var selectedTab: SettingsTab
    let tabAnimation: Namespace.ID

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(Color.tbPrimary.opacity(0.2))
                        .frame(width: 26, height: 26)
                    Text("⌘")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(Color.tbPrimary)
                }
                Text("TabBuddy")
                    .font(.system(size: 17, weight: .heavy, design: .rounded))
                    .foregroundStyle(.white)
                Spacer()
                Text("Settings")
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(.white.opacity(0.3))
            }

            GlassEffectContainer(spacing: 4) {
                SettingsTabStrip(selectedTab: $selectedTab, tabAnimation: tabAnimation)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 13)
        .padding(.bottom, 10)
        .frame(maxWidth: .infinity)
        .background(WindowAccessor())
    }
}

// MARK: - Footer

private struct SettingsFooter: View {
    var body: some View {
        HStack {
            Button("Close") {
                WindowManager.shared.settingsWindow?.orderOut(nil)
            }
            .keyboardShortcut(.cancelAction)
            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
    }
}

// MARK: - Tab: Preferences

private struct PreferencesTab: View {
    @ObservedObject private var windowManager = WindowManager.shared
    @ObservedObject private var permissionManager = PermissionManager.shared

    var body: some View {
        VStack(spacing: 10) {
            CozyCard(String(localized: "General")) {
                CozyRow(title: String(localized: "Start at login"), description: String(localized: "Auto-launch when you log in.")) {
                    Toggle("", isOn: $windowManager.launchAtLogin)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.small)
                }
                .accessibilityRepresentation {
                    Toggle("Start at login", isOn: $windowManager.launchAtLogin)
                }

                RowDivider()

                CozyRow(title: String(localized: "Accessibility"), description: String(localized: "Needed for window switching.")) {
                    HStack(spacing: 6) {
                        FriendlyPill(
                            label: windowManager.permissionGranted ? String(localized: "Granted ✓") : String(localized: "Needs access"),
                            tint: windowManager.permissionGranted ? .tbGreen : .tbRed
                        )
                        if !windowManager.permissionGranted {
                            Button("Grant") { permissionManager.openAccessibilitySettings() }
                                .controlSize(.small)
                        }
                    }
                }

                RowDivider()

                HStack {
                    Spacer()
                    Button {
                        windowManager.checkPermission()
                        permissionManager.refreshAll()
                        if windowManager.permissionGranted { HotKeyManager.shared.updateTap() }
                    } label: {
                        Label("Refresh", systemImage: "arrow.clockwise")
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
            }

            CozyCard(String(localized: "Appearance")) {
                VStack(alignment: .leading, spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Switcher position")
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                        Text("Where should the panel appear?")
                            .font(.system(size: 11, design: .rounded))
                            .foregroundStyle(.secondary)
                    }
                    HStack(spacing: 8) {
                        ForEach(TabSide.allCases, id: \.self) { side in
                            Button {
                                withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
                                    windowManager.tabSide = side
                                }
                            } label: {
                                TabSideOptionView(side: side, isSelected: windowManager.tabSide == side)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                RowDivider()

                CozyRow(title: String(localized: "Compact mode"), description: String(localized: "Show more windows in less space.")) {
                    Toggle("", isOn: $windowManager.compactMode)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.small)
                }
                .accessibilityRepresentation {
                    Toggle("Compact mode", isOn: $windowManager.compactMode)
                }

                RowDivider()

                VStack(alignment: .leading, spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Menu bar icon")
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                        Text("Pick your icon vibe.")
                            .font(.system(size: 11, design: .rounded))
                            .foregroundStyle(.secondary)
                    }
                    HStack(spacing: 8) {
                        ForEach(MenuBarIcon.allCases, id: \.self) { icon in
                            Button {
                                withAnimation(.spring(response: 0.3, dampingFraction: 0.75)) {
                                    windowManager.menuBarIcon = icon
                                }
                            } label: {
                                MenuBarIconOptionView(icon: icon, isSelected: windowManager.menuBarIcon == icon)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

            ExperimentalCard(windowManager: windowManager)
        }
    }
}

// MARK: - Experimental Card

private struct ExperimentalCard: View {
    @ObservedObject var windowManager: WindowManager

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Text("Experimental")
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.85))
                    .textCase(.uppercase)
                    .tracking(0.8)
                Text("Beta")
                    .font(.system(size: 9, weight: .bold, design: .rounded))
                    .foregroundStyle(Color.tbYellow)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(Color.tbYellow.opacity(0.15)))
                    .overlay(Capsule().stroke(Color.tbYellow.opacity(0.4), lineWidth: 1))
            }

            Text("These features may change or be removed in future updates.")
                .font(.system(size: 11, design: .rounded))
                .foregroundStyle(.secondary)

            RowDivider()

            CozyRow(title: String(localized: "Liquid Glass"), description: String(localized: "Use system glass material for the switcher panel. Requires macOS Tahoe.")) {
                Toggle("", isOn: $windowManager.glassMode)
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .disabled({
                        if #available(macOS 26.0, *) { return false }
                        return true
                    }())
            }
            .accessibilityRepresentation {
                Toggle("Liquid Glass", isOn: $windowManager.glassMode)
            }

            RowDivider()

            CozyRow(title: String(localized: "Window preview"), description: String(localized: "Show a thumbnail when hovering over a window row.")) {
                Toggle("", isOn: $windowManager.windowPreviewEnabled)
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.small)
            }
            .accessibilityRepresentation {
                Toggle("Window preview", isOn: $windowManager.windowPreviewEnabled)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassEffect(.regular, in: .rect(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(Color.tbYellow.opacity(0.25), lineWidth: 1)
        )
    }
}

// MARK: - Tab: Hotkeys

private struct HotkeysTab: View {
    @ObservedObject private var windowManager = WindowManager.shared

    var body: some View {
        CozyCard(String(localized: "Activation Hotkey")) {
            CozyRow(title: String(localized: "Replace ⌘Tab"), description: String(localized: "Off? Set a custom shortcut below.")) {
                Toggle("", isOn: $windowManager.useCommandTab)
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.small)
            }
            .accessibilityRepresentation {
                Toggle("Replace ⌘Tab", isOn: $windowManager.useCommandTab)
            }

            RowDivider()

            if windowManager.useCommandTab {
                Text("Press ⌘Tab to activate TabBuddy.")
                    .font(.system(size: 12, design: .rounded))
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 2)
            } else {
                CozyRow(title: String(localized: "Custom shortcut"), description: String(localized: "Include at least one modifier key.")) {
                    ShortcutRecorderView(
                        keyCode: $windowManager.customShortcutKeyCode,
                        modifiers: $windowManager.customShortcutModifiers,
                        displayString: $windowManager.customShortcutDisplay
                    )
                    .frame(width: 130, height: 26)
                }
            }
        }
    }
}

// MARK: - Tab: Browsers

private struct BrowsersTab: View {
    @ObservedObject private var permissionManager = PermissionManager.shared

    var body: some View {
        CozyCard(String(localized: "Browser Access")) {
            Text("TabBuddy reads tab titles and URLs from your browsers using macOS Automation.")
                .font(.system(size: 12, design: .rounded))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            if permissionManager.installedTargets.isEmpty {
                Text("No supported browsers found.")
                    .font(.system(size: 12, design: .rounded))
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 4)
            } else {
                ForEach(permissionManager.installedTargets) { target in
                    AutomationPermissionRow(
                        target: target,
                        status: permissionManager.automationStatus[target.id] ?? .unknown
                    )
                }
            }

            HStack(spacing: 8) {
                Button {
                    permissionManager.checkAllAutomationPermissions()
                } label: {
                    Label("Refresh", systemImage: "arrow.clockwise")
                }
                .controlSize(.small)

                Button {
                    permissionManager.openAutomationSettings()
                } label: {
                    Label("System Settings", systemImage: "gear")
                }
                .controlSize(.small)
            }
        }
    }
}

// MARK: - Tab: Apps

private struct AppsTab: View {
    @ObservedObject private var windowManager = WindowManager.shared

    /// All currently running apps (with a bundle ID), sorted by name.
    private var runningApps: [NSRunningApplication] {
        NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && $0.bundleIdentifier != nil }
            .sorted { ($0.localizedName ?? "") < ($1.localizedName ?? "") }
    }

    var body: some View {
        CozyCard(String(localized: "Hidden Apps")) {
            Text("Apps checked below will be excluded from the switcher list.")
                .font(.system(size: 12, design: .rounded))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            RowDivider()

            if runningApps.isEmpty {
                Text("No apps running.")
                    .font(.system(size: 12, design: .rounded))
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 4)
            } else {
                ForEach(runningApps, id: \.bundleIdentifier) { app in
                    HiddenAppRow(app: app, hiddenIDs: $windowManager.hiddenAppBundleIDs)
                }
            }
        }
    }
}

private struct HiddenAppRow: View {
    let app: NSRunningApplication
    @Binding var hiddenIDs: Set<String>

    private var bundleID: String { app.bundleIdentifier ?? "" }
    private var isHidden: Bool { hiddenIDs.contains(bundleID) }

    var body: some View {
        HStack(spacing: 10) {
            if let icon = app.icon {
                Image(nsImage: icon)
                    .resizable()
                    .frame(width: 20, height: 20)
                    .clipShape(.rect(cornerRadius: 5))
            } else {
                Image(systemName: "app.fill")
                    .frame(width: 20, height: 20)
                    .foregroundStyle(.secondary)
            }

            Text(app.localizedName ?? bundleID)
                .font(.system(size: 12, weight: .medium, design: .rounded))

            Spacer()

            Toggle("", isOn: Binding(
                get: { isHidden },
                set: { hide in
                    if hide { hiddenIDs.insert(bundleID) }
                    else { hiddenIDs.remove(bundleID) }
                }
            ))
            .labelsHidden()
            .toggleStyle(.switch)
            .controlSize(.small)
        }
        .padding(.vertical, 3)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(app.localizedName ?? bundleID), \(isHidden ? String(localized: "hidden") : String(localized: "visible"))")
    }
}

// MARK: - Tab: About

private struct AboutTab: View {
    private var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
    }
    private var appBuild: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
    }
    private var isUpdateCheckAvailable: Bool {
        (NSApp.delegate as? AppDelegate)?.isUpdateCheckingAvailable ?? false
    }

    var body: some View {
        VStack(spacing: 10) {
            VStack(spacing: 6) {
                ZStack {
                    Circle()
                        .fill(Color.tbPrimary.opacity(0.14))
                        .frame(width: 52, height: 52)
                    Text("⌘")
                        .font(.system(size: 28, weight: .bold))
                        .foregroundStyle(Color.tbPrimary)
                }
                Text("TabBuddy")
                    .font(.system(size: 16, weight: .bold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.9))
                Text("v\(appVersion) · build \(appBuild)")
                    .font(.system(size: 11, design: .rounded))
                    .foregroundStyle(.white.opacity(0.35))
            }
            .frame(maxWidth: .infinity)
            .padding(.bottom, 4)

            CozyCard(String(localized: "Updates")) {
                CozyRow(title: String(localized: "Check for updates"), description: String(localized: "Stay on the latest version.")) {
                    Button("Check Now") {
                        (NSApp.delegate as? AppDelegate)?.checkForUpdates(nil)
                    }
                    .controlSize(.small)
                    .disabled(!isUpdateCheckAvailable)
                }
            }

        }
    }
}

// MARK: - Cozy Card

private struct CozyCard<Content: View>: View {
    let title: String
    let content: Content

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.system(size: 11, weight: .bold, design: .rounded))
                .foregroundStyle(.white.opacity(0.85))
                .textCase(.uppercase)
                .tracking(0.8)
            content
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassEffect(.regular, in: .rect(cornerRadius: 12))
    }
}

// MARK: - Cozy Row

private struct CozyRow<Control: View>: View {
    let title: String
    let description: String?
    let control: Control

    init(title: String, description: String? = nil, @ViewBuilder control: () -> Control) {
        self.title = title
        self.description = description
        self.control = control()
    }

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13, weight: .medium, design: .rounded))
                if let description {
                    Text(description)
                        .font(.system(size: 11, design: .rounded))
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 8)
            control
        }
    }
}

// MARK: - Row Divider

private struct RowDivider: View {
    var body: some View {
        Spacer().frame(height: 6)
    }
}

// MARK: - Friendly Pill

private struct FriendlyPill: View {
    let label: String
    let tint: Color

    var body: some View {
        Text(label)
            .font(.system(size: 11, weight: .semibold, design: .rounded))
            .foregroundStyle(tint.opacity(0.95))
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(Capsule().fill(tint.opacity(0.15)))
            .overlay(Capsule().stroke(tint.opacity(0.45), lineWidth: 1))
    }
}

// MARK: - Settings Tab

private enum SettingsTab: String, CaseIterable, Identifiable {
    case preferences, hotkeys, browsers, apps, about

    var id: String { rawValue }

    var title: String {
        switch self {
        case .preferences: return String(localized: "General")
        case .hotkeys:     return String(localized: "Hotkeys")
        case .browsers:    return String(localized: "Browsers")
        case .apps:        return String(localized: "Apps")
        case .about:       return String(localized: "About")
        }
    }

    var icon: String {
        switch self {
        case .preferences: return "gearshape"
        case .hotkeys:     return "command"
        case .browsers:    return "square.on.square"
        case .apps:        return "app.badge.fill"
        case .about:       return "info.circle"
        }
    }
}

// MARK: - Settings Tab Strip

private struct SettingsTabStrip: View {
    @Binding var selectedTab: SettingsTab
    let tabAnimation: Namespace.ID

    var body: some View {
        HStack(spacing: 4) {
            ForEach(SettingsTab.allCases, id: \.self) { tab in
                let isSelected = selectedTab == tab
                Button {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                        selectedTab = tab
                    }
                } label: {
                    SettingsTabLabel(tab: tab, isSelected: isSelected)
                }
                .buttonStyle(.plain)
                .glassEffect(
                    .regular.interactive(),
                    in: .rect(cornerRadius: 10)
                )
                .glassEffectID(isSelected ? "tab-selected" : "tab-\(tab.id)", in: tabAnimation)
                .accessibilityLabel(tab.title)
                .accessibilityAddTraits(isSelected ? [.isSelected, .isButton] : .isButton)
            }
        }
    }
}

// MARK: - Settings Tab Label

private struct SettingsTabLabel: View {
    let tab: SettingsTab
    let isSelected: Bool
    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: tab.icon)
                .font(.system(size: 11, weight: .medium))
            Text(tab.title)
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .lineLimit(1)
                .fixedSize()
        }
        .foregroundStyle(isSelected ? Color.tbPrimary : Color.white.opacity(isHovered ? 0.90 : 0.55))
        .padding(.horizontal, 11)
        .padding(.vertical, 7)
        .onHover { isHovered = $0 }
        .animation(.easeOut(duration: 0.14), value: isHovered)
    }
}

// MARK: - Automation Permission Row

struct AutomationPermissionRow: View {
    let target: AutomationTarget
    let status: AutomationPermissionStatus

    var body: some View {
        HStack(spacing: 10) {
            if let icon = target.icon {
                Image(nsImage: icon)
                    .resizable()
                    .frame(width: 20, height: 20)
                    .clipShape(.rect(cornerRadius: 5))
            } else {
                Image(systemName: "app.fill")
                    .frame(width: 20, height: 20)
                    .foregroundStyle(.secondary)
            }

            VStack(alignment: .leading, spacing: 1) {
                Text(target.name)
                    .font(.system(size: 12, weight: .medium))
                Text(statusLabel)
                    .font(.caption)
                    .foregroundStyle(statusColor)
            }

            Spacer()

            statusBadge
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(target.name), \(statusLabel)")
    }

    private var statusLabel: String {
        switch status {
        case .granted:       return String(localized: "Granted")
        case .denied:        return String(localized: "Denied — open System Settings to enable")
        case .notDetermined: return String(localized: "Not yet requested")
        case .notRunning:    return String(localized: "Not currently open")
        case .unknown:       return String(localized: "Unknown")
        }
    }

    private var statusColor: Color {
        switch status {
        case .granted:       return .tbGreen
        case .denied:        return .tbRed
        case .notDetermined: return .tbYellow
        case .notRunning:    return .secondary
        case .unknown:       return .secondary
        }
    }

    @ViewBuilder
    private var statusBadge: some View {
        switch status {
        case .granted:
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(Color.tbGreen)
        case .denied:
            Button {
                PermissionManager.shared.openAutomationSettings()
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(Color.tbRed)
            }
            .buttonStyle(.plain)
        case .notDetermined:
            Button("Allow") {
                PermissionManager.shared.requestAutomationPermission(for: target.id)
            }
            .controlSize(.small)
        case .notRunning:
            Image(systemName: "moon.zzz.fill")
                .foregroundStyle(.secondary)
        case .unknown:
            Image(systemName: "questionmark.circle")
                .foregroundStyle(.secondary)
        }
    }
}

// MARK: - Visual Effect View

struct VisualEffectView: NSViewRepresentable {
    var material: NSVisualEffectView.Material
    var blendingMode: NSVisualEffectView.BlendingMode

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = .active
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.blendingMode = blendingMode
        nsView.state = .active
    }
}

// MARK: - Window Accessor

struct WindowAccessor: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async {
            if let window = view.window {
                window.isMovableByWindowBackground = true
            }
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {}
}

// MARK: - Option Tile (shared for TabSide & MenuBarIcon pickers)

struct OptionTile<Preview: View>: View {
    let label: String
    let isSelected: Bool
    let preview: Preview

    init(_ label: String, isSelected: Bool, @ViewBuilder preview: () -> Preview) {
        self.label = label
        self.isSelected = isSelected
        self.preview = preview()
    }

    var body: some View {
        VStack(spacing: 4) {
            ZStack {
                RoundedRectangle(cornerRadius: 6)
                    .fill(isSelected
                        ? Color.tbPrimary.opacity(0.15)
                        : Color(nsColor: .quaternaryLabelColor).opacity(0.4))
                    .frame(height: 36)
                preview
            }
            .frame(maxWidth: .infinity)
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .stroke(
                        isSelected ? Color.tbAccent : Color(nsColor: .separatorColor),
                        lineWidth: isSelected ? 2 : 1
                    )
            )

            Text(label)
                .font(.system(size: 10, weight: isSelected ? .semibold : .regular, design: .rounded))
                .foregroundStyle(isSelected ? Color.tbPrimary : .secondary)
        }
        .padding(3)
        .background(
            RoundedRectangle(cornerRadius: 7)
                .fill(isSelected ? Color.tbPrimary.opacity(0.08) : Color.clear)
        )
        .contentShape(Rectangle())
        .animation(.spring(response: 0.3, dampingFraction: 0.7), value: isSelected)
    }
}

struct TabSideOptionView: View {
    let side: TabSide
    let isSelected: Bool

    var body: some View {
        OptionTile(side.label, isSelected: isSelected) {
            HStack(spacing: 0) {
                if side == .right { Spacer(minLength: 0) }
                RoundedRectangle(cornerRadius: 4)
                    .fill(isSelected
                        ? Color.tbPrimary.opacity(0.75)
                        : Color(nsColor: .tertiaryLabelColor).opacity(0.5))
                    .frame(width: side == .center ? 38 : 26, height: 24)
                if side == .left { Spacer(minLength: 0) }
            }
            .padding(.horizontal, 5)
        }
    }
}

struct MenuBarIconOptionView: View {
    let icon: MenuBarIcon
    let isSelected: Bool

    var body: some View {
        OptionTile(icon.label, isSelected: isSelected) {
            Image(systemName: icon.rawValue)
                .font(.system(size: 15))
                .foregroundStyle(isSelected ? Color.tbPrimary : .secondary)
        }
    }
}

// MARK: - Shortcut Recorder

struct ShortcutRecorderView: NSViewRepresentable {
    @Binding var keyCode: Int
    @Binding var modifiers: Int
    @Binding var displayString: String

    func makeNSView(context: Context) -> ShortcutRecorderNSView {
        let view = ShortcutRecorderNSView()
        view.onShortcutRecorded = { kc, mods, display in
            self.keyCode = kc
            self.modifiers = mods
            self.displayString = display
        }
        return view
    }

    func updateNSView(_ nsView: ShortcutRecorderNSView, context: Context) {
        if !nsView.isRecording {
            nsView.displayString = displayString
            nsView.needsDisplay = true
        }
    }
}

class ShortcutRecorderNSView: NSView {
    var displayString: String = "" { didSet { needsDisplay = true } }
    var isRecording = false
    var onShortcutRecorded: ((Int, Int, String) -> Void)?

    override var acceptsFirstResponder: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        let bgColor: NSColor = isRecording
            ? NSColor.controlAccentColor.withAlphaComponent(0.15)
            : NSColor.controlBackgroundColor
        bgColor.setFill()
        let path = NSBezierPath(roundedRect: bounds, xRadius: 6, yRadius: 6)
        path.fill()

        let borderColor: NSColor = isRecording ? NSColor.controlAccentColor : NSColor.separatorColor
        borderColor.setStroke()
        path.lineWidth = isRecording ? 1.5 : 1
        path.stroke()

        let label = isRecording ? String(localized: "Type shortcut…") : displayString
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 12, weight: isRecording ? .regular : .medium),
            .foregroundColor: isRecording ? NSColor.secondaryLabelColor : NSColor.labelColor,
        ]
        let attrStr = NSAttributedString(string: label, attributes: attrs)
        let size = attrStr.size()
        attrStr.draw(at: CGPoint(x: (bounds.width - size.width) / 2,
                                 y: (bounds.height - size.height) / 2))
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        isRecording = true
        needsDisplay = true
    }

    override func keyDown(with event: NSEvent) {
        guard isRecording else { super.keyDown(with: event); return }

        if event.keyCode == 53 {
            isRecording = false
            needsDisplay = true
            return
        }

        let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
        guard !flags.isEmpty else { return }

        var display = ""
        if flags.contains(.control) { display += "⌃" }
        if flags.contains(.option)  { display += "⌥" }
        if flags.contains(.shift)   { display += "⇧" }
        if flags.contains(.command) { display += "⌘" }
        display += keyDisplayName(for: event)

        var cgMods: UInt64 = 0
        if flags.contains(.command) { cgMods |= CGEventFlags.maskCommand.rawValue }
        if flags.contains(.option)  { cgMods |= CGEventFlags.maskAlternate.rawValue }
        if flags.contains(.control) { cgMods |= CGEventFlags.maskControl.rawValue }
        if flags.contains(.shift)   { cgMods |= CGEventFlags.maskShift.rawValue }

        onShortcutRecorded?(Int(event.keyCode), Int(cgMods), display)
        isRecording = false
        needsDisplay = true
    }

    override func resignFirstResponder() -> Bool {
        isRecording = false
        needsDisplay = true
        return super.resignFirstResponder()
    }

    private func keyDisplayName(for event: NSEvent) -> String {
        switch event.keyCode {
        case 48:  return "Tab"
        case 36:  return "↩"
        case 49:  return "Space"
        case 51:  return "⌫"
        case 123: return "←"
        case 124: return "→"
        case 125: return "↓"
        case 126: return "↑"
        case 115: return "Home"
        case 119: return "End"
        case 116: return "PgUp"
        case 121: return "PgDn"
        case 122: return "F1"
        case 120: return "F2"
        case 99:  return "F3"
        case 118: return "F4"
        case 96:  return "F5"
        case 97:  return "F6"
        case 98:  return "F7"
        case 100: return "F8"
        case 101: return "F9"
        case 109: return "F10"
        case 103: return "F11"
        case 111: return "F12"
        default:
            return event.charactersIgnoringModifiers?.uppercased() ?? "?"
        }
    }
}

#Preview {
    SettingsView()
}
