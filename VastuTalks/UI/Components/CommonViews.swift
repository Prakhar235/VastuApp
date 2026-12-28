import SwiftUI

/// The violet form button (Android's GradientButton): pale violet while disabled.
struct GradientButton: View {
    let text: String
    var enabled: Bool = true
    var isLoading: Bool = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                RoundedRectangle(cornerRadius: 14).fill(Color.vastuPrimary.opacity(enabled ? 1 : 0.35))
                if isLoading {
                    ProgressView().tint(.white)
                } else {
                    Text(text).font(.vt(14, .semibold)).foregroundColor(.white)
                }
            }
            .frame(height: 50)
        }
        .buttonStyle(.plain)
        .disabled(!enabled || isLoading)
    }
}

/// The design's filled text field (Android's VastuTextField): 52pt, light
/// grey fill, violet outline while focused.
struct VastuTextField: View {
    @Binding var text: String
    let placeholder: String
    var icon: String? = nil
    var isPassword = false
    var keyboard: UIKeyboardType = .default
    var contentType: UITextContentType?
    /// Above 1, the field grows to fit (for longer text like a bio).
    var minLines = 1
    var trailingPadding: CGFloat = 0
    /// Adds the design's red " *" after the placeholder.
    var required = false
    /// Small grey text at the end of the field, e.g. "yrs".
    var suffix: String? = nil

    @State private var isRevealed = false
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(alignment: minLines > 1 ? .top : .center, spacing: 10) {
            if let icon = icon {
                Image(systemName: icon)
                    .font(.system(size: 15))
                    .foregroundColor(.textHint)
                    .frame(width: 20)
                    .padding(.top, minLines > 1 ? 2 : 0)
            }
            ZStack(alignment: .topLeading) {
                if text.isEmpty {
                    (Text(placeholder).foregroundColor(.textHint)
                        + Text(required ? " *" : "").font(.vt(14, .semibold)).foregroundColor(.requiredRed))
                        .font(.vt(14, .regular))
                        .lineLimit(minLines > 1 ? minLines + 1 : 1)
                }
                Group {
                    if minLines > 1 {
                        TextField("", text: $text, axis: .vertical).lineLimit(minLines...8)
                    } else if isPassword && !isRevealed {
                        SecureField("", text: $text)
                    } else {
                        TextField("", text: $text)
                    }
                }
                .font(.vt(14, .regular))
                .foregroundColor(.textPrimary)
                .tint(.vastuPrimary)
                .keyboardType(keyboard)
                .textContentType(contentType)
                .textInputAutocapitalization(keyboard == .emailAddress || isPassword ? .never : (minLines > 1 ? .sentences : .words))
                .autocorrectionDisabled(keyboard == .emailAddress || isPassword)
                .focused($isFocused)
            }
            if let suffix = suffix {
                Text(suffix).font(.vt(12, .regular)).foregroundColor(Color(hex: 0x5B6475))
            }
            if isPassword {
                Button { isRevealed.toggle() } label: {
                    Image(systemName: isRevealed ? "eye.slash" : "eye").foregroundColor(.textHint)
                }
                .accessibilityLabel(isRevealed ? "Hide password" : "Show password")
            }
        }
        .padding(.leading, 16)
        .padding(.trailing, 16 + trailingPadding)
        .padding(.vertical, minLines > 1 ? 14 : 0)
        .frame(height: minLines > 1 ? nil : 52)
        .background(RoundedRectangle(cornerRadius: 14).fill(Color.inputFill))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(isFocused ? Color.vastuPrimary.opacity(0.4) : Color.inputFill, lineWidth: 1))
        .contentShape(Rectangle())
        .onTapGesture { isFocused = true }
    }
}

/// A two-option pill switcher (Password/OTP, Experts/Posts, Profile/History…).
struct SegmentTabs<T: Hashable>: View {
    let options: [(value: T, label: String, icon: String?)]
    @Binding var selection: T
    var height: CGFloat = 52
    var background: Color = .white
    var cornerRadius: CGFloat = 26
    var innerRadius: CGFloat = 22
    var fontSize: CGFloat = 14
    var unselectedColor: Color = .textSecondary

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.value) { option in
                let selected = option.value == selection
                Button { selection = option.value } label: {
                    HStack(spacing: 6) {
                        if let icon = option.icon {
                            Image(systemName: icon).font(.system(size: 13, weight: .bold))
                        }
                        Text(option.label).font(.vt(fontSize))
                    }
                    .foregroundColor(selected ? .white : unselectedColor)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(RoundedRectangle(cornerRadius: innerRadius).fill(selected ? Color.vastuPrimary : .clear))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .frame(height: height)
        .background(RoundedRectangle(cornerRadius: cornerRadius).fill(background))
    }
}

/// Pravatar photo with a tinted placeholder while it loads.
struct AvatarImage: View {
    let seed: String
    var placeholder: Color = Color.vastuPrimary.opacity(0.08)

    var body: some View {
        AsyncImage(url: pravatarURL(seed)) { phase in
            if let image = phase.image {
                image.resizable().scaledToFill()
            } else {
                placeholder
            }
        }
    }
}

/// Header row with a back chevron, used by Profile / Expert profile / Create account.
struct BackHeader: View {
    var title: String = "Back"
    var tint: Color = .vastuCharcoal
    var titleSize: CGFloat = 16
    let onBack: () -> Void

    var body: some View {
        HStack(spacing: 4) {
            Button(action: onBack) {
                Image(systemName: "chevron.left")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(tint)
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel("Back")
            Text(title).font(.vt(titleSize)).foregroundColor(tint)
            Spacer()
        }
    }
}

extension View {
    /// Repeating 0→1→0 pulse value for "breathing" animations.
    func pulsing(_ isOn: Binding<Bool>, duration: Double) -> some View {
        onAppear {
            withAnimation(.easeInOut(duration: duration).repeatForever(autoreverses: true)) { isOn.wrappedValue = true }
        }
    }

    /// Light status-bar icons while this (dark) screen is showing.
    func darkScreenStatusBar() -> some View {
        onAppear { StatusBarStyle.darkScreenAppeared() }
            .onDisappear { StatusBarStyle.darkScreenDisappeared() }
    }

    /// A short message at the bottom of the screen while `message` is set; it clears itself after a moment.
    func toast(_ message: Binding<String?>) -> some View {
        overlay(alignment: .bottom) {
            if let text = message.wrappedValue {
                Text(text).font(.vt(13, .medium)).foregroundColor(.white)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    .background(Capsule().fill(Color.black.opacity(0.8)))
                    .padding(.horizontal, 24)
                    .padding(.bottom, 110)
                    .transition(.opacity)
                    .allowsHitTesting(false)
                    .task(id: text) {
                        try? await Task.sleep(nanoseconds: 2_500_000_000)
                        if message.wrappedValue == text { message.wrappedValue = nil }
                    }
            }
        }
        .animation(.easeInOut(duration: 0.2), value: message.wrappedValue)
    }
}

/// Status-bar icon colour (Info.plist turns off per-screen control, so it's
/// set app-wide). Counted, so going from one dark screen to another keeps
/// the light icons whichever order appear/disappear arrive in.
enum StatusBarStyle {
    private static var darkScreens = 0

    static func darkScreenAppeared() {
        darkScreens += 1
        apply()
    }

    static func darkScreenDisappeared() {
        darkScreens = max(0, darkScreens - 1)
        apply()
    }

    private static func apply() {
        UIApplication.shared.statusBarStyle = darkScreens > 0 ? .lightContent : .darkContent
    }
}

/// A person's profile photo (stored as a base64 JPEG — see ProfilePhotos),
/// or their initials on the app colour when they have none.
struct ProfileAvatar: View {
    let photo: String
    let name: String
    let size: CGFloat
    /// nil for a circle.
    var cornerRadius: CGFloat?
    /// Shown instead of `photo` (a picture just chosen, not saved yet).
    var picked: UIImage?

    var body: some View {
        let image = picked ?? ProfilePhotos.decode(photo)
        ZStack {
            Color.vastuPrimary
            if let image = image {
                Image(uiImage: image).resizable().scaledToFill()
                    .accessibilityLabel("Photo of \(name)")
            } else {
                Text(avatarInitials(name)).font(.vt(size * 0.36)).foregroundColor(.white)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius ?? size / 2))
    }
}

/// "ananya verma" → "AV"; "?" with no name.
func avatarInitials(_ name: String) -> String {
    let letters = name.split(whereSeparator: \.isWhitespace).compactMap(\.first).prefix(2).map { String($0).uppercased() }.joined()
    return letters.isEmpty ? "?" : letters
}

/// An avatar with a camera badge: tapping it offers "Take a photo" or
/// "Choose from gallery" and hands back the picture.
struct ProfilePhotoEditor: View {
    let photo: String
    let name: String
    let size: CGFloat
    var picked: UIImage?
    var cornerRadius: CGFloat?
    let onPicked: (UIImage) -> Void

    @State private var choosing = false
    @State private var source: MediaSource?
    @State private var error: String?

    var body: some View {
        Button { choosing = true } label: {
            ProfileAvatar(photo: photo, name: name, size: size, cornerRadius: cornerRadius, picked: picked)
                .overlay(alignment: .bottomTrailing) {
                    Circle().fill(Color.white).frame(width: max(24, size * 0.34), height: max(24, size * 0.34))
                        .overlay(Circle().stroke(Color.vastuPrimary.opacity(0.25), lineWidth: 1))
                        .overlay(Image(systemName: "camera.fill").font(.system(size: max(11, size * 0.15))).foregroundColor(.vastuPrimary))
                        .offset(x: 2, y: 2)
                }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Change photo")
        .confirmationDialog("Profile photo", isPresented: $choosing) {
            Button("Take a photo") { MediaPermissions.openCamera(.camera, open: { source = $0 }, onError: { error = $0 }) }
            Button("Choose from gallery") { source = .gallery }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Take a new photo or choose one from your gallery.")
        }
        .mediaPicker($source, onPhoto: { onPicked($0.image) }, onError: { error = $0 })
        .alert(error ?? "", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK", role: .cancel) {}
        }
    }
}

/// "EN | हिं" switch for the language Ananya replies in (and the agent
/// screens use). Takes effect from her next reply.
struct LanguageSwitch: View {
    var onChanged: (AgentLanguage) -> Void = { _ in }
    @ObservedObject private var language = AgentLanguagePref.shared

    var body: some View {
        HStack(spacing: 0) {
            ForEach([(AgentLanguage.english, "EN"), (AgentLanguage.hindi, "हिं")], id: \.0) { option, label in
                let selected = language.current == option
                Button {
                    guard !selected else { return }
                    language.set(option)
                    onChanged(option)
                } label: {
                    Text(label).font(.vt(13, .semibold))
                        .foregroundColor(selected ? .white : CallTones.textMuted)
                        .frame(width: 40, height: 32)
                        .background(RoundedRectangle(cornerRadius: 15).fill(selected ? Color.vastuPrimary : .clear))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(3)
        .background(RoundedRectangle(cornerRadius: 18).fill(CallTones.surface))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(CallTones.hairline, lineWidth: 1))
    }
}

/// "5 minutes ago", "yesterday"…
func timeAgo(_ millis: Int64) -> String {
    let date = Date(timeIntervalSince1970: TimeInterval(millis) / 1000)
    if Date().timeIntervalSince(date) < 60 { return "Just now" }
    let formatter = RelativeDateTimeFormatter()
    formatter.unitsStyle = .full
    return formatter.localizedString(for: date, relativeTo: Date())
}

/// A small red count badge ("9+" past nine), for unread messages and notifications.
struct CountBadge: View {
    let count: Int64

    var body: some View {
        Text(count > 9 ? "9+" : "\(count)").font(.vt(10)).foregroundColor(.white)
            .frame(minWidth: 18, minHeight: 18)
            .background(Circle().fill(Color.danger))
    }
}

// MARK: - Report and block

/// A Report or Block asked for from a post, comment or chat menu (see SafetyStore).
struct SafetyRequest: Identifiable {
    enum Action { case report, block, unblock }
    let id = UUID()
    var action: Action
    var kind: SafetyStore.Kind
    var targetUid: String
    var targetName: String
    var text = ""
    var postId = ""
    var commentId = ""
    var chatId = ""
}

extension View {
    /// The report-reason picker and the block / unblock confirmations for `request`;
    /// the outcome is passed to onMessage for the screen's toast.
    func safetyDialogs(_ request: Binding<SafetyRequest?>, onMessage: @escaping (String) -> Void) -> some View {
        modifier(SafetyDialogs(request: request, onMessage: onMessage))
    }
}

private struct SafetyDialogs: ViewModifier {
    @Binding var request: SafetyRequest?
    let onMessage: (String) -> Void

    private func showing(_ action: SafetyRequest.Action) -> Binding<Bool> {
        Binding(get: { request?.action == action }, set: { if !$0 { request = nil } })
    }

    private var name: String { (request?.targetName).flatMap { $0.isEmpty ? nil : $0 } ?? "this person" }

    func body(content: Content) -> some View {
        content
            .confirmationDialog("Why are you reporting this?", isPresented: showing(.report), titleVisibility: .visible,
                                presenting: request) { r in
                ForEach(SafetyStore.reasons, id: \.self) { reason in
                    Button(reason) { report(r, reason: reason) }
                }
                Button("Cancel", role: .cancel) {}
            } message: { _ in
                Text("Our team reviews every report within 24 hours and removes content that breaks our rules.")
            }
            .alert("Block \(name)?", isPresented: showing(.block), presenting: request) { r in
                Button("Cancel", role: .cancel) {}
                Button("Block", role: .destructive) { block(r) }
            } message: { _ in
                Text("You won't see their posts, comments or messages, and they won't be able to message or call you. You can unblock them in Settings.")
            }
            .alert("Unblock \(name)?", isPresented: showing(.unblock), presenting: request) { r in
                Button("Cancel", role: .cancel) {}
                Button("Unblock") { unblock(r) }
            } message: { _ in
                Text("They'll be able to message and call you again.")
            }
    }

    private func report(_ r: SafetyRequest, reason: String) {
        Task { @MainActor in
            do {
                try await SafetyStore.shared.report(r.kind, reason: reason, targetUid: r.targetUid, targetName: r.targetName,
                                                    text: r.text, postId: r.postId, commentId: r.commentId, chatId: r.chatId)
                onMessage("Thanks for reporting. Our team will review it within 24 hours.")
            } catch {
                onMessage("Couldn't send the report: \(error.localizedDescription)")
            }
        }
    }

    private func block(_ r: SafetyRequest) {
        Task { @MainActor in
            do {
                try await SafetyStore.shared.block(r.targetUid, name: r.targetName)
                onMessage("\(r.targetName.isEmpty ? "They're" : r.targetName + " is") blocked")
            } catch {
                onMessage("Couldn't block: \(error.localizedDescription)")
            }
        }
    }

    private func unblock(_ r: SafetyRequest) {
        Task { @MainActor in
            do {
                try await SafetyStore.shared.unblock(r.targetUid)
                onMessage("Unblocked")
            } catch {
                onMessage("Couldn't unblock: \(error.localizedDescription)")
            }
        }
    }
}

/// The "•••" button with Report and Block for someone else's post, comment or chat.
struct SafetyMenu: View {
    let kind: SafetyStore.Kind
    let targetUid: String
    let targetName: String
    var text = ""
    var postId = ""
    var commentId = ""
    var chatId = ""
    var size: CGFloat = 32
    let onRequest: (SafetyRequest) -> Void
    @ObservedObject private var safety = SafetyStore.shared

    private func request(_ action: SafetyRequest.Action) -> SafetyRequest {
        SafetyRequest(action: action, kind: kind, targetUid: targetUid, targetName: targetName, text: text,
                      postId: postId, commentId: commentId, chatId: chatId)
    }

    var body: some View {
        Menu {
            Button { onRequest(request(.report)) } label: { Label("Report", systemImage: "flag") }
            if safety.isBlocked(targetUid) {
                Button { onRequest(request(.unblock)) } label: { Label("Unblock \(targetName)", systemImage: "hand.raised.slash") }
            } else {
                Button(role: .destructive) { onRequest(request(.block)) } label: { Label("Block \(targetName)", systemImage: "hand.raised") }
            }
        } label: {
            Image(systemName: "ellipsis").font(.system(size: 15, weight: .semibold)).foregroundColor(.textSecondary)
                .frame(width: size, height: size).contentShape(Rectangle())
        }
        .accessibilityLabel("More options")
    }
}

/// Under a chat's header while there's no internet.
struct OfflineStrip: View {
    let text: String
    @ObservedObject private var net = Connectivity.shared

    var body: some View {
        if net.offline {
            HStack(spacing: 8) {
                Image(systemName: "wifi.slash").font(.system(size: 13)).accessibilityHidden(true)
                Text(text).font(.vt(12, .medium)).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .foregroundColor(Color(hex: 0x92400E))
            .padding(.horizontal, 17.5).padding(.vertical, 8)
            .background(Color(hex: 0xFFF4E5))
        }
    }
}

/// "You're back online", shown over any screen for a few seconds when the internet returns.
struct BackOnlineNotice: View {
    @ObservedObject private var net = Connectivity.shared

    var body: some View {
        ZStack {
            if net.showBackOnline {
                HStack(spacing: 8) {
                    Image(systemName: "wifi").font(.system(size: 13, weight: .semibold)).accessibilityHidden(true)
                    Text(tr("You're back online", "आप फिर से ऑनलाइन हैं")).font(.vt(13, .semibold))
                }
                .foregroundColor(.white)
                .padding(.horizontal, 16).padding(.vertical, 10)
                .background(Capsule().fill(Color(hex: 0x047857)).shadow(color: .black.opacity(0.2), radius: 8, y: 2))
                .padding(.top, 8)
                .transition(.move(edge: .top).combined(with: .opacity))
                .onAppear { UIAccessibility.post(notification: .announcement, argument: tr("You're back online", "आप फिर से ऑनलाइन हैं")) }
            }
        }
        .allowsHitTesting(false)
        .animation(.easeInOut(duration: 0.25), value: net.showBackOnline)
    }
}
