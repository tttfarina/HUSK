import SwiftUI
import UIKit
import ProfileCore

// Design system, part 1: colours. This file is the only place where a colour value is written.
// Palette of the Figma file "App Iphone", Page 1: cream paper, aubergine, powder rose. The dark values are derived from
// it. Same values as design/tokens.css: change both together.
// Every named colour has a light and a dark variant. The app follows the iPhone setting (nothing forces a scheme).
// Contrast: text at least 4.5:1 on every surface and wash, outline of controls at least 3:1.
// Red is never used to say "late" or "wrong".

enum DSColor {
    // MARK: Surfaces and text
    static let background = Color(light: 0xFCF8F4, dark: 0x1B1119)
    static let surface = Color(light: 0xFFFFFF, dark: 0x281A25)
    /// A slightly deeper surface, for fields and tracks.
    static let surfaceMuted = Color(light: 0xF6EEE9, dark: 0x33232F)
    static let textPrimary = Color(light: 0x2A1825, dark: 0xF8EEF2)
    static let textSecondary = Color(light: 0x6F5D69, dark: 0xC5B2BE)
    /// Hairlines and empty tracks: decoration only.
    static let separator = Color(light: 0xEBDDDC, dark: 0x45323F)
    /// The outline of something that can be ticked or chosen.
    static let control = Color(light: 0x8A7583, dark: 0x95818E)

    // MARK: Accent
    static let accent = Color(light: 0x351B30, dark: 0xFFD0DF)
    /// Text or icon placed on `accent`.
    static let onAccent = Color(light: 0xFFFFFF, dark: 0x2A1527)
    static let accentSoft = Color(light: 0xF7E4EB, dark: 0x402838)
    /// Accent used as text on the background, the surface or `accentSoft`.
    static let accentText = Color(light: 0x83334F, dark: 0xF7B9CD)
    /// A quiet "done", for checked tasks (never a warning colour).
    static let done = houseworkInk

    /// The star on an `accent` disc: rose on aubergine, or aubergine on rose at night.
    static let star = Color(light: 0xFFD0DF, dark: 0x351B30)

    // MARK: Categories: an ink (line, icon, word) and a wash (fill, text on top is `textPrimary`)
    static let slateInk = Color(light: 0x35566E, dark: 0xA5C4DA)
    static let stoneInk = Color(light: 0x625A5F, dark: 0xC2B8BE)
    static let shoppingInk = Color(light: 0x684C28, dark: 0xE6C691)
    static let houseworkInk = Color(light: 0x365741, dark: 0xABD0B2)
    static let workInk = Color(light: 0x58437A, dark: 0xCDBBF2)
    static let otherInk = Color(light: 0x83334F, dark: 0xF7B9CD)
    static let clayInk = Color(light: 0x8A4330, dark: 0xEDB09D)
    static let celadonInk = Color(light: 0x2C5F62, dark: 0x9CCBCB)
    static let indigoInk = Color(light: 0x3D4C80, dark: 0xB4BFEA)

    static let shopping = Color(light: 0xF7ECD9, dark: 0x3B2E22)
    static let housework = Color(light: 0xE4EEE3, dark: 0x26352B)
    static let work = Color(light: 0xEEE7F9, dark: 0x352B47)
    static let other = Color(light: 0xF7E4EB, dark: 0x402838)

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
