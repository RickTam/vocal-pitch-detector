import SwiftUI

enum MonitorPalette {
    static func canvas(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 0.043, green: 0.047, blue: 0.059) : Color(red: 0.925, green: 0.937, blue: 0.949)
    }

    static func ink(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 0.953, green: 0.957, blue: 0.965) : Color(red: 0.071, green: 0.078, blue: 0.102)
    }

    static func muted(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 0.604, green: 0.631, blue: 0.671) : Color(red: 0.431, green: 0.455, blue: 0.502)
    }

    static func curve(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 0.431, green: 0.831, blue: 0.910) : Color(red: 0.047, green: 0.431, blue: 0.510)
    }

    static func record(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 1.000, green: 0.353, blue: 0.314) : Color(red: 0.886, green: 0.239, blue: 0.204)
    }

    static func pause(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 0.941, green: 0.698, blue: 0.290) : Color(red: 0.851, green: 0.467, blue: 0.024)
    }

    static func playhead(_ scheme: ColorScheme) -> Color {
        record(scheme).opacity(0.9)
    }

    static func keyBed(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 0.071, green: 0.078, blue: 0.102) : Color(red: 0.875, green: 0.894, blue: 0.910)
    }

    static func whiteKeyBack(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 0.690, green: 0.710, blue: 0.738) : Color(red: 0.955, green: 0.960, blue: 0.966)
    }

    static func whiteKeyFront(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 0.760, green: 0.778, blue: 0.804) : Color(red: 0.988, green: 0.990, blue: 0.992)
    }

    static func whiteKeySeam(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 0.455, green: 0.478, blue: 0.514) : Color(red: 0.800, green: 0.824, blue: 0.848)
    }

    static func blackKeyTop(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 0.196, green: 0.212, blue: 0.239) : Color(red: 0.227, green: 0.247, blue: 0.278)
    }

    static func blackKeyBottom(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 0.118, green: 0.129, blue: 0.149) : Color(red: 0.145, green: 0.161, blue: 0.184)
    }
}
