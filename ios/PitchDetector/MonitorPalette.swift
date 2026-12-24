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

    static func whiteKey(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 0.835, green: 0.847, blue: 0.867) : Color.white
    }

    static func blackKey(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 0.145, green: 0.157, blue: 0.180) : Color(red: 0.173, green: 0.192, blue: 0.227)
    }
}
