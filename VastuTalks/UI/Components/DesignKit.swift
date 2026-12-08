import SwiftUI

// Shared pieces of the "Vastu Talks (Make)" design (Android's DesignKit.kt).

/// The app mark: a compass ring with a yellow needle.
struct CompassMark: View {
    var size: CGFloat
    var ring: Color = .white
    var needle: Color = .vastuSun

    var body: some View {
        Canvas { ctx, sz in
            let s = min(sz.width, sz.height) / 24
            let circle = Path(ellipseIn: CGRect(x: 2 * s, y: 2 * s, width: 20 * s, height: 20 * s))
            ctx.stroke(circle, with: .color(ring), lineWidth: 1.6 * s)
            var p = Path()
            p.move(to: CGPoint(x: 16.24 * s, y: 7.76 * s))
            p.addLine(to: CGPoint(x: 14.12 * s, y: 14.12 * s))
            p.addLine(to: CGPoint(x: 7.76 * s, y: 16.24 * s))
            p.addLine(to: CGPoint(x: 9.88 * s, y: 9.88 * s))
            p.closeSubpath()
            ctx.fill(p, with: .color(needle))
        }
        .frame(width: size, height: size)
    }
}

/// Anayra's orb: a spinning rainbow ring around a dark core with the compass.
struct AiOrb: View {
    var size: CGFloat
    var spinSeconds: Double = 6
    var ringWidth: CGFloat = 4
    var iconSize: CGFloat?
    var animated = true

    @State private var angle: Double = 0

    var body: some View {
        ZStack {
            Circle()
                .fill(RadialGradient(colors: [Color.vastuLilac.opacity(0.45), .clear], center: .center,
                                     startRadius: 0, endRadius: size * 0.62))
                .frame(width: size * 1.24, height: size * 1.24)
            Circle()
                .fill(AngularGradient(colors: [.vastuLilac, Color(hex: 0x6366F1), Color(hex: 0xF472B6), .vastuSun, .vastuLilac],
                                      center: .center))
                .rotationEffect(.degrees(angle))
            Circle()
                .fill(RadialGradient(colors: [Color(hex: 0x3B2F8F), .nightOrbCore], center: .center,
                                     startRadius: 0, endRadius: size / 2))
                .padding(ringWidth)
            CompassMark(size: iconSize ?? size * 0.4)
        }
        .frame(width: size, height: size)
        .onAppear {
            guard animated else { return }
            withAnimation(.linear(duration: spinSeconds).repeatForever(autoreverses: false)) { angle = 360 }
        }
    }
}

/// Night-sky panel with violet/pink glows and a faint dot grid.
struct NightHeroBackground: View {
    var body: some View {
        GeometryReader { geo in
            ZStack {
                Gradients.night
                Circle()
                    .fill(RadialGradient(colors: [Color.vastuPrimary.opacity(0.55), .clear], center: .center, startRadius: 0, endRadius: 260))
                    .frame(width: 520, height: 520)
                    .position(x: geo.size.width, y: 0)
                Circle()
                    .fill(RadialGradient(colors: [Color(hex: 0xDB2777).opacity(0.32), .clear], center: .center, startRadius: 0, endRadius: 240))
                    .frame(width: 480, height: 480)
                    .position(x: 0, y: geo.size.height)
                Canvas { ctx, sz in
                    let step: CGFloat = 18
                    var y = step / 2
                    while y < sz.height {
                        var x = step / 2
                        while x < sz.width {
                            ctx.fill(Path(ellipseIn: CGRect(x: x - 1, y: y - 1, width: 2, height: 2)), with: .color(.white.opacity(0.07)))
                            x += step
                        }
                        y += step
                    }
                }
            }
        }
        .clipped()
    }
}

/// Soft lavender page background with two blurred colour blobs.
struct SoftWashBackground: View {
    var body: some View {
        GeometryReader { geo in
            ZStack {
                Gradients.softWash
                Circle()
                    .fill(RadialGradient(colors: [Color(hex: 0xE9D5FF).opacity(0.55), .clear], center: .center, startRadius: 0, endRadius: 300))
                    .frame(width: 600, height: 600)
                    .position(x: geo.size.width, y: 0)
                Circle()
                    .fill(RadialGradient(colors: [Color(hex: 0xFBCFE8).opacity(0.5), .clear], center: .center, startRadius: 0, endRadius: 325))
                    .frame(width: 650, height: 650)
                    .position(x: 0, y: geo.size.height)
            }
        }
        .ignoresSafeArea()
    }
}

/// Solid violet call to action, 50pt tall.
struct PrimaryButton: View {
    let text: String
    var enabled = true
    var isLoading = false
    var icon: String?
    var trailingIcon: String?
    var height: CGFloat = 50
    var gradient: LinearGradient?
    var radius: CGFloat = 14
    var fontSize: CGFloat = 14
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                if let gradient = gradient, enabled {
                    RoundedRectangle(cornerRadius: radius).fill(gradient)
                } else {
                    RoundedRectangle(cornerRadius: radius).fill(Color.vastuPrimary.opacity(enabled ? 1 : 0.4))
                }
                if isLoading {
                    ProgressView().tint(.white)
                } else {
                    HStack(spacing: 7) {
                        if let icon = icon { Image(systemName: icon).font(.system(size: 15, weight: .semibold)) }
                        Text(text).font(.vt(fontSize, .semibold))
                        if let trailingIcon = trailingIcon { Image(systemName: trailingIcon).font(.system(size: 15, weight: .semibold)) }
                    }
                    .foregroundColor(.white)
                }
            }
            .frame(height: height)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled || isLoading)
    }
}

/// White button with a hairline border.
struct OutlineButton: View {
    let text: String
    var icon: String?
    var iconTint: Color = .textPrimary
    var height: CGFloat = 50
    var borderColor = Color(hex: 0xE7E7EE)
    var textColor: Color = .textPrimary
    var radius: CGFloat = 14
    var fontSize: CGFloat = 13.5
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                if let icon = icon { Image(systemName: icon).font(.system(size: 14, weight: .semibold)).foregroundColor(iconTint) }
                Text(text).font(.vt(fontSize, .semibold)).foregroundColor(textColor)
            }
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .background(RoundedRectangle(cornerRadius: radius).fill(Color.white))
            .overlay(RoundedRectangle(cornerRadius: radius).stroke(borderColor, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Text tabs with a violet underline under the selected one.
struct UnderlineTabs: View {
    let labels: [String]
    @Binding var selected: Int

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            Rectangle().fill(Color.cardBorder).frame(height: 1)
            HStack(spacing: 22) {
                ForEach(Array(labels.enumerated()), id: \.offset) { i, label in
                    let on = i == selected
                    Button { selected = i } label: {
                        VStack(spacing: 0) {
                            Text(label)
                                .font(.vt(13.5, .semibold))
                                .foregroundColor(on ? .textPrimary : .textHint)
                                .padding(.bottom, 10)
                            Rectangle().fill(on ? Color.vastuPrimary : .clear).frame(height: 2)
                        }
                        .fixedSize()
                    }
                    .buttonStyle(.plain)
                }
                Spacer(minLength: 0)
            }
        }
    }
}

/// Small rounded square icon button with a hairline border (header actions).
struct SquareIconButton: View {
    let icon: String
    var label: String?
    var size: CGFloat = 40
    var tint: Color = .textPrimary
    var background: Color = .white
    var borderColor: Color? = .cardBorder
    var badge = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack(alignment: .topTrailing) {
                Image(systemName: icon)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundColor(tint)
                    .frame(width: size, height: size)
                    .background(RoundedRectangle(cornerRadius: 12).fill(background))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(borderColor ?? .clear, lineWidth: borderColor == nil ? 0 : 1))
                if badge {
                    Circle().fill(Color.vastuCoral)
                        .frame(width: 8, height: 8)
                        .overlay(Circle().stroke(Color.white, lineWidth: 1.5))
                        .padding(.top, 9).padding(.trailing, 10)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label ?? "")
    }
}

/// White rounded card with the design's hairline border.
struct DesignCard<Content: View>: View {
    var radius: CGFloat = 18
    var padding: CGFloat = 16
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0, content: content)
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: radius).fill(Color.white))
            .overlay(RoundedRectangle(cornerRadius: radius).stroke(Color.cardBorder, lineWidth: 1))
    }
}

/// A frosted pill on dark backgrounds (chips in the night hero).
struct GlassPill<Leading: View>: View {
    let text: String
    @ViewBuilder var leading: () -> Leading

    var body: some View {
        HStack(spacing: 5) {
            leading()
            Text(text).font(.vt(10, .medium)).foregroundColor(.white)
        }
        .padding(.horizontal, 10).padding(.vertical, 6)
        .background(Capsule().fill(Color.white.opacity(0.12)))
        .overlay(Capsule().stroke(Color.white.opacity(0.18), lineWidth: 1))
    }
}

extension GlassPill where Leading == EmptyView {
    init(_ text: String) {
        self.text = text
        leading = { EmptyView() }
    }
}

/// "256-bit encrypted · Your data stays private" line under the auth forms.
struct SecureNote: View {
    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "checkmark.shield").font(.system(size: 12)).foregroundColor(Color(hex: 0x10B981))
            Text("256-bit encrypted · Your data stays private").font(.vt(11, .medium)).foregroundColor(.textSecondary)
        }
        .frame(maxWidth: .infinity)
    }
}

/// "or" divider between two options.
struct OrDivider: View {
    var body: some View {
        HStack(spacing: 12) {
            Rectangle().fill(Color.dividerLine).frame(height: 1)
            Text("or").font(.vt(11, .regular)).foregroundColor(.textHint)
            Rectangle().fill(Color.dividerLine).frame(height: 1)
        }
    }
}

/// The design's dark pill toast.
struct DesignToast: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.vt(12.25, .medium))
            .foregroundColor(.white)
            .lineLimit(2)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 17.5).padding(.vertical, 8.75)
            .background(Capsule().fill(Color.textPrimary))
    }
}

extension View {
    /// Shows `message` as a dark toast near the bottom for a few seconds.
    func designToast(_ message: Binding<String?>) -> some View {
        overlay(alignment: .bottom) {
            if let text = message.wrappedValue {
                DesignToast(text: text)
                    .padding(.horizontal, 24)
                    .padding(.bottom, 90)
                    .transition(.opacity)
                    .task(id: text) {
                        try? await Task.sleep(nanoseconds: 2_800_000_000)
                        withAnimation { message.wrappedValue = nil }
                    }
            }
        }
        .animation(.easeInOut(duration: 0.2), value: message.wrappedValue)
    }
}

/// Diagonal-striped picture placeholder with a small mono label.
struct HatchedPlaceholder: View {
    let label: String
    var radius: CGFloat = 12

    var body: some View {
        ZStack {
            Color(hex: 0xF1EFF8)
            Canvas { ctx, sz in
                let step: CGFloat = 16 / 0.7071
                var x = -sz.height
                while x < sz.width + sz.height {
                    var p = Path()
                    p.move(to: CGPoint(x: x, y: sz.height))
                    p.addLine(to: CGPoint(x: x + sz.height, y: 0))
                    ctx.stroke(p, with: .color(Color(hex: 0xE9E6F3)), lineWidth: 8 * 0.7071)
                    x += step
                }
            }
            Text(label).font(.system(size: 9.5, design: .monospaced)).foregroundColor(Color(hex: 0x8B85A8))
        }
        .clipShape(RoundedRectangle(cornerRadius: radius))
    }
}

/// The design's "EN | हिं" pill toggle. Light: lavender track, white selected
/// pill in violet. `dark`: frosted track on night screens.
struct DesignLangToggle: View {
    var dark = false
    var height: CGFloat = 28
    var onChanged: (AgentLanguage) -> Void = { _ in }
    @ObservedObject private var pref = AgentLanguagePref.shared

    var body: some View {
        HStack(spacing: 0) {
            ForEach([(AgentLanguage.english, "EN"), (AgentLanguage.hindi, "हिं")], id: \.0) { language, label in
                let on = pref.current == language
                Button {
                    if !on {
                        pref.set(language)
                        onChanged(language)
                    }
                } label: {
                    Text(label)
                        .font(.vt(dark ? 11 : 11.5, .bold))
                        .foregroundColor(on ? (dark ? Color(hex: 0x4C1D95) : .vastuPrimary) : (dark ? .white.opacity(0.75) : .textSecondary))
                        .padding(.horizontal, dark ? 9 : 10)
                        .frame(minWidth: dark ? 36 : 40)
                        .frame(height: height)
                        .background(Capsule().fill(on ? Color.white : .clear)
                            .shadow(color: on && !dark ? Color.vastuPrimary.opacity(0.25) : .clear, radius: 3, y: 1))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(Capsule().fill(dark ? Color.white.opacity(0.1) : Color(hex: 0xF1EFF8)))
    }
}

/// The design's 44×26 toggle switch.
struct DesignSwitch: View {
    let checked: Bool
    var label = ""
    let onToggle: () -> Void

    var body: some View {
        Button(action: onToggle) {
            ZStack(alignment: checked ? .trailing : .leading) {
                Capsule().fill(checked ? Color.vastuPrimary : Color(hex: 0xE2E8F0))
                Circle().fill(Color.white).frame(width: 20, height: 20).shadow(color: .black.opacity(0.15), radius: 1.5, y: 1)
                    .padding(3)
            }
            .frame(width: 44, height: 26)
            .animation(.easeInOut(duration: 0.18), value: checked)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityValue(checked ? "On" : "Off")
    }
}

/// The design's bottom sheet: dark scrim over the screen and a white card
/// rising from the bottom. Tapping the scrim closes it. Put it in an
/// overlay (or last in a ZStack) covering the whole screen.
struct DesignSheet<Content: View>: View {
    let onDismiss: () -> Void
    var radius: CGFloat = 28
    var scrim = Color.black.opacity(0.6)
    var contentPadding: CGFloat = 24.5
    var showHandle = false
    @ViewBuilder let content: () -> Content

    var body: some View {
        ZStack(alignment: .bottom) {
            scrim.ignoresSafeArea().onTapGesture(perform: onDismiss)
            GeometryReader { geo in
                VStack {
                    Spacer(minLength: 0)
                    ScrollView(showsIndicators: false) {
                        VStack(alignment: .leading, spacing: 0) {
                            if showHandle {
                                RoundedRectangle(cornerRadius: 2).fill(Color(hex: 0xE2E8F0))
                                    .frame(width: 40, height: 4)
                                    .frame(maxWidth: .infinity)
                                    .padding(.bottom, 6)
                            }
                            content()
                        }
                        .padding(contentPadding)
                        .padding(.bottom, geo.safeAreaInsets.bottom)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxHeight: geo.size.height * 0.85)
                    .background(
                        RoundedCornerShape(radius: radius, corners: [.topLeft, .topRight]).fill(Color.white)
                            .ignoresSafeArea(edges: .bottom)
                    )
                }
            }
        }
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }
}

/// Rounded rectangle with only some corners rounded.
struct RoundedCornerShape: Shape {
    var radius: CGFloat
    var corners: UIRectCorner = .allCorners

    func path(in rect: CGRect) -> Path {
        Path(UIBezierPath(roundedRect: rect, byRoundingCorners: corners,
                          cornerRadii: CGSize(width: radius, height: radius)).cgPath)
    }
}

/// Sheet title with the round grey close button.
struct SheetHeader: View {
    let title: String
    var gradientTitle = false
    let onClose: () -> Void

    var body: some View {
        HStack {
            if gradientTitle {
                Text(title).font(.vt(21, .bold))
                    .foregroundColor(.clear)
                    .overlay(Gradients.primaryButton.mask(Text(title).font(.vt(21, .bold))))
            } else {
                Text(title).font(.vt(17, .bold)).foregroundColor(.textPrimary)
            }
            Spacer()
            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: gradientTitle ? 15 : 13, weight: .semibold))
                    .foregroundColor(gradientTitle ? .textPrimary : .textBody)
                    .frame(width: gradientTitle ? 35 : 34, height: gradientTitle ? 35 : 34)
                    .background(Circle().fill(gradientTitle ? Color(hex: 0xF3F4F6) : Color(hex: 0xF4F4F8)))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close")
        }
    }
}

/// Text filled with a gradient.
struct GradientText: View {
    let text: String
    let font: Font
    var gradient = Gradients.primaryButton

    var body: some View {
        Text(text).font(font).foregroundColor(.clear)
            .overlay(gradient.mask(Text(text).font(font)))
    }
}

/// The design's six-box one-time-code entry.
struct OtpBoxes: View {
    @Binding var code: String
    var dark = false
    var onChange: (String) -> Void = { _ in }
    @FocusState private var focused: Bool

    var body: some View {
        ZStack {
            TextField("", text: Binding(get: { code }, set: { value in
                let digits = String(value.filter(\.isNumber).prefix(6))
                code = digits
                onChange(digits)
            }))
            .keyboardType(.numberPad)
            .textContentType(.oneTimeCode)
            .focused($focused)
            .foregroundColor(.clear)
            .accentColor(.clear)
            .frame(width: 1, height: 1)
            .opacity(0.02)
            HStack(spacing: 6) {
                ForEach(0..<6, id: \.self) { i in
                    let chars = Array(code)
                    let char = i < chars.count ? String(chars[i]) : ""
                    let active = i == chars.count
                    Text(char)
                        .font(.vt(17, .semibold))
                        .foregroundColor(dark ? .white : .textPrimary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .background(RoundedRectangle(cornerRadius: 10).fill(dark ? Color.white.opacity(0.08) : Color.white))
                        .overlay(RoundedRectangle(cornerRadius: 10)
                            .stroke(active ? Color.vastuPrimary : (dark ? Color.white.opacity(0.15) : Color(hex: 0xE9E5FF)), lineWidth: active ? 1.5 : 1))
                }
            }
            .contentShape(Rectangle())
            .onTapGesture { focused = true }
        }
        .onAppear { focused = true }
    }
}
