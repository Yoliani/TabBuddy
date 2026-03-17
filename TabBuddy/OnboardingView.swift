//
//  OnboardingView.swift
//  TabBuddy
//
//  Created by Edgardo Yoliani on 1/03/26.
//

import SwiftUI
import AppKit
import Combine
import ScreenCaptureKit

// MARK: - Step Enum

private enum OnboardingStep: Int, CaseIterable {
    case welcome         = 0
    case permission      = 1
    case automation      = 2
    case screenRecording = 3
    case complete        = 4
}

// MARK: - Root Container

struct OnboardingView: View {
    @State private var currentStep: OnboardingStep = .welcome

    var body: some View {
        ZStack {
            // Background layers
            VisualEffectView(material: .underWindowBackground, blendingMode: .behindWindow)
            Color(red: 0.08, green: 0.09, blue: 0.12).opacity(0.88)

            VStack(spacing: 0) {
                stepIndicator
                    .padding(.top, 24)
                    .padding(.bottom, 8)

                stepContent
                    .id(currentStep.rawValue) // Drives transition on step change
                    .transition(.asymmetric(
                        insertion: .move(edge: .trailing).combined(with: .opacity),
                        removal:   .move(edge: .leading).combined(with: .opacity)
                    ))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipped()
            }

            // Skip button
            VStack {
                HStack {
                    Spacer()
                    Button {
                        WindowManager.shared.completeOnboarding()
                    } label: {
                        Text("Skip")
                            .font(.system(size: 12, weight: .medium, design: .rounded))
                            .foregroundColor(.white.opacity(0.35))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Color.white.opacity(0.07))
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .onHover { isHovered in isHovered ? NSCursor.pointingHand.push() : NSCursor.pop() }
                }
                Spacer()
            }
            .padding(14)
        }
        .frame(width: 480, height: 580)
        .clipShape(RoundedRectangle(cornerRadius: 20))
        .overlay(
            RoundedRectangle(cornerRadius: 20)
                .stroke(Color.white.opacity(0.08), lineWidth: 1)
        )
        .animation(.easeInOut(duration: 0.3), value: currentStep)
        .background(WindowAccessor())
    }

    // MARK: - Step Indicator

    private var stepIndicator: some View {
        HStack(spacing: 6) {
            ForEach(OnboardingStep.allCases, id: \.rawValue) { step in
                Capsule()
                    .fill(indicatorColor(for: step))
                    .frame(width: step == currentStep ? 28 : 8, height: 8)
                    .animation(.spring(response: 0.3, dampingFraction: 0.7), value: currentStep)
            }
        }
    }

    private func indicatorColor(for step: OnboardingStep) -> Color {
        if step == currentStep { return .tbPrimary }
        if step.rawValue < currentStep.rawValue { return .tbPrimary.opacity(0.45) }
        return .white.opacity(0.18)
    }

    // MARK: - Step Routing

    @ViewBuilder
    private var stepContent: some View {
        switch currentStep {
        case .welcome:
            WelcomeStepView {
                withAnimation(.easeInOut(duration: 0.3)) { currentStep = .permission }
            }
        case .permission:
            PermissionStepView(
                onBack: {
                    withAnimation(.easeInOut(duration: 0.3)) { currentStep = .welcome }
                },
                onComplete: {
                    withAnimation(.easeInOut(duration: 0.3)) { currentStep = .automation }
                }
            )
        case .automation:
            AutomationStepView(
                onBack: {
                    withAnimation(.easeInOut(duration: 0.3)) { currentStep = .permission }
                },
                onComplete: {
                    withAnimation(.easeInOut(duration: 0.3)) { currentStep = .screenRecording }
                }
            )
        case .screenRecording:
            ScreenRecordingStepView(
                onBack: {
                    withAnimation(.easeInOut(duration: 0.3)) { currentStep = .automation }
                },
                onComplete: {
                    withAnimation(.easeInOut(duration: 0.3)) { currentStep = .complete }
                }
            )
        case .complete:
            CompleteStepView {
                WindowManager.shared.completeOnboarding()
            }
        }
    }
}

// MARK: - Step 1: Welcome

private struct WelcomeStepView: View {
    let onNext: () -> Void

    @State private var appeared = false

    private let features: [(icon: String, title: String, description: String, color: Color)] = [
        ("rectangle.3.group.fill",
         String(localized: "All Windows at Once"),
         String(localized: "See every open window across all your apps in a single panel."),
         .tbPrimary),
        ("magnifyingglass",
         String(localized: "Instant Search"),
         String(localized: "Filter windows and browser tabs by name, URL, or title."),
         .tbYellow),
        ("bolt.fill",
         String(localized: "One-Key Switching"),
         String(localized: "Jump to any window or tab without reaching for the mouse."),
         .tbGreen),
    ]

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                Circle()
                    .fill(Color.tbPrimary.opacity(0.12))
                    .frame(width: 110, height: 110)
                    .blur(radius: 20)

                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .frame(width: 96, height: 96)
                    .shadow(color: Color.tbPrimary.opacity(0.50), radius: 24, x: 0, y: 10)
            }
            .padding(.top, 32)
            .offset(y: appeared ? 0 : 16)
            .opacity(appeared ? 1 : 0)

            VStack(spacing: 6) {
                Text("Meet TabBuddy")
                    .font(.system(size: 32, weight: .heavy, design: .rounded))
                    .foregroundColor(.white)

                Text("The smarter window & tab switcher for macOS")
                    .font(.system(size: 14, weight: .regular, design: .rounded))
                    .foregroundColor(.white.opacity(0.70))
                    .multilineTextAlignment(.center)
            }
            .padding(.top, 18)
            .padding(.horizontal, 40)
            .opacity(appeared ? 1 : 0)
            .offset(y: appeared ? 0 : 10)

            VStack(spacing: 9) {
                ForEach(Array(features.enumerated()), id: \.offset) { _, f in
                    FeatureRow(icon: f.icon, title: f.title, description: f.description, color: f.color)
                }
            }
            .padding(.top, 22)
            .padding(.horizontal, 32)
            .opacity(appeared ? 1 : 0)
            .offset(y: appeared ? 0 : 10)

            Spacer(minLength: 0)

            Button(action: onNext) {
                HStack(spacing: 6) {
                    Text("Get Started")
                        .font(.system(size: 16, weight: .bold, design: .rounded))
                    Image(systemName: "arrow.right")
                        .font(.system(size: 13, weight: .bold))
                }
                .foregroundColor(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(
                    LinearGradient(
                        colors: [Color.tbPrimary, Color.tbAccent],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                )
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .shadow(color: Color.tbPrimary.opacity(0.45), radius: 12, x: 0, y: 6)
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 32)
            .padding(.bottom, 36)
            .opacity(appeared ? 1 : 0)
            .onHover { isHovered in isHovered ? NSCursor.pointingHand.push() : NSCursor.pop() }
        }
        .onAppear {
            withAnimation(.easeOut(duration: 0.45).delay(0.1)) {
                appeared = true
            }
        }
    }
}

// MARK: - Step 2: Permission

private struct PermissionStepView: View {
    let onBack: () -> Void
    let onComplete: () -> Void

    @State private var isGranted: Bool = AXIsProcessTrusted()
    @State private var didAutoAdvance = false
    @State private var didPlayGrantSound = false
    @State private var dotPulse = false

    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    private let instructions: [(String, String)] = [
        ("1", String(localized: "Click \"Open System Settings\" below")),
        ("2", String(localized: "Select TabBuddy and flip the toggle on")),
        ("3", String(localized: "Return here — TabBuddy detects it automatically")),
    ]

    var body: some View {
        VStack(spacing: 0) {
            // Icon — animates to a shield on grant
            ZStack {
                Circle()
                    .fill((isGranted ? Color.tbGreen : Color.tbPrimary).opacity(0.14))
                    .frame(width: 76, height: 76)

                Image(systemName: isGranted ? "checkmark.shield.fill" : "lock.shield.fill")
                    .font(.system(size: 34))
                    .foregroundColor(isGranted ? .tbGreen : .tbPrimary)
                    .shadow(
                        color: (isGranted ? Color.tbGreen : Color.tbPrimary).opacity(0.4),
                        radius: 10, x: 0, y: 4
                    )
            }
            .animation(.spring(response: 0.45, dampingFraction: 0.5), value: isGranted)
            .padding(.top, 32)

            // Headline + description
            VStack(spacing: 8) {
                Text(isGranted ? "Permission Granted!" : "One Quick Setup Step")
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                    .foregroundColor(.white)

                Text(isGranted
                     ? "TabBuddy can now see and switch your windows."
                     : "TabBuddy needs Accessibility access to manage windows and tabs — a macOS requirement for any window-switching tool.")
                    .font(.system(size: 13, weight: .regular))
                    .multilineTextAlignment(.center)
                    .foregroundColor(.white.opacity(0.6))
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 36)
            }
            .padding(.top, 16)

            // Live status pill
            HStack(spacing: 7) {
                Circle()
                    .fill(isGranted ? Color.tbGreen : Color.tbYellow)
                    .frame(width: 8, height: 8)
                    .shadow(color: (isGranted ? Color.tbGreen : Color.tbYellow).opacity(0.9), radius: 4)
                    .scaleEffect(dotPulse ? 1.5 : 1.0)
                    .opacity(dotPulse ? 0.45 : 1.0)
                    .onAppear {
                        guard !isGranted else { return }
                        withAnimation(.easeInOut(duration: 0.85).repeatForever(autoreverses: true)) {
                            dotPulse = true
                        }
                    }
                Text(isGranted ? "Accessibility access granted" : "Waiting for accessibility access…")
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .foregroundColor(isGranted ? .tbGreen : .tbYellow)
            }
            .padding(.top, 14)
            .animation(.easeInOut(duration: 0.3), value: isGranted)

            // Instruction rows (hidden after grant)
            if !isGranted {
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(instructions, id: \.0) { step, text in
                        PermissionInstructionRow(number: step, text: text)
                    }
                }
                .padding(.top, 24)
                .padding(.horizontal, 36)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }

            Spacer(minLength: 0)

            // Buttons
            VStack(spacing: 10) {
                if !isGranted {
                    Button {
                        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
                            NSWorkspace.shared.open(url)
                        }
                    } label: {
                        Text("Open System Settings")
                            .font(.system(size: 14, weight: .semibold, design: .rounded))
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(Color.tbPrimary)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .onHover { isHovered in isHovered ? NSCursor.pointingHand.push() : NSCursor.pop() }
                }

                Button {
                    let granted = AXIsProcessTrusted()
                    if granted {
                        if !didPlayGrantSound {
                            NSSound(named: "Pop")?.play()
                            didPlayGrantSound = true
                        }
                        WindowManager.shared.permissionGranted = true
                        HotKeyManager.shared.updateTap()
                        onComplete()
                    } else {
                        NSSound.beep()
                    }
                } label: {
                    Text(isGranted ? "Continue →" : "I've Enabled It")
                        .font(.system(size: 14, weight: isGranted ? .semibold : .medium, design: .rounded))
                        .foregroundColor(isGranted ? .white : .white.opacity(0.75))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(isGranted ? Color.tbGreen : Color.white.opacity(0.1))
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .animation(.easeInOut(duration: 0.3), value: isGranted)
                }
                .buttonStyle(.plain)
                .onHover { isHovered in isHovered ? NSCursor.pointingHand.push() : NSCursor.pop() }

                Button(action: onBack) {
                    Text("← Back")
                        .font(.system(size: 12, weight: .regular, design: .rounded))
                        .foregroundColor(.white.opacity(0.3))
                }
                .buttonStyle(.plain)
                .onHover { isHovered in isHovered ? NSCursor.pointingHand.push() : NSCursor.pop() }
            }
            .padding(.horizontal, 32)
            .padding(.bottom, 32)
        }
        // Poll every second; auto-advance when permission is granted
        .onReceive(timer) { _ in
            guard !isGranted else { return }
            let granted = AXIsProcessTrusted()
            if granted {
                dotPulse = false
                withAnimation(.easeInOut(duration: 0.3)) { isGranted = true }
                if !didPlayGrantSound {
                    NSSound(named: "Pop")?.play()
                    didPlayGrantSound = true
                }
                WindowManager.shared.permissionGranted = true
                HotKeyManager.shared.updateTap()
                // Small delay so user sees the green state before advancing
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) {
                    guard !didAutoAdvance else { return }
                    didAutoAdvance = true
                    onComplete()
                }
            }
        }
    }
}

// MARK: - Step 3: Automation

private struct AutomationStepView: View {
    let onBack: () -> Void
    let onComplete: () -> Void

    @ObservedObject private var permissionManager = PermissionManager.shared
    @State private var appeared = false
    @State private var didAutoAdvance = false

    private var allInstalledGranted: Bool {
        guard !permissionManager.installedTargets.isEmpty else { return false }
        return permissionManager.installedTargets.allSatisfy {
            permissionManager.automationStatus[$0.id] == .granted
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            // Icon
            ZStack {
                Circle()
                    .fill(Color.tbPrimary.opacity(0.14))
                    .frame(width: 76, height: 76)

                Image(systemName: "gearshape.2.fill")
                    .font(.system(size: 34))
                    .foregroundColor(.tbPrimary)
                    .shadow(color: Color.tbPrimary.opacity(0.4), radius: 10, x: 0, y: 4)
            }
            .padding(.top, 32)

            VStack(spacing: 8) {
                Text("Allow Browser Access")
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                    .foregroundColor(.white)

                Text("TabBuddy reads your open browser tabs — titles and URLs — using macOS Automation. Grant access for each browser you use below.")
                    .font(.system(size: 13, weight: .regular))
                    .multilineTextAlignment(.center)
                    .foregroundColor(.white.opacity(0.6))
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 36)
            }
            .padding(.top, 16)

            // Browser list
            ScrollView {
                VStack(spacing: 6) {
                    if permissionManager.installedTargets.isEmpty {
                        Text("No supported browsers found.")
                            .font(.system(size: 13))
                            .foregroundColor(.white.opacity(0.4))
                            .padding(.top, 16)
                    } else {
                        ForEach(permissionManager.installedTargets) { target in
                            OnboardingAutomationRow(
                                target: target,
                                status: permissionManager.automationStatus[target.id] ?? .unknown
                            )
                        }
                    }
                }
                .padding(.horizontal, 32)
            }
            .padding(.top, 18)

            Spacer(minLength: 0)

            // Buttons
            VStack(spacing: 10) {
                Button {
                    permissionManager.openAutomationSettings()
                } label: {
                    Text("Open System Settings")
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(Color.tbPrimary)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .buttonStyle(.plain)
                .onHover { isHovered in isHovered ? NSCursor.pointingHand.push() : NSCursor.pop() }

                Button(action: onComplete) {
                    Text(hasAnyGranted ? "Continue →" : "Skip for Now")
                        .font(.system(size: 14, weight: .medium, design: .rounded))
                        .foregroundColor(hasAnyGranted ? .white : .white.opacity(0.75))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(hasAnyGranted ? Color.tbGreen : Color.white.opacity(0.1))
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .buttonStyle(.plain)
                .onHover { isHovered in isHovered ? NSCursor.pointingHand.push() : NSCursor.pop() }

                Button(action: onBack) {
                    Text("← Back")
                        .font(.system(size: 12, weight: .regular, design: .rounded))
                        .foregroundColor(.white.opacity(0.3))
                }
                .buttonStyle(.plain)
                .onHover { isHovered in isHovered ? NSCursor.pointingHand.push() : NSCursor.pop() }
            }
            .padding(.horizontal, 32)
            .padding(.bottom, 32)
        }
        .onAppear {
            guard !appeared else { return }
            appeared = true
            permissionManager.startPolling()
        }
        .onDisappear {
            permissionManager.stopPolling()
        }
        .onChange(of: allInstalledGranted) { _, granted in
            guard granted, !didAutoAdvance else { return }
            didAutoAdvance = true
            NSSound(named: "Pop")?.play()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) {
                onComplete()
            }
        }
    }

    private var hasAnyGranted: Bool {
        permissionManager.installedTargets.contains {
            permissionManager.automationStatus[$0.id] == .granted
        }
    }
}

/// Row for a single browser in the onboarding automation step.
private struct OnboardingAutomationRow: View {
    let target: AutomationTarget
    let status: AutomationPermissionStatus

    var body: some View {
        HStack(spacing: 12) {
            if let icon = target.icon {
                Image(nsImage: icon)
                    .resizable()
                    .frame(width: 28, height: 28)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            } else {
                Image(systemName: "app.fill")
                    .font(.system(size: 22))
                    .frame(width: 28, height: 28)
                    .foregroundColor(.white.opacity(0.3))
            }

            Text(target.name)
                .font(.system(size: 14, weight: .medium, design: .rounded))
                .foregroundColor(.white)

            Spacer()

            statusView
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.white.opacity(0.05))
                .shadow(color: Color.black.opacity(0.06), radius: 8, x: 0, y: 2)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(borderColor, lineWidth: 1)
        )
    }

    @ViewBuilder
    private var statusView: some View {
        switch status {
        case .granted:
            HStack(spacing: 4) {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundColor(.tbGreen)
                Text("Allowed")
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .foregroundColor(.tbGreen)
            }
        case .denied:
            HStack(spacing: 4) {
                Image(systemName: "xmark.circle.fill")
                    .foregroundColor(.tbRed)
                Text("Denied")
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .foregroundColor(.tbRed)
            }
        case .notDetermined:
            Button {
                PermissionManager.shared.requestAutomationPermission(for: target.id)
            } label: {
                Text("Allow")
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundColor(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 5)
                    .background(Color.tbPrimary)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
            .buttonStyle(.plain)
            .onHover { isHovered in isHovered ? NSCursor.pointingHand.push() : NSCursor.pop() }
        case .notRunning:
            Button {
                if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: target.id) {
                    NSWorkspace.shared.open(url)
                }
            } label: {
                Text("Open to Allow")
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundColor(.white.opacity(0.7))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 5)
                    .background(Color.white.opacity(0.1))
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
            .buttonStyle(.plain)
            .onHover { isHovered in isHovered ? NSCursor.pointingHand.push() : NSCursor.pop() }
        case .unknown:
            Text("—")
                .font(.system(size: 12))
                .foregroundColor(.white.opacity(0.3))
        }
    }

    private var borderColor: Color {
        switch status {
        case .granted: return Color.tbGreen.opacity(0.3)
        case .denied:  return Color.tbRed.opacity(0.3)
        default:       return Color.white.opacity(0.07)
        }
    }
}

// MARK: - Step 4: Screen Recording

private struct ScreenRecordingStepView: View {
    let onBack: () -> Void
    let onComplete: () -> Void

    @State private var isGranted: Bool = CGPreflightScreenCaptureAccess()
    @State private var didAutoAdvance = false
    @State private var didPlayGrantSound = false
    @State private var dotPulse = false

    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    private let instructions: [(String, String)] = [
        ("1", String(localized: "Click \"Request Access\" below")),
        ("2", String(localized: "In System Settings, enable TabBuddy under Screen & System Audio Recording")),
        ("3", String(localized: "Return here — TabBuddy detects it automatically")),
    ]

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                Circle()
                    .fill((isGranted ? Color.tbGreen : Color.tbPrimary).opacity(0.14))
                    .frame(width: 76, height: 76)

                Image(systemName: isGranted ? "checkmark.rectangle.fill" : "rectangle.dashed.badge.record")
                    .font(.system(size: 34))
                    .foregroundColor(isGranted ? .tbGreen : .tbPrimary)
                    .shadow(
                        color: (isGranted ? Color.tbGreen : Color.tbPrimary).opacity(0.4),
                        radius: 10, x: 0, y: 4
                    )
            }
            .animation(.spring(response: 0.45, dampingFraction: 0.5), value: isGranted)
            .padding(.top, 32)

            VStack(spacing: 8) {
                Text(isGranted ? "Screen Recording Allowed!" : "Enable Window Preview")
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                    .foregroundColor(.white)

                Text(isGranted
                     ? "TabBuddy can now show live window previews."
                     : "TabBuddy uses Screen Recording to show a thumbnail preview when you hover over a window. This is optional — you can skip it.")
                    .font(.system(size: 13, weight: .regular))
                    .multilineTextAlignment(.center)
                    .foregroundColor(.white.opacity(0.6))
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 36)
            }
            .padding(.top, 16)

            HStack(spacing: 7) {
                Circle()
                    .fill(isGranted ? Color.tbGreen : Color.tbYellow)
                    .frame(width: 8, height: 8)
                    .shadow(color: (isGranted ? Color.tbGreen : Color.tbYellow).opacity(0.9), radius: 4)
                    .scaleEffect(dotPulse ? 1.5 : 1.0)
                    .opacity(dotPulse ? 0.45 : 1.0)
                    .onAppear {
                        guard !isGranted else { return }
                        withAnimation(.easeInOut(duration: 0.85).repeatForever(autoreverses: true)) {
                            dotPulse = true
                        }
                    }
                Text(isGranted ? "Screen recording access granted" : "Waiting for screen recording access…")
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .foregroundColor(isGranted ? .tbGreen : .tbYellow)
            }
            .padding(.top, 14)
            .animation(.easeInOut(duration: 0.3), value: isGranted)

            if !isGranted {
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(instructions, id: \.0) { step, text in
                        PermissionInstructionRow(number: step, text: text)
                    }
                }
                .padding(.top, 24)
                .padding(.horizontal, 36)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }

            Spacer(minLength: 0)

            VStack(spacing: 10) {
                if !isGranted {
                    Button {
                        CGRequestScreenCaptureAccess()
                        // After requesting, open System Settings for the user
                        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
                            NSWorkspace.shared.open(url)
                        }
                    } label: {
                        Text("Request Access")
                            .font(.system(size: 14, weight: .semibold, design: .rounded))
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(Color.tbPrimary)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .onHover { isHovered in isHovered ? NSCursor.pointingHand.push() : NSCursor.pop() }
                }

                Button(action: onComplete) {
                    Text(isGranted ? "Continue →" : "Skip for Now")
                        .font(.system(size: 14, weight: isGranted ? .semibold : .medium, design: .rounded))
                        .foregroundColor(isGranted ? .white : .white.opacity(0.75))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(isGranted ? Color.tbGreen : Color.white.opacity(0.1))
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .animation(.easeInOut(duration: 0.3), value: isGranted)
                }
                .buttonStyle(.plain)
                .onHover { isHovered in isHovered ? NSCursor.pointingHand.push() : NSCursor.pop() }

                Button(action: onBack) {
                    Text("← Back")
                        .font(.system(size: 12, weight: .regular, design: .rounded))
                        .foregroundColor(.white.opacity(0.3))
                }
                .buttonStyle(.plain)
                .onHover { isHovered in isHovered ? NSCursor.pointingHand.push() : NSCursor.pop() }
            }
            .padding(.horizontal, 32)
            .padding(.bottom, 32)
        }
        .onReceive(timer) { _ in
            guard !isGranted else { return }
            let granted = CGPreflightScreenCaptureAccess()
            if granted {
                dotPulse = false
                withAnimation(.easeInOut(duration: 0.3)) { isGranted = true }
                if !didPlayGrantSound {
                    NSSound(named: "Pop")?.play()
                    didPlayGrantSound = true
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) {
                    guard !didAutoAdvance else { return }
                    didAutoAdvance = true
                    onComplete()
                }
            }
        }
    }
}

// MARK: - Step 5: Complete

private struct CompleteStepView: View {
    let onDone: () -> Void

    @ObservedObject private var wm = WindowManager.shared
    @State private var appeared = false

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 0)

            ZStack {
                Circle()
                    .fill(Color.tbGreen.opacity(0.10))
                    .frame(width: 100, height: 100)
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 58))
                    .foregroundColor(.tbGreen)
                    .shadow(color: Color.tbGreen.opacity(0.45), radius: 18, x: 0, y: 6)
            }
            .scaleEffect(appeared ? 1.0 : 0.3)
            .opacity(appeared ? 1 : 0)

            VStack(spacing: 8) {
                Text("You're all set!")
                    .font(.system(size: 28, weight: .bold, design: .rounded))
                    .foregroundColor(.white)
                    .padding(.top, 22)

                Text("TabBuddy is ready to use.")
                    .font(.system(size: 15, weight: .regular, design: .rounded))
                    .foregroundColor(.white.opacity(0.6))
            }
            .opacity(appeared ? 1 : 0)

            // Launch at Login toggle
            HStack {
                Text("Start at Login")
                    .font(.system(size: 14, weight: .medium, design: .rounded))
                    .foregroundColor(.white)
                Spacer()
                Toggle("", isOn: $wm.launchAtLogin)
                    .toggleStyle(.switch)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.white.opacity(0.05))
                    .shadow(color: Color.black.opacity(0.06), radius: 8, x: 0, y: 2)
            )
            .padding(.horizontal, 32)
            .padding(.top, 24)
            .opacity(appeared ? 1 : 0)

            Spacer(minLength: 0)

            Button(action: onDone) {
                Text("Start Using TabBuddy")
                    .font(.system(size: 16, weight: .bold, design: .rounded))
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(
                        LinearGradient(
                            colors: [Color.tbPrimary, Color.tbAccent],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .shadow(color: Color.tbPrimary.opacity(0.45), radius: 12, x: 0, y: 6)
            }
            .buttonStyle(.plain)
            .opacity(appeared ? 1 : 0)
            .padding(.horizontal, 32)
            .padding(.bottom, 40)
            .onHover { isHovered in isHovered ? NSCursor.pointingHand.push() : NSCursor.pop() }
        }
        .onAppear {
            withAnimation(.spring(response: 0.55, dampingFraction: 0.65).delay(0.1)) {
                appeared = true
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) {
                NSSound(named: "Glass")?.play()
            }
        }
    }
}

// MARK: - Shared Sub-Views

private struct FeatureRow: View {
    let icon: String
    let title: String
    let description: String
    let color: Color

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(color.opacity(0.20))
                    .frame(width: 46, height: 46)
                Image(systemName: icon)
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundColor(color)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .foregroundColor(.white)
                Text(description)
                    .font(.system(size: 11.5, weight: .regular, design: .rounded))
                    .foregroundColor(.white.opacity(0.60))
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 0)
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.white.opacity(0.05))
                .shadow(color: Color.black.opacity(0.06), radius: 8, x: 0, y: 2)
        )
    }
}

private struct PermissionInstructionRow: View {
    let number: String
    let text: String

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            ZStack {
                Circle()
                    .fill(Color.tbPrimary.opacity(0.15))
                    .frame(width: 26, height: 26)
                Text(number)
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .foregroundColor(.tbPrimary)
            }
            Text(text)
                .font(.system(size: 13, weight: .medium, design: .rounded))
                .foregroundColor(.white.opacity(0.82))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 3)
        }
    }
}

#Preview {
    OnboardingView()
}
