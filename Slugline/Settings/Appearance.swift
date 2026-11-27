import AppKit
import SwiftUI

/// Light, dark, or follow the Mac.
enum AppearancePreference: String, CaseIterable, Identifiable {
    case system, light, dark

    static let key = "appearance"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: "Match System"
        case .light: "Light"
        case .dark: "Dark"
        }
    }

    static var current: AppearancePreference {
        AppearancePreference(rawValue: UserDefaults.standard.string(forKey: key) ?? "") ?? .system
    }

    var nsAppearance: NSAppearance? {
        switch self {
        case .system: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
    }

    @MainActor
    static func apply(_ preference: AppearancePreference = .current) {
        NSApp.appearance = preference.nsAppearance
    }
}
