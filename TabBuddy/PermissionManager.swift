//
//  PermissionManager.swift
//  TabBuddy
//
//  Created by Edgardo Yoliani on 5/03/26.
//

import Foundation
import AppKit
import ApplicationServices
import Combine

/// Status of Automation (Apple Events) permission for a specific target app.
enum AutomationPermissionStatus: Equatable {
    case granted        // User allowed
    case denied         // User denied in System Settings
    case notDetermined  // Not yet asked — consent dialog will appear on first use
    case notRunning     // Target app is not running (can't determine)
    case unknown        // Unexpected error
}

/// Describes a target app that TabBuddy can control via Automation (AppleScript).
struct AutomationTarget: Identifiable {
    let id: String          // bundle identifier
    let name: String
    let icon: NSImage?

    init(bundleId: String, name: String) {
        self.id = bundleId
        self.name = name
        self.icon = NSWorkspace.shared.icon(forFile:
            NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleId)?.path ?? ""
        )
    }
}

/// Centralized manager for Accessibility and Automation permissions.
/// Publishes observable state so SwiftUI views can react to permission changes.
class PermissionManager: ObservableObject {
    static let shared = PermissionManager()

    // MARK: - Accessibility

    @Published var accessibilityGranted: Bool = false

    // MARK: - Automation (per-app)

    @Published var automationStatus: [String: AutomationPermissionStatus] = [:]

    /// Apps that benefit from Automation permission (AppleScript-based tab extraction).
    static let automationTargets: [AutomationTarget] = [
        AutomationTarget(bundleId: "com.apple.Safari", name: "Safari"),
        AutomationTarget(bundleId: "com.google.Chrome", name: "Google Chrome"),
        AutomationTarget(bundleId: "com.brave.Browser", name: "Brave Browser"),
        AutomationTarget(bundleId: "com.microsoft.edgemac", name: "Microsoft Edge"),
        AutomationTarget(bundleId: "company.thebrowsercompany.arc", name: "Arc"),
        AutomationTarget(bundleId: "com.kagi.orion", name: "Orion"),
        AutomationTarget(bundleId: "com.vivaldi.Vivaldi", name: "Vivaldi"),
        AutomationTarget(bundleId: "com.operasoftware.Opera", name: "Opera"),
        AutomationTarget(bundleId: "net.imput.helium", name: "Helium"),
        AutomationTarget(bundleId: "company.thebrowser.dia", name: "Dia"),
    ]

    private var pollTimer: Timer?

    init() {
        refreshAll()
    }

    // MARK: - Refresh

    func refreshAll() {
        checkAccessibility()
        checkAllAutomationPermissions()
    }

    // MARK: - Accessibility

    func checkAccessibility() {
        accessibilityGranted = AXIsProcessTrusted()
    }

    func requestAccessibility() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true]
        accessibilityGranted = AXIsProcessTrustedWithOptions(options as CFDictionary)
    }

    func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: - Automation

    /// Check Automation permission for a single app without prompting the user.
    func checkAutomationPermission(for bundleId: String) -> AutomationPermissionStatus {
        return queryAutomation(bundleId: bundleId, askUser: false)
    }

    /// Prompt the user to grant Automation permission for a specific app.
    /// The target app must be running for macOS to show the consent dialog.
    func requestAutomationPermission(for bundleId: String) {
        let status = queryAutomation(bundleId: bundleId, askUser: true)
        DispatchQueue.main.async {
            self.automationStatus[bundleId] = status
        }
    }

    /// Check all known automation targets and update published state.
    func checkAllAutomationPermissions() {
        for target in Self.automationTargets {
            automationStatus[target.id] = checkAutomationPermission(for: target.id)
        }
    }

    /// Returns true if TabBuddy should attempt Automation for this app.
    /// We only hard-block when permission is explicitly denied.
    func isAutomationAvailable(for bundleId: String?) -> Bool {
        guard let bid = bundleId,
              let caps = TabProvider.browserCapabilities[bid],
              caps.primaryStrategy == .appleScript else { return true }
        let status = automationStatus[bid] ?? checkAutomationPermission(for: bid)
        if automationStatus[bid] == nil {
            DispatchQueue.main.async {
                self.automationStatus[bid] = status
            }
        }
        return status != .denied
    }

    /// Open System Settings → Automation pane.
    func openAutomationSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation") {
            NSWorkspace.shared.open(url)
        }
    }

    /// Returns only targets whose app is currently installed on the system.
    var installedTargets: [AutomationTarget] {
        Self.automationTargets.filter { target in
            NSWorkspace.shared.urlForApplication(withBundleIdentifier: target.id) != nil
        }
    }

    /// Returns only targets whose app is currently running.
    var runningTargets: [AutomationTarget] {
        let runningBundleIds = Set(
            NSWorkspace.shared.runningApplications
                .compactMap(\.bundleIdentifier)
        )
        return installedTargets.filter { runningBundleIds.contains($0.id) }
    }

    // MARK: - Polling (for onboarding / settings)

    func startPolling() {
        pollTimer?.invalidate()
        pollTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            self?.refreshAll()
        }
    }

    func stopPolling() {
        pollTimer?.invalidate()
        pollTimer = nil
    }

    // MARK: - Private

    private func queryAutomation(bundleId: String, askUser: Bool) -> AutomationPermissionStatus {
        let target = NSAppleEventDescriptor(bundleIdentifier: bundleId)
        guard let aeDesc = target.aeDesc else { return .unknown }

        let result = AEDeterminePermissionToAutomateTarget(
            aeDesc,
            typeWildCard,
            typeWildCard,
            askUser
        )

        switch result {
        case noErr:
            return .granted
        case -1744: // errAEEventWouldRequireUserConsent
            return .notDetermined
        case -1743: // errAEEventNotPermitted
            return .denied
        case -600, -601, -602, -603, -605, -606, -607, -608: // procNotFound variants
            return .notRunning
        default:
            return .unknown
        }
    }
}
