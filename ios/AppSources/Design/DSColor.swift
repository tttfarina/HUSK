import SwiftUI
import UIKit
import ProfileCore

// Design system, part 1: colours. This file is the only place where a colour value is written.
// Neutral paper and one ink. The only colour of the app is the one of the spirit the person chose (`flame`).
// Every named colour has a light and a dark variant. The app follows the iPhone setting (nothing forces a scheme).
// Contrast: text at least 4.5:1 on every surface, outline of controls visible on it.
// Red is never used to say "late" or "wrong": only the bin is red.

/// The colour of the spirit. Views that read it are redrawn when it changes.
@Observable
final class SpiritPalette {
    static let shared = SpiritPalette()
    var look = SpiritLook()
    var colors: SpiritColors { SpiritColors(look.tint) }
}

/// The four tones of a spirit, from the darkest to the palest.
struct SpiritColors {
    let deep: UInt32
    let main: UInt32
    let light: UInt32
    let pale: UInt32

    init(_ tint: SpiritTint) {
        switch tint {
        case .ember: (deep, main, light, pale) = (0xC9583F, 0xE88A55, 0xF8C988, 0xFFF0CD)
        case .honey: (deep, main, light, pale) = (0xC98A34, 0xE6B257, 0xF6D98F, 0xFFF5D6)
        case .moss: (deep, main, light, pale) = (0x5D8A69, 0x8BB48C, 0xC3DBB4, 0xF1F7E2)
        case .mist: (deep, main, light, pale) = (0x4F7F9F, 0x83AEC6, 0xBCD8E2, 0xEFF9FA)
        case .plum: (deep, main, light, pale) = (0x7D648F, 0xAA8FB9, 0xD6C3DD, 0xF8F0FA)
        case .ash: (deep, main, light, pale) = (0x77736E, 0xA5A19A, 0xD0CCC4, 0xF7F5F0)
        }
    }

    /// Red, green and blue from 0 to 1, for the shaders.
    static func parts(_ hex: UInt32) -> (Double, Double, Double) {
        (Double((hex >> 16) & 0xFF) / 255, Double((hex >> 8) & 0xFF) / 255, Double(hex & 0xFF) / 255)
    }
}

enum DSColor {
    // MARK: The colour of the spirit
    static var flame: Color { Color(hex: SpiritPalette.shared.colors.main) }
    static var flameDeep: Color { Color(hex: SpiritPalette.shared.colors.deep) }
    /// Text or icon placed on `flame`.
    static let onFlame = Color(hex: 0x24171C)

    // MARK: Surfaces and text
    // Warm paper is local to the day and its moments.
    static let dayPaper = Color(light: 0xF9F8F5, dark: 0x151412)
    static let daySheet = Color(light: 0xFFFFFF, dark: 0x201F1D)
    static let dayLine = Color(light: 0xEAE7E0, dark: 0x34312E)
    static let dayInk = Color(light: 0x272420, dark: 0xF4EFE6)
    static let daySecondary = Color(light: 0x716B63, dark: 0xB6ADA3)
    static let background = Color(light: 0xF7F7F6, dark: 0x0F0F10)
    static let surface = Color(light: 0xFFFFFF, dark: 0x18181A)
    /// The sheet a list is written on.
    static let sheet = Color(light: 0xFDFDFC, dark: 0x1A1A1B)
    /// A slightly deeper surface, for fields and tracks.
    static let surfaceMuted = Color(light: 0xEEEEEC, dark: 0x262628)
    static let textPrimary = Color(light: 0x1B1B1C, dark: 0xECECEA)
    static let textSecondary = Color(light: 0x6B6B6D, dark: 0x98989B)
    /// Hairlines and empty tracks: decoration only.
    static let separator = Color(light: 0xE8E8E7, dark: 0x2A2A2C)
    /// The outline of something that can be ticked or chosen.
    static let control = Color(light: 0xA6A6A8, dark: 0x5F5F63)

    // MARK: The greys of the drawings
    static let clay0 = Color(light: 0x46423C, dark: 0x7C766D)
    static let clay1 = Color(light: 0x756E65, dark: 0x989085)
    static let clay2 = Color(light: 0x9B9388, dark: 0xAFA79C)
    static let clay3 = Color(light: 0xBDB4A7, dark: 0xC6BEB3)
    static let clay4 = Color(light: 0xD3CABD, dark: 0xD8D1C6)
    static let clay5 = Color(light: 0xE3DBCF, dark: 0xEBE5DB)

    // MARK: Ink used as a fill (main button, chosen day)
    static let accent = Color(light: 0x1B1B1C, dark: 0xECECEA)
    /// Text or icon placed on `accent`.
    static let onAccent = Color(light: 0xF7F7F6, dark: 0x0F0F10)
    static let accentSoft = surfaceMuted
    /// The bin a task is dropped in.
    static let bin = Color(light: 0xC8321F, dark: 0xFF5A48)
    /// A word that can be touched.
    static let accentText = textPrimary
    /// A quiet "done", for checked tasks (never a warning colour).
    static let done = houseworkInk

    // MARK: Categories: an ink (line, icon, word) and a wash (fill, text on top is `textPrimary`)
    static let slateInk = Color(light: 0x35566E, dark: 0xA5C4DA)
    static let stoneInk = Color(light: 0x625A5F, dark: 0xC2B8BE)
    static let shoppingInk = Color(light: 0x684C28, dark: 0xE6C691)
    static let houseworkInk = Color(light: 0x365741, dark: 0xABD0B2)
    static let workInk = Color(light: 0x58437A, dark: 0xCDBBF2)
    static let otherInk = Color(light: 0x6A4F47, dark: 0xD9BCB2)
    static let clayInk = Color(light: 0x8A4330, dark: 0xEDB09D)
    static let celadonInk = Color(light: 0x2C5F62, dark: 0x9CCBCB)
    static let indigoInk = Color(light: 0x3D4C80, dark: 0xB4BFEA)

    static let shopping = surfaceMuted
    static let housework = surfaceMuted
    static let work = surfaceMuted
    static let other = surfaceMuted

    // MARK: Moments of the day
    static let morning = shopping
    static let afternoon = housework
    static let evening = work
    static let anytime = other

    // MARK: Growing element (drawn in code)
    /// Its eyes and mouth.
    static let avatarInk = Color(hex: 0x3B2B2B)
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
