#if os(macOS)
/// Which theme goes with each of the system's appearances, by the names of their files.
struct ThemeChoice: Equatable {
    var light = "transom-light"
    var dark = "transom-dark"

    subscript(appearance: ThemeFile.Appearance) -> String {
        get { appearance == .dark ? dark : light }
        set {
            if appearance == .dark {
                dark = newValue
            } else {
                light = newValue
            }
        }
    }
}

extension ThemeChoice {
    private static let lightName = "lightTheme"
    private static let darkName = "darkTheme"

    init(_ values: [String: Any]) {
        light = values[Self.lightName] as? String ?? light
        dark = values[Self.darkName] as? String ?? dark
    }

    var values: [String: Any] {
        [Self.lightName: light, Self.darkName: dark]
    }

    static func name(for appearance: ThemeFile.Appearance) -> String {
        appearance == .dark ? darkName : lightName
    }
}
#endif
