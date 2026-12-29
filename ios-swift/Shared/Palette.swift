import SwiftUI

extension Color {
    /// Farben für helle und dunkle Darstellung.
    private init(light: UInt32, dark: UInt32) {
        self.init(uiColor: UIColor { UIColor(rgb: $0.userInterfaceStyle == .dark ? dark : light) })
    }
    init(hex: String) { self.init(uiColor: UIColor(rgb: UInt32(hex.dropFirst(), radix: 16) ?? 0x3B82F6)) }

    static let screen = Color(light: 0xF2F2F7, dark: 0x080B10)
    static let card = Color(light: 0xFFFFFF, dark: 0x0F1219)
    static let inset = Color(light: 0xE8E9F0, dark: 0x151B27)
    static let line = Color(light: 0xE2E4EA, dark: 0x252D3D)
    static let gold = Color(light: 0x946200, dark: 0xFBBF24)
    static let flame = Color(light: 0xC2410C, dark: 0xFB923C)
    static let done = Color(light: 0x15803D, dark: 0x4ADE80)
    static let onBright = Color(light: 0xFFFFFF, dark: 0x080B10)
    /// Kräftiges Türkis, auch als Text und Linie gut lesbar.
    static let sea = Color(light: 0x0F766E, dark: 0x2DD4BF)
    /// Das Systemviolett wirkt fast wie Magenta. Dieses ist klar violett und in beiden Darstellungen gut lesbar.
    static let violet = Color(light: 0x6E3DEB, dark: 0x946BFF)
}

private extension UIColor {
    convenience init(rgb: UInt32) {
        self.init(red: CGFloat(rgb >> 16 & 255) / 255, green: CGFloat(rgb >> 8 & 255) / 255, blue: CGFloat(rgb & 255) / 255, alpha: 1)
    }
}

extension Font {
    /// Schmale, kräftige Titel und Zahlen.
    static func display(_ style: Font.TextStyle) -> Font { .system(style).weight(.heavy).width(.condensed) }
}
