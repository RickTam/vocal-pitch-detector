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
        scheme == .dark ? Color(red: 0.745, green: 0.765, blue: 0.792) : Color(red: 0.945, green: 0.953, blue: 0.961)
    }

    static func whiteKeyFront(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 0.886, green: 0.898, blue: 0.914) : Color.white
    }

    static func whiteKeySeam(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 0.420, green: 0.447, blue: 0.490) : Color(red: 0.745, green: 0.776, blue: 0.808)
    }

    static func blackKeyTop(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 0.255, green: 0.278, blue: 0.318) : Color(red: 0.275, green: 0.302, blue: 0.345)
    }

    static func blackKeyBottom(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 0.086, green: 0.094, blue: 0.114) : Color(red: 0.102, green: 0.118, blue: 0.141)
    }

    static func blackKeyHighlight(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color.white.opacity(0.22) : Color.white.opacity(0.28)
    }
}
