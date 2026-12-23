import SwiftUI
import UIKit
import ProfileCore

// Design system, part 1: colours. This file is the only place where a colour value is written.
// Washi paper, sumi ink and one organic accent (pine). Same values as design/tokens.css: change both together.
// Every named colour has a light and a dark variant. The app follows the iPhone setting (nothing forces a scheme).
// Contrast: text at least 4.5:1 on every surface and wash, outline of controls at least 3:1.
// Red is never used to say "late" or "wrong".

enum DSColor {
    // MARK: Surfaces and text
    static let background = Color(light: 0xF9F9F7, dark: 0x1A1A19)
    static let surface = Color(light: 0xFFFFFF, dark: 0x232321)
    /// A slightly deeper surface, for fields and tracks.
    static let surfaceMuted = Color(light: 0xF1F0EC, dark: 0x2C2C29)
    static let textPrimary = Color(light: 0x222220, dark: 0xEDECE6)
    static let textSecondary = Color(light: 0x5F5E58, dark: 0xB5B3AA)
    /// Hairlines and empty tracks: decoration only.
    static let separator = Color(light: 0xDFDFDC, dark: 0x383836)
    /// The outline of something that can be ticked or chosen.
    static let control = Color(light: 0x85837B, dark: 0x85837B)

    // MARK: Accent
    static let accent = Color(light: 0x4A6350, dark: 0xA9C2A9)
    /// Text or icon placed on `accent`.
    static let onAccent = Color(light: 0xFFFFFF, dark: 0x1A211B)
    static let accentSoft = Color(light: 0xE8EDE6, dark: 0x2C352D)
    /// Accent used as text on the background, the surface or `accentSoft`.
    static let accentText = Color(light: 0x3F5745, dark: 0xB9CFB8)
    /// A quiet "done", for checked tasks (never a warning colour).
    static let done = accent

    // MARK: Categories: an ink (line, icon, word) and a wash (fill, text on top is `textPrimary`)
    static let shoppingInk = Color(light: 0x80571F, dark: 0xD9B57E)
    static let houseworkInk = Color(light: 0x3F6276, dark: 0x9DBDCF)
    static let workInk = Color(light: 0x6C5470, dark: 0xCBB0CE)
    static let otherInk = Color(light: 0x64625B, dark: 0xBAB8AE)
    static let clayInk = Color(light: 0x8A4F3D, dark: 0xDDAA98)
    static let celadonInk = Color(light: 0x3A6661, dark: 0x9CC5BF)
    static let indigoInk = Color(light: 0x4F5B7C, dark: 0xAEB9D8)

    static let shopping = Color(light: 0xF5EEE1, dark: 0x35302A)
    static let housework = Color(light: 0xE8EEF1, dark: 0x29323A)
    static let work = Color(light: 0xF0EBF0, dark: 0x342E36)
    static let other = Color(light: 0xEFEEE9, dark: 0x2F2F2C)

    // MARK: Moments of the day
    static let morning = shopping
    static let afternoon = housework
    static let evening = work
    static let anytime = other

    // MARK: Assistant avatar (same in light and dark: dusty bodies with a dark face)
    static func avatar(_ color: AvatarColor) -> Color {
        switch color {
        case .coral: return Color(hex: 0xE0A797)
        case .apricot: return Color(hex: 0xE3C09A)
        case .butter: return Color(hex: 0xE4D3A0)
        case .mint: return Color(hex: 0xB3CDBB)
        case .sky: return Color(hex: 0xA9C4D3)
        case .lilac: return Color(hex: 0xC5B9D2)
        case .rose: return Color(hex: 0xDDB6BE)
        case .sage: return Color(hex: 0xBCCBA8)
        }
    }
    /// Eyes, mouth and glasses of the avatar. At least 6:1 on every avatar colour.
    static let avatarInk = Color(hex: 0x3B2B2B)
    static let avatarBlush = Color(hex: 0xCF8E8C)
    static let avatarPink = Color(hex: 0xB9707F)
    static let avatarGold = Color(hex: 0xCBA552)

    // MARK: Growing element (drawn in code)
    static let leaf = Color(hex: 0x7D9B76)
    static let leafDark = Color(hex: 0x5C7D5E)
    static let stem = Color(hex: 0x6A8A68)
    static let trunk = Color(hex: 0x7C6350)
    static let soil = Color(hex: 0x6E5A4A)
    static let seed = Color(hex: 0xB89A6C)
    static let blossomPink = Color(hex: 0xD9A9B0)
    static let blossomYellow = Color(hex: 0xDBBE7C)
    static let blossomLilac = Color(hex: 0xB3A8C6)
    static let blossomWhite = Color(hex: 0xF6F1E7)
    static let fruit = Color(hex: 0xD19A64)
    static let grass = Color(light: 0xC3CEB9, dark: 0x3C4A3D)
    static let grassFront = Color(light: 0xAFBDA5, dark: 0x334034)

    // MARK: Sky of the growth scene, by moment of the day
    static func skyTop(_ moment: DSDayMoment) -> Color {
        switch moment {
        case .morning: return Color(light: 0xF3E9DA, dark: 0x2E2A28)
        case .day: return Color(light: 0xDFE8EB, dark: 0x252D32)
        case .evening: return Color(light: 0xEADDDD, dark: 0x312A2F)
        case .night: return Color(light: 0xCFD3DB, dark: 0x1D1F25)
        }
    }

    static func skyBottom(_ moment: DSDayMoment) -> Color {
        switch moment {
        case .morning: return Color(light: 0xF9F5EC, dark: 0x3A3531)
        case .day: return Color(light: 0xF3F6F5, dark: 0x303A3F)
        case .evening: return Color(light: 0xF6EEE6, dark: 0x40373B)
        case .night: return Color(light: 0xE6E8EB, dark: 0x292C34)
        }
    }

    static let sun = Color(hex: 0xDBBE7C)
    static let moon = Color(hex: 0xF1EAD2)
    static let cloud = Color(light: 0xFFFFFF, dark: 0x4A4A47)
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
