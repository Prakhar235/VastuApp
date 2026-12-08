import SwiftUI

struct SplashView: View {
    let onFinished: () -> Void

    @State private var entered = false
    @State private var glow = false

    var body: some View {
        ZStack {
            Gradients.auth.ignoresSafeArea()
            VStack(spacing: 0) {
                ZStack {
                    // Slow pulsing glow behind the compass badge — keeps the splash alive while it waits.
                    Circle()
                        .fill(Color.white.opacity(0.14))
                        .frame(width: 96, height: 96)
                        .scaleEffect(glow ? 1.18 : 1)
                    CompassIllustration()
                        .frame(width: 84, height: 84)
                        .background(Circle().fill(Color.white.opacity(0.22)))
                        .clipShape(Circle())
                }
                Spacer().frame(height: 20)
                Text("Vastu Talks").font(.vt(26)).foregroundColor(.white)
                Text("Connect with verified Vastu experts").font(.vt(13)).foregroundColor(.white.opacity(0.85))
            }
            .opacity(entered ? 1 : 0)
            .scaleEffect(entered ? 1 : 0.85)
        }
        .onAppear {
            withAnimation(.easeOut(duration: 0.6)) { entered = true }
            withAnimation(.easeInOut(duration: 1.4).repeatForever(autoreverses: true)) { glow = true }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) { onFinished() }
        }
    }
}

private struct OnboardingSlide {
    let icon: String
    let gradient: [Color]
    let glow: Color
    let badge: String?
    let title: String
    let subtitle: String
    let chipA: (String, Color)
    let chipB: (String, Color)
}

private let slides = [
    OnboardingSlide(
        icon: "safari", gradient: [Color(hex: 0xC084FC), Color(hex: 0x6366F1)], glow: Color(hex: 0xA78BFA), badge: nil,
        title: "Welcome to Vastu Talks",
        subtitle: "Discover India’s First AI Vastu and transform your space with personalized Vastu insights for a happier, more harmonious life!",
        chipA: ("AI-powered Vastu", .vastuPrimary), chipB: ("Instant insights", Color(hex: 0x51CF66))
    ),
    OnboardingSlide(
        icon: "bubble.left", gradient: [Color(hex: 0xF472B6), Color(hex: 0xEF4444)], glow: Color(hex: 0xF9A8D4), badge: "Anytime, Anywhere",
        title: "Expert Guidance",
        subtitle: "Chat or video call with experienced consultants who understand your needs.",
        chipA: ("Certified experts", Color(hex: 0xFF6B6B)), chipB: ("Chat · Video", Color(hex: 0x51CF66))
    ),
    OnboardingSlide(
        icon: "sparkles", gradient: [Color(hex: 0x4ADE80), Color(hex: 0x10B981)], glow: Color(hex: 0x86EFAC), badge: "Positive Energy",
        title: "Transform Your Space",
        subtitle: "Receive customized recommendations to enhance prosperity and well-being.",
        chipA: ("Prosperity", .vastuSun), chipB: ("Well-being", Color(hex: 0x10B981))
    )
]

struct OnboardingView: View {
    let onDone: () -> Void
    @State private var page = 0

    var body: some View {
        let isLast = page == slides.count - 1
        VStack(spacing: 0) {
            HStack {
                Spacer()
                Button("Skip", action: onDone).font(.vt(13, .medium)).foregroundColor(.textSecondary).padding(8)
            }
            TabView(selection: $page) {
                ForEach(Array(slides.enumerated()), id: \.offset) { index, slide in
                    VStack(spacing: 0) {
                        SlideArt(slide: slide)
                        Spacer().frame(height: 28)
                        if let badge = slide.badge {
                            Text(badge).font(.vt(11, .semibold)).foregroundColor(.vastuPrimary)
                                .padding(.horizontal, 14).padding(.vertical, 5)
                                .background(Capsule().fill(Color.white).shadow(color: .black.opacity(0.08), radius: 1, y: 1))
                            Spacer().frame(height: 14)
                        }
                        Text(slide.title).font(.vt(26, .bold)).foregroundColor(.textPrimary).multilineTextAlignment(.center)
                        Spacer().frame(height: 14)
                        Text(slide.subtitle).font(.vt(12.5, .regular)).foregroundColor(.textSecondary)
                            .multilineTextAlignment(.center).lineSpacing(5).frame(maxWidth: 290)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .tag(index)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            HStack(spacing: 7) {
                ForEach(slides.indices, id: \.self) { index in
                    Capsule().fill(page == index ? Color.vastuPrimary : Color(hex: 0xE2E8F0))
                        .frame(width: page == index ? 28 : 7, height: 7)
                        .animation(.easeInOut(duration: 0.2), value: page)
                }
            }
            Spacer().frame(height: 28)
            PrimaryButton(text: isLast ? "Get Started" : "Continue", trailingIcon: "chevron.right", gradient: Gradients.primaryButton) {
                if isLast { onDone() } else { withAnimation { page += 1 } }
            }
            .shadow(color: Color(hex: 0xA855F7).opacity(0.35), radius: 10, y: 6)
            HStack(spacing: 0) {
                Text("Already have an account? ").font(.vt(12.5, .regular)).foregroundColor(.textSecondary)
                Button("Sign In", action: onDone).font(.vt(12.5, .bold)).foregroundColor(.vastuPrimary)
            }
            .padding(.top, 14)
        }
        .padding(.horizontal, 21)
        .padding(.vertical, 20)
        .background(SoftWashBackground())
    }
}

/// Compass dial with the slide's icon tile and two floating chips.
private struct SlideArt: View {
    let slide: OnboardingSlide
    @State private var angle: Double = 0

    var body: some View {
        ZStack {
            Circle().fill(RadialGradient(colors: [slide.glow.opacity(0.55), .clear], center: .center, startRadius: 0, endRadius: 127))
            ZStack {
                Circle().stroke(Color.vastuPrimary.opacity(0.35), style: StrokeStyle(lineWidth: 1.5, dash: [3, 3]))
                    .padding(5)
                Circle().fill(Color.vastuPrimary.opacity(0.15)).frame(width: 18, height: 18)
                    .frame(maxHeight: .infinity, alignment: .top).padding(.top, -4)
                Circle().fill(Color.vastuPrimary).frame(width: 10, height: 10)
                    .frame(maxHeight: .infinity, alignment: .top).padding(.top, 0)
                Circle().fill(Color.vastuSun).frame(width: 7, height: 7)
                    .offset(x: -0.68 * 135, y: 0.72 * 135)
            }
            .rotationEffect(.degrees(angle))
            Circle().fill(Color.white.opacity(0.55)).overlay(Circle().stroke(Color.vastuPrimary.opacity(0.18), lineWidth: 1))
                .padding(34)
            Text("N").font(.vt(11, .bold)).foregroundColor(.vastuPrimary).frame(maxHeight: .infinity, alignment: .top).padding(.top, 40)
            Text("S").font(.vt(11, .semibold)).foregroundColor(.textHint).frame(maxHeight: .infinity, alignment: .bottom).padding(.bottom, 40)
            Text("W").font(.vt(11, .semibold)).foregroundColor(.textHint).frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 42)
            Text("E").font(.vt(11, .semibold)).foregroundColor(.textHint).frame(maxWidth: .infinity, alignment: .trailing).padding(.trailing, 42)
            Image(systemName: slide.icon).font(.system(size: 50, weight: .regular)).foregroundColor(.white)
                .frame(width: 124, height: 124)
                .background(RoundedRectangle(cornerRadius: 38)
                    .fill(LinearGradient(colors: slide.gradient, startPoint: .topLeading, endPoint: .bottomTrailing))
                    .shadow(color: Color.vastuPrimary.opacity(0.4), radius: 20, y: 10))
            chip(slide.chipA).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).offset(x: -4, y: 28)
            chip(slide.chipB).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing).offset(x: 8, y: -30)
        }
        .frame(width: 280, height: 280)
        .onAppear {
            withAnimation(.linear(duration: 40).repeatForever(autoreverses: false)) { angle = 360 }
        }
    }

    private func chip(_ c: (String, Color)) -> some View {
        HStack(spacing: 7) {
            Circle().fill(c.1).frame(width: 7, height: 7)
            Text(c.0).font(.vt(10.5, .semibold)).foregroundColor(.textPrimary)
        }
        .padding(.horizontal, 12).padding(.vertical, 7)
        .background(Capsule().fill(Color.white).shadow(color: Color.vastuPrimary.opacity(0.25), radius: 8, y: 4))
    }
}
