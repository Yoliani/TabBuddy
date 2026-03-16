//
//  Color+TabBuddy.swift
//  TabBuddy
//
//  Brand palette derived from the TabBuddy icon.
//

import SwiftUI

extension Color {
    // ── Blues ──────────────────────────────────────────────────────
    /// #50A0F0  — primary interactive accent
    static let tbPrimary      = Color(red: 80/255,  green: 160/255, blue: 240/255)
    /// #3B6FE0  — deep accent (borders, focus rings)
    static let tbAccent       = Color(red: 59/255,  green: 111/255, blue: 224/255)

    // ── Status ─────────────────────────────────────────────────────
    /// #EB5A46  — error / destructive
    static let tbRed          = Color(red: 235/255, green: 90/255,  blue: 70/255)
    /// #F2B63D  — warning / caution
    static let tbYellow       = Color(red: 242/255, green: 182/255, blue: 61/255)
    /// #66C24F  — success / OK
    static let tbGreen        = Color(red: 102/255, green: 194/255, blue: 79/255)
}
