import SwiftUI

enum MonitorPalette {
    static func canvas(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 0.078, green: 0.075, blue: 0.067) : Color(red: 0.957, green: 0.945, blue: 0.922)
    }

    static func ink(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 0.929, green: 0.910, blue: 0.875) : Color(red: 0.122, green: 0.110, blue: 0.094)
    }

    static func muted(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 0.639, green: 0.612, blue: 0.569) : Color(red: 0.486, green: 0.463, blue: 0.424)
    }

    static func curve(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 0.557, green: 0.816, blue: 0.776) : Color(red: 0.141, green: 0.369, blue: 0.349)
    }

    static func record(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 0.831, green: 0.471, blue: 0.361) : Color(red: 0.710, green: 0.322, blue: 0.227)
    }

    static func pause(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 0.831, green: 0.624, blue: 0.361) : Color(red: 0.690, green: 0.478, blue: 0.220)
    }

    static func playhead(_ scheme: ColorScheme) -> Color {
        record(scheme).opacity(0.85)
    }
}
