import SwiftUI

extension Color {
    init(hex: UInt32, alpha: Double = 1) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: alpha
        )
    }

    // Palette from the "Vastu Talks (Make)" design (same as Android's Color.kt).
    static let vastuPrimary = Color(hex: 0x6C5CE7)
    static let vastuIndigo = Color(hex: 0x4F46E5)
    static let vastuPrimaryDark = Color(hex: 0x3D2B9E)
    static let vastuPrimarySoft = Color(hex: 0xF3F0FF)
    static let vastuLilac = Color(hex: 0xC084FC)
    static let vastuSun = Color(hex: 0xFFD93D)
    static let vastuCoral = Color(hex: 0xFF6B6B)

    // Night hero (login / register / Anayra / scan analysis)
    static let nightDeep = Color(hex: 0x0F0B2E)
    static let nightMid = Color(hex: 0x241A5C)
    static let nightPlum = Color(hex: 0x3B1D6E)
    static let nightOrbCore = Color(hex: 0x14103A)

    // Text
    static let textPrimary = Color(hex: 0x1A202C)
    static let textBody = Color(hex: 0x4A5568)
    static let textSecondary = Color(hex: 0x718096)
    static let textHint = Color(hex: 0xA0AEC0)

    // Surfaces
    static let surfaceLight = Color(hex: 0xF7F7FB)
    static let cardWhite = Color.white
    static let inputFill = Color(hex: 0xF6F6F9)
    /// The design's red " *" on required fields.
    static let requiredRed = Color(hex: 0xE53E3E)
    static let cardBorder = Color(hex: 0xECECF3)
    static let dividerLine = Color(hex: 0xEFEFF4)

    // States
    static let success = Color(hex: 0x16A34A)
    static let danger = Color(hex: 0xEF4444)
    static let onlineGreen = Color(hex: 0x22C55E)
    static let starGold = Color(hex: 0xF5B301)
    static let whatsAppGreen = Color(hex: 0x25D366)
    static let errorText = Color(hex: 0xEF4444)
    static let endCallRed = Color(hex: 0xF56565)
    /// The Partner app's gold accent.
    static let partnerGold = Color(hex: 0xFFD93D)

    // Older names still used around the app, mapped onto the new palette.
    static let vastuVioletStart = vastuPrimary
    static let vastuVioletEnd = vastuIndigo
    static let vastuPinkEnd = Color(hex: 0xDB2777)
    static let vastuCharcoal = textPrimary
    static let vastuCopper = vastuCoral
    static let vastuSaffron = vastuSun
    static let vastuCream = Color(hex: 0xFBF6EE)
    static let walletGold = vastuSun
    static let walletGoldDark = Color(hex: 0xCA8A04)
    static let onboardingPinkStart = Color(hex: 0xF472B6)
    static let onboardingPinkEnd = Color(hex: 0xDB2777)
    static let onboardingGreenStart = Color(hex: 0x51CF66)
    static let onboardingGreenEnd = Color(hex: 0x16A34A)

    // Whiteboard / sketch colors
    static let boardBlue = Color(hex: 0x3E8EDE)
    static let boardRed = Color(hex: 0xE24C4C)
    static let boardGreen = Color(hex: 0x4CAF7A)
}

enum Gradients {
    /// Dark hero at the top of sign in / create account.
    static let night = LinearGradient(colors: [.nightDeep, .nightMid, .nightPlum], startPoint: .topLeading, endPoint: .bottomTrailing)
    static let auth = night
    /// Soft lavender wash behind onboarding, expert detail and chat.
    static let softWash = LinearGradient(colors: [Color(hex: 0xEEF2FF), Color(hex: 0xFAF5FF), Color(hex: 0xFDF2F8)],
                                         startPoint: .topLeading, endPoint: .bottomTrailing)
    static let primaryButton = LinearGradient(colors: [.vastuPrimary, .vastuIndigo], startPoint: .leading, endPoint: .trailing)
    static let primaryHorizontal = primaryButton
    /// "AI Vastu" headline highlight.
    static let sunsetText = LinearGradient(colors: [.vastuSun, Color(hex: 0xF472B6), .vastuLilac], startPoint: .leading, endPoint: .trailing)
    /// Behind calls with a human expert.
    static let expertCall = LinearGradient(colors: [Color(hex: 0x6C5CE7), Color(hex: 0x7E22CE), Color(hex: 0x3730A3)],
                                           startPoint: .topLeading, endPoint: .bottomTrailing)
}

/// Shared tones for the agent call's dark surfaces.
enum CallTones {
    static let ink = Color(hex: 0x110F18)
    static let surface = Color(hex: 0x1C1927)
    static let surfaceRaised = Color(hex: 0x262236)
    static let hairline = Color.white.opacity(0.08)
    static let textPrimary = Color(hex: 0xF4F2FA)
    static let textMuted = Color(hex: 0x9D98B3)
}

extension Font {
    /// Poppins, the design's typeface (bundled in Resources/Fonts). Bold by
    /// default, as most of the older screens expect.
    static func vt(_ size: CGFloat, _ weight: Font.Weight = .bold) -> Font {
        let name: String
        switch weight {
        case .bold, .heavy, .black: name = "Poppins-Bold"
        case .semibold: name = "Poppins-SemiBold"
        case .medium: name = "Poppins-Medium"
        default: name = "Poppins-Regular"
        }
        return .custom(name, size: size)
    }
}

/// "Ananya Verma" -> "AV", for avatar placeholders.
func initials(_ name: String) -> String {
    name.split(separator: " ").compactMap { $0.first }.prefix(2).map(String.init).joined().uppercased()
}

func pravatarURL(_ seed: String) -> URL? {
    URL(string: "https://i.pravatar.cc/300?u=\(seed.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? seed)")
}

extension View {
    /// Every screen draws its own header, like the Android app.
    func hiddenNavigationBar() -> some View {
        toolbar(.hidden, for: .navigationBar)
    }
}
