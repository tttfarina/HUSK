import SwiftUI
import UIKit
import ProfileCore

// Design system, part 1: colours. This file is the only place where a colour value is written.
// Every named colour has a light and a dark variant that are designed, not just inverted. The app follows the
// iPhone setting (nothing forces a scheme). Contrast checked (WCAG 2.x, ratio of the text colour on its background):
//   light: text on background 14.4, on surface 15.2; secondary text 7.0 / 7.4; white on accent 5.8;
//   dark:  text 15.5 / 13.5; secondary 9.3 / 8.2; dark text on accent 8.6.
//   Text on every soft tint (moments, domains): at least 11.3 (primary) and 5.5 (secondary) in light, 10.3 and 6.2 in dark.
// Palette: warm pastels. Red is never used to say "late" or "wrong".

enum DSColor {
    // MARK: Surfaces and text
    static let background = Color(light: 0xFFF8F1, dark: 0x1C1822)
    static let surface = Color(light: 0xFFFFFF, dark: 0x292330)
    /// A slightly deeper surface, for fields and tracks.
    static let surfaceMuted = Color(light: 0xF6ECE2, dark: 0x352E3D)
    static let textPrimary = Color(light: 0x2A2330, dark: 0xF7F0E9)
    static let textSecondary = Color(light: 0x5C5263, dark: 0xC4BACB)
    /// Thin lines and empty ring tracks.
    static let separator = Color(light: 0xE6D9CC, dark: 0x453C4E)

    // MARK: Accent
    static let accent = Color(light: 0xB23E2A, dark: 0xFF9F80)
    /// Text or icon placed on `accent`.
    static let onAccent = Color(light: 0xFFFFFF, dark: 0x2A1710)
    static let accentSoft = Color(light: 0xFFE3D6, dark: 0x4A2C26)
    /// Accent used as text on the background, the surface or `accentSoft`.
    static let accentText = Color(light: 0x9A3322, dark: 0xFFB59B)
    /// A quiet "done" green, for checked tasks (never a warning colour).
    static let done = Color(light: 0x2A7050, dark: 0x8FD9B2)

    // MARK: Moments of the day and life domains (soft fills, text on top is `textPrimary`)
    static let morning = Color(light: 0xFFEFC2, dark: 0x3D3420)
    static let afternoon = Color(light: 0xD7EBFA, dark: 0x1F3243)
    static let evening = Color(light: 0xE4DAF6, dark: 0x312A47)
    static let anytime = Color(light: 0xDCEFE0, dark: 0x223829)

    static let shopping = Color(light: 0xFFE0CC, dark: 0x4A3226)
    static let housework = Color(light: 0xD9F0E3, dark: 0x233E31)
    static let work = Color(light: 0xD7E8FA, dark: 0x22364D)
    static let other = Color(light: 0xEADFF5, dark: 0x382C48)

    // MARK: Assistant avatar (same in light and dark: pastel bodies with a dark face)
    static func avatar(_ color: AvatarColor) -> Color {
        switch color {
        case .coral: return Color(hex: 0xFF9E8A)
        case .apricot: return Color(hex: 0xFFC48A)
        case .butter: return Color(hex: 0xFFE08A)
        case .mint: return Color(hex: 0xA8E6C3)
        case .sky: return Color(hex: 0x9CD3F5)
        case .lilac: return Color(hex: 0xC9B6F2)
        case .rose: return Color(hex: 0xFFB3CC)
        case .sage: return Color(hex: 0xB7D9A0)
        }
    }
    /// Eyes, mouth and glasses of the avatar. At least 6.7:1 on every avatar colour.
    static let avatarInk = Color(hex: 0x3B2B2B)
    static let avatarBlush = Color(hex: 0xFF8FA3)
    static let avatarPink = Color(hex: 0xF06C9B)
    static let avatarGold = Color(hex: 0xFFC93C)

    // MARK: Growing element (drawn in code)
    static let leaf = Color(hex: 0x58B368)
    static let leafDark = Color(hex: 0x3E8E55)
    static let stem = Color(hex: 0x4A9A5E)
    static let trunk = Color(hex: 0x8A5A3C)
    static let soil = Color(hex: 0x7A5238)
    static let seed = Color(hex: 0xC99A5B)
    static let blossomPink = Color(hex: 0xFF9DBB)
    static let blossomYellow = Color(hex: 0xFFD45C)
    static let blossomLilac = Color(hex: 0xB9A2F0)
    static let blossomWhite = Color(hex: 0xFFF6EA)
    static let fruit = Color(hex: 0xFFAA5C)
    static let grass = Color(light: 0x9BD6A0, dark: 0x2F6B45)
    static let grassFront = Color(light: 0x7CC587, dark: 0x255A39)

    // MARK: Sky of the growth scene, by moment of the day
    static func skyTop(_ moment: DSDayMoment) -> Color {
        switch moment {
        case .morning: return Color(light: 0xFFE4C4, dark: 0x3A3050)
        case .day: return Color(light: 0xBFE3FA, dark: 0x1F3A57)
        case .evening: return Color(light: 0xF6C6D8, dark: 0x40305A)
        case .night: return Color(light: 0x9CA8E0, dark: 0x141B3A)
        }
    }

    static func skyBottom(_ moment: DSDayMoment) -> Color {
        switch moment {
        case .morning: return Color(light: 0xFFF3DE, dark: 0x5A4560)
        case .day: return Color(light: 0xE6F5FF, dark: 0x2F5578)
        case .evening: return Color(light: 0xFFE6D2, dark: 0x6A4468)
        case .night: return Color(light: 0xC9D0F2, dark: 0x25305E)
        }
    }

    static let sun = Color(hex: 0xFFD45C)
    static let moon = Color(hex: 0xFFF3C9)
    static let cloud = Color(light: 0xFFFFFF, dark: 0x5E5882)
}

/// The moment of the day the growth scene is painted for.
enum DSDayMoment: Equatable {
    case morning, day, evening, night

    /// 5-11 morning, 11-17 day, 17-21 evening, otherwise night.
    init(hour: Int) {
        switch hour {
        case 5..<11: self = .morning
        case 11..<17: self = .day
        case 17..<21: self = .evening
        default: self = .night
        }
    }
}

// MARK: - Building colours

extension Color {
    /// A colour that is `light` in light mode and `dark` in dark mode (0xRRGGBB).
    init(light: UInt32, dark: UInt32) {
        self = Color(UIColor { traits in
            UIColor(hex: traits.userInterfaceStyle == .dark ? dark : light)
        })
    }

    /// A colour that is the same in light and dark mode (0xRRGGBB).
    init(hex: UInt32) {
        self = Color(UIColor(hex: hex))
    }
}

private extension UIColor {
    convenience init(hex: UInt32) {
        self.init(
            red: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: 1)
    }
}
