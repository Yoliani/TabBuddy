//
//  TabBuddyApp.swift
//  TabBuddy
//
//  Created by Edgardo Yoliani on 1/03/26.
//

import SwiftUI
import Carbon
import Sparkle

@main
struct TabBuddyApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    
    var body: some Scene {
        Settings {
            EmptyView()
        }
    }
}

class AppDelegate: NSObject, NSApplicationDelegate {
    var statusItem: NSStatusItem!
    private var permissionPollingTimer: Timer?
    
    // Sparkle updater is enabled only when feed URL and public key are configured.
    private lazy var updaterController: SPUStandardUpdaterController? = {
        guard
            let feedURLString = Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") as? String,
            let feedURL = URL(string: feedURLString),
            let scheme = feedURL.scheme,
            scheme == "https" || scheme == "http"
        else {
            NSLog("[Sparkle] SUFeedURL is missing or invalid. Automatic updates are disabled.")
            return nil
        }

        guard
            let publicKey = Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") as? String,
            !publicKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else {
            NSLog("[Sparkle] SUPublicEDKey is missing. Automatic updates are disabled.")
            return nil
        }

        return SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)
    }()

    var isUpdateCheckingAvailable: Bool {
        updaterController != nil
    }
    
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Hide from Dock; show only in menu bar
        NSApp.setActivationPolicy(.accessory)

        // Setup Menu Bar Item
        setupStatusItem()

        // Setup Switcher Window (hidden initially)
        WindowManager.shared.setupSwitcherWindow()

        // Listen for OpenSettings notification
        NotificationCenter.default.addObserver(self, selector: #selector(openSettings), name: NSNotification.Name("OpenSettings"), object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(updateMenuBarIcon), name: .menuBarIconChanged, object: nil)

        if WindowManager.shared.shouldSkipOnboarding {
            // Returning user (or already-permitted install): mark completed for migration, then start normally
            if !WindowManager.shared.onboardingCompleted {
                WindowManager.shared.onboardingCompleted = true
            }
            HotKeyManager.shared.start()
            if !WindowManager.shared.permissionGranted {
                startPermissionPolling()
            }
        } else {
            // First launch: show onboarding window.
            // HotKeyManager is NOT started here — completeOnboarding() starts it.
            DispatchQueue.main.async {
                WindowManager.shared.openOnboardingWindow()
            }
        }
    }
    
    private func startPermissionPolling() {
        permissionPollingTimer?.invalidate()
        permissionPollingTimer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] timer in
            let granted = AXIsProcessTrusted()
            WindowManager.shared.permissionGranted = granted
            if granted {
                // Permission was just granted – restart the event tap and stop polling
                HotKeyManager.shared.updateTap()
                timer.invalidate()
                self?.permissionPollingTimer = nil
            }
        }
    }
    
    func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            let iconName = WindowManager.shared.menuBarIcon.rawValue
            button.image = NSImage(systemSymbolName: iconName, accessibilityDescription: "TabBuddy")
        }
        
        let menu = NSMenu()
        let settingsItem = NSMenuItem(title: "Settings", action: #selector(openSettings), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)

        let onboardingItem = NSMenuItem(title: "Show Onboarding", action: #selector(showOnboarding), keyEquivalent: "")
        onboardingItem.target = self
        menu.addItem(onboardingItem)

        menu.addItem(NSMenuItem.separator())
        
        let checkForUpdatesItem = NSMenuItem(title: "Check for Updates...", action: #selector(checkForUpdates(_:)), keyEquivalent: "")
        checkForUpdatesItem.target = self
        checkForUpdatesItem.isEnabled = isUpdateCheckingAvailable
        menu.addItem(checkForUpdatesItem)

        menu.addItem(NSMenuItem.separator())

        let quitItem = NSMenuItem(title: "Quit TabBuddy", action: #selector(quitApp), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)
        
        statusItem.menu = menu
    }
    
    @objc func updateMenuBarIcon() {
        let iconName = WindowManager.shared.menuBarIcon.rawValue
        statusItem.button?.image = NSImage(systemSymbolName: iconName, accessibilityDescription: "TabBuddy")
    }

    @objc func openSettings() {
        WindowManager.shared.openSettings()
    }

    @objc func showOnboarding() {
        WindowManager.shared.openOnboardingWindow()
    }

    @objc func checkForUpdates(_ sender: Any?) {
        updaterController?.checkForUpdates(sender)
    }
    
    @objc func quitApp() {
        NSApp.terminate(nil)
    }
    
    func applicationWillTerminate(_ notification: Notification) {
        HotKeyManager.shared.stop()
    }
    
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        return false // Keep running even if window is closed
    }
}
