import FirebaseAuth
import SwiftUI

typealias FirebaseAuthUser = FirebaseAuth.User

/// "98765 43210", "+91 98765 43210" or "919876543210" → "+919876543210"; nil if it isn't a usable number.
func normalizeIndianPhone(_ input: String) -> String? {
    let digits = input.filter(\.isNumber)
    if input.trimmingCharacters(in: .whitespaces).hasPrefix("+") && (10...15).contains(digits.count) { return "+" + digits }
    if digits.count == 10 { return "+91" + digits }
    if digits.count == 12 && digits.hasPrefix("91") { return "+" + digits }
    if digits.count == 11 && digits.hasPrefix("0") { return "+91" + digits.dropFirst() }
    return nil
}

/// Where the sign-up mobile number is in verification.
enum PhoneStep: Equatable {
    case idle
    case sending
    /// SMS sent; waiting for the 6-digit code.
    case codeSent(phone: String, checking: Bool)
    case verified(phone: String)
}

/// Shared by SignInView and CreateAccountView; each screen gets its own instance.
@MainActor
final class AuthViewModel: ObservableObject {
    @Published var isLoading = false
    @Published var errorMessage: String?
    @Published private(set) var phoneStep = PhoneStep.idle
    @Published var phoneError: String?

    private let authRepository = AuthRepository()
    private let userRepository = UserRepository()
    private var verificationId: String?

    func signIn(email: String, password: String, onSuccess: @escaping () -> Void) {
        if email.trimmingCharacters(in: .whitespaces).isEmpty || password.isEmpty {
            errorMessage = "Enter both email and password."
            return
        }
        isLoading = true
        errorMessage = nil
        Task {
            do {
                _ = try await authRepository.signIn(email: email, password: password)
                isLoading = false
                onSuccess()
            } catch {
                isLoading = false
                errorMessage = error.localizedDescription
            }
        }
    }

    /// Texts a code to `rawPhone`.
    func sendPhoneCode(_ rawPhone: String) {
        guard let phone = normalizeIndianPhone(rawPhone) else {
            phoneError = "Enter a valid 10-digit mobile number."
            return
        }
        phoneError = nil
        phoneStep = .sending
        Task {
            do {
                verificationId = try await authRepository.sendPhoneCode(phone)
                phoneStep = .codeSent(phone: phone, checking: false)
            } catch {
                phoneStep = .idle
                phoneError = error.localizedDescription
            }
        }
    }

    /// Checks the 6-digit `code` the user typed.
    func verifyPhoneCode(_ code: String) {
        guard case .codeSent(let phone, _) = phoneStep, let id = verificationId else { return }
        guard code.count == 6 else {
            phoneError = "Enter the 6-digit code."
            return
        }
        phoneError = nil
        phoneStep = .codeSent(phone: phone, checking: true)
        Task {
            do {
                _ = try await authRepository.signInWithPhone(verificationId: id, code: code, requireNew: true)
                phoneStep = .verified(phone: phone)
            } catch {
                phoneStep = verificationId != nil ? .codeSent(phone: phone, checking: false) : .idle
                phoneError = error.localizedDescription
            }
        }
    }

    /// The number was edited (or sign-up abandoned): drop the half-made, phone-only session.
    func resetPhone() {
        if let user = authRepository.currentUser, (user.email ?? "").isEmpty { authRepository.signOut() }
        verificationId = nil
        phoneError = nil
        phoneStep = .idle
    }

    func signUp(fullName: String, email: String, password: String, role: UserRole,
                photo: UIImage?, expert: ExpertDetails?, onSuccess: @escaping () -> Void) {
        guard case .verified(let phone) = phoneStep else {
            errorMessage = "Verify your mobile number first."
            return
        }
        isLoading = true
        errorMessage = nil
        Task {
            let user: FirebaseAuthUser
            do {
                user = try await authRepository.linkEmail(email: email, password: password, displayName: fullName)
            } catch {
                isLoading = false
                errorMessage = error.localizedDescription
                return
            }
            // The account exists even if this profile write fails, so don't block on it.
            let encodedPhoto = await Task.detached { photo.map(ProfilePhotos.encode) ?? "" }.value
            do {
                try await userRepository.createProfileForNewUser(
                    uid: user.uid, name: fullName.trimmingCharacters(in: .whitespaces), email: email.trimmingCharacters(in: .whitespaces),
                    role: role, phone: phone, photo: encodedPhoto, expert: expert)
            } catch {
                errorMessage = "Account created, but saving your profile failed: \(error.localizedDescription)"
            }
            isLoading = false
            onSuccess()
        }
    }

    func resendEmailVerification(_ onResult: @escaping (String) -> Void) {
        Task {
            do {
                try await authRepository.resendEmailVerification()
                onResult("Verification link sent again.")
            } catch {
                onResult(error.localizedDescription)
            }
        }
    }

    func refreshEmailVerified() async -> Bool { await authRepository.refreshEmailVerified() }

    func signOut() { authRepository.signOut() }
}

/// Forgot password by SMS: the code sent to the account's registered mobile
/// signs into that account (phone and email are linked on one account), the
/// new password is set on it, and then it's signed out again so the person
/// signs in with the new password. The mobile-OTP sign-in tabs use the same
/// steps and call keepSignedIn() once the code checks out.
@MainActor
final class PasswordResetModel: ObservableObject {
    enum Step { case phone, code, newPassword, done }

    @Published private(set) var step = Step.phone
    @Published private(set) var phone = ""
    @Published private(set) var busy = false
    @Published var error: String?
    private var verificationId: String?

    func sendCode(_ rawPhone: String) {
        guard let normalized = normalizeIndianPhone(rawPhone) else {
            error = "Enter a valid 10-digit mobile number."
            return
        }
        phone = normalized
        error = nil
        busy = true
        Task {
            do {
                verificationId = try await AuthRepository().sendPhoneCode(normalized)
                step = .code
            } catch {
                self.error = error.localizedDescription
            }
            busy = false
        }
    }

    func verifyCode(_ code: String) {
        guard let id = verificationId else { return }
        guard code.count == 6 else { error = "Enter the 6-digit code"; return }
        busy = true
        error = nil
        Task {
            do {
                let credential = PhoneAuthProvider.provider().credential(withVerificationID: id, verificationCode: code)
                let result = try await Auth.auth().signIn(with: credential)
                if (result.user.email ?? "").isEmpty {
                    // No full account has this number: undo the phone-only account that sign-in just made.
                    if result.additionalUserInfo?.isNewUser == true { try? await result.user.delete() }
                    try? Auth.auth().signOut()
                    error = "No account is registered with this mobile number."
                    step = .phone
                } else {
                    step = .newPassword
                }
            } catch {
                let code = AuthErrorCode.Code(rawValue: (error as NSError).code)
                self.error = code == .invalidVerificationCode || code == .sessionExpired
                    ? "That code isn't right. Check the SMS and try again." : error.localizedDescription
            }
            busy = false
        }
    }

    func setPassword(_ password: String, confirm: String) {
        guard password.count >= 6 else { error = "Use at least 6 characters."; return }
        guard password == confirm else { error = "Passwords do not match"; return }
        guard let user = Auth.auth().currentUser else { step = .phone; return }
        busy = true
        error = nil
        Task {
            do {
                try await user.updatePassword(to: password)
                try? Auth.auth().signOut()
                step = .done
            } catch {
                self.error = AuthErrorCode.Code(rawValue: (error as NSError).code) == .weakPassword
                    ? "That password is too weak. Try a longer one." : error.localizedDescription
            }
            busy = false
        }
    }

    /// Mobile OTP sign-in: stay signed in to the account the code verified.
    func keepSignedIn() { step = .done }

    /// Back to the number, to change it.
    func editNumber() { step = .phone; error = nil }

    /// Left before setting a new password: don't stay signed in through the back door.
    func abandon() {
        if step == .newPassword { try? Auth.auth().signOut() }
    }
}

// MARK: - Sign in

struct SignInView: View {
    let onSignInSuccess: () -> Void
    let onCreateAccount: () -> Void
    let onForgotPassword: () -> Void
    let onExpertSignIn: () -> Void

    @StateObject private var auth = AuthViewModel()
    @StateObject private var otp = PasswordResetModel()
    @State private var tab = 0
    @State private var email = ""
    @State private var password = ""
    @State private var phone = ""
    @State private var code = ""

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 0) {
                AiHero()
                VStack(alignment: .leading, spacing: 16) {
                    UnderlineTabs(labels: ["Email", "Mobile"], selected: $tab)
                    if tab == 0 { emailForm } else { mobileForm }
                    HStack(spacing: 0) {
                        Text("New here? ").font(.vt(12.5, .regular)).foregroundColor(.textSecondary)
                        Button("Create account", action: onCreateAccount).font(.vt(12.5, .semibold)).foregroundColor(.vastuPrimary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 4)
                    ExpertEntryCard(action: onExpertSignIn)
                    SecureNote().padding(.bottom, 20)
                }
                .padding(.horizontal, 24)
                .padding(.top, 24)
                .background(RoundedCornerShape(radius: 24, corners: [.topLeft, .topRight]).fill(Color.white))
                .offset(y: -20)
            }
        }
        .background(Color.white.ignoresSafeArea())
        .ignoresSafeArea(edges: .top)
        .darkScreenStatusBar()
        .onChange(of: otp.step) { step in
            // The mobile code verified an account: stay signed in and go on.
            if step == .newPassword { otp.keepSignedIn(); onSignInSuccess() }
        }
    }

    private var emailForm: some View {
        VStack(alignment: .trailing, spacing: 12) {
            VastuTextField(text: $email, placeholder: "Email", keyboard: .emailAddress, contentType: .username)
            VastuTextField(text: $password, placeholder: "Password", isPassword: true, contentType: .password)
            Button("Forgot password?", action: onForgotPassword).font(.vt(12, .medium)).foregroundColor(.textSecondary)
            if let error = auth.errorMessage {
                Text(error).font(.vt(12, .regular)).foregroundColor(.danger).frame(maxWidth: .infinity, alignment: .leading)
            }
            PrimaryButton(text: "Sign In", isLoading: auth.isLoading) {
                hideKeyboard()
                auth.signIn(email: email.trimmingCharacters(in: .whitespaces), password: password, onSuccess: onSignInSuccess)
            }
        }
    }

    private var mobileForm: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Text("+91").font(.vt(14, .medium)).foregroundColor(.textSecondary)
                ZStack(alignment: .leading) {
                    if phone.isEmpty { Text("Mobile number").font(.vt(14, .regular)).foregroundColor(.textHint) }
                    TextField("", text: Binding(get: { phone }, set: { value in
                        guard otp.step == .phone else { return }
                        phone = String(value.filter(\.isNumber).prefix(10))
                        otp.error = nil
                    }))
                    .font(.vt(14, .regular)).foregroundColor(.textPrimary)
                    .keyboardType(.phonePad).textContentType(.telephoneNumber)
                }
            }
            .padding(.horizontal, 16)
            .frame(height: 50)
            .background(RoundedRectangle(cornerRadius: 14).fill(Color.inputFill))
            let sent = otp.step == .code
            if sent {
                OtpBoxes(code: $code) { value in
                    otp.error = nil
                    if value.count == 6 && !otp.busy { otp.verifyCode(value) }
                }
                HStack {
                    Text("Code sent to +91 \(phone)").font(.vt(12, .regular)).foregroundColor(.textSecondary)
                    Spacer()
                    Button("Change") { code = ""; otp.editNumber() }.font(.vt(12, .semibold)).foregroundColor(.vastuPrimary)
                        .padding(.trailing, 12)
                    Button("Resend") { code = ""; otp.sendCode(phone) }.font(.vt(12, .semibold)).foregroundColor(.vastuPrimary)
                        .disabled(otp.busy)
                }
            }
            if let error = otp.error { Text(error).font(.vt(12, .regular)).foregroundColor(.danger) }
            if otp.busy {
                ProgressView().tint(.vastuPrimary).frame(maxWidth: .infinity).frame(height: 50)
            } else if sent {
                PrimaryButton(text: "Verify") { otp.verifyCode(code) }
            } else {
                PrimaryButton(text: "Get OTP") { hideKeyboard(); code = ""; otp.sendCode(phone) }
            }
        }
    }
}

/// The design's dark "I’m a Vastu expert · Sign in to the Partner app" card.
private struct ExpertEntryCard: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: "rosette").font(.system(size: 16, weight: .semibold)).foregroundColor(.textPrimary)
                    .frame(width: 36, height: 36)
                    .background(RoundedRectangle(cornerRadius: 11).fill(PartnerStyle.gold))
                VStack(alignment: .leading, spacing: 1) {
                    Text("I’m a Vastu expert").font(.vt(13, .semibold)).foregroundColor(.white)
                    Text("Sign in to the Partner app").font(.vt(11, .regular)).foregroundColor(.white.opacity(0.75))
                }
                Spacer()
                Image(systemName: "chevron.right").font(.system(size: 13, weight: .bold)).foregroundColor(.vastuSun)
            }
            .padding(.horizontal, 14).padding(.vertical, 12)
            .background(RoundedRectangle(cornerRadius: 16)
                .fill(LinearGradient(colors: [Color(hex: 0x14103A), Color(hex: 0x2A1D63)], startPoint: .topLeading, endPoint: .bottomTrailing))
                .shadow(color: Color(hex: 0x14103A).opacity(0.5), radius: 10, y: 6))
        }
        .buttonStyle(.plain)
    }
}

/// "India’s First AI Vastu" hero with the spinning orb and score chips.
private struct AiHero: View {
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                CompassMark(size: 17)
                    .frame(width: 30, height: 30)
                    .background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.12)))
                Text("Vastu Talks").font(.vt(14, .bold)).foregroundColor(.white)
                Spacer()
                HStack(spacing: 5) {
                    Image(systemName: "sparkles").font(.system(size: 10, weight: .bold))
                    Text("NEW · AI").font(.vt(10, .bold)).kerning(0.4)
                }
                .foregroundColor(.textPrimary)
                .padding(.horizontal, 10).padding(.vertical, 5)
                .background(Capsule().fill(LinearGradient(colors: [.vastuSun, Color(hex: 0xFB923C)], startPoint: .leading, endPoint: .trailing)))
            }
            ZStack {
                AiOrb(size: 110, iconSize: 44)
                VStack(alignment: .leading, spacing: 0) {
                    Text("VASTU SCORE").font(.vt(9, .semibold)).kerning(0.4).foregroundColor(.textSecondary)
                    (Text("86").font(.vt(18, .bold)).foregroundColor(.textPrimary)
                        + Text(" /100").font(.vt(10, .bold)).foregroundColor(Color(hex: 0x22A06B)))
                }
                .padding(.horizontal, 11).padding(.vertical, 8)
                .background(RoundedRectangle(cornerRadius: 14).fill(Color.white.opacity(0.95)).shadow(color: .black.opacity(0.25), radius: 10, y: 4))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .padding(.top, 10)
                GlassPill(text: "NE zone balanced") { Image(systemName: "sparkles").font(.system(size: 9)).foregroundColor(.vastuSun) }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                    .padding(.top, 6).padding(.trailing, 12)
                GlassPill(text: "Scanning floor plan…") { Circle().fill(Color(hex: 0x51CF66)).frame(width: 6, height: 6) }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                    .padding(.bottom, 14)
            }
            .frame(height: 118)
            .padding(.top, 10).padding(.bottom, 8)
            HStack(spacing: 0) {
                Text("India’s First ").font(.vt(24, .bold)).foregroundColor(.white)
                GradientText(text: "AI Vastu", font: .vt(24, .bold), gradient: Gradients.sunsetText)
            }
            .minimumScaleFactor(0.8)
            .lineLimit(1)
            Text("Scan your floor plan and get your Vastu score with smart remedies in seconds.")
                .font(.vt(12, .regular)).foregroundColor(.white.opacity(0.75))
                .multilineTextAlignment(.center).lineSpacing(4)
                .frame(maxWidth: 290)
                .padding(.top, 6)
            HStack(spacing: 6) {
                GlassPill("Floor plan scan")
                GlassPill("Instant score")
                GlassPill("Smart remedies")
            }
            .padding(.top, 10)
        }
        .padding(.horizontal, 21)
        .padding(.top, safeTop + 12)
        .padding(.bottom, 34)
        .background(NightHeroBackground())
        .clipShape(RoundedCornerShape(radius: 32, corners: [.bottomLeft, .bottomRight]))
    }
}

/// The top safe-area inset of the key window (for heroes drawn under the status bar).
var safeTop: CGFloat {
    (UIApplication.shared.connectedScenes.first as? UIWindowScene)?.keyWindow?.safeAreaInsets.top ?? 44
}

// MARK: - Create account

/// The specialties an expert can pick at sign-up (shown on their card and profile).
let expertSpecialties = [
    ("Residential", "Residential Vastu"), ("Commercial", "Commercial Vastu"), ("Industrial", "Industrial Vastu"),
    ("Astrology", "Astrology & Vastu"), ("Interior", "Interior Vastu"), ("Plot & Land", "Plot & Land Vastu")
]

struct CreateAccountView: View {
    var startAsExpert = false
    let onBack: () -> Void
    let onAccountCreated: () -> Void

    @StateObject private var auth = AuthViewModel()
    @State private var fullName = ""
    @State private var email = ""
    @State private var mobile = ""
    @State private var password = ""
    @State private var confirmPassword = ""
    @State private var agreed = false
    @State private var role = UserRole.normalUser
    @State private var photo: UIImage?
    @State private var specialty = ""
    @State private var experience = ""
    @State private var city = ""
    @State private var bio = ""
    /// Account made; waiting on the emailed verification link.
    @State private var awaitingEmail = false
    /// An expert's application went through: show "Application submitted".
    @State private var submitted = false
    @Environment(\.openURL) private var openURL

    private var isExpert: Bool { role == .vastuExpert }

    private var missing: [String] {
        var m: [String] = []
        if isExpert && photo == nil { m.append("profile photo") }
        if fullName.trimmingCharacters(in: .whitespaces).isEmpty { m.append("name") }
        if !email.contains("@") { m.append("email") }
        if case .verified = auth.phoneStep {} else { m.append("verified mobile number") }
        if isExpert {
            if specialty.isEmpty { m.append("specialty") }
            if Int(experience) == nil { m.append("years of experience") }
            if city.trimmingCharacters(in: .whitespaces).isEmpty { m.append("city") }
            if bio.trimmingCharacters(in: .whitespaces).isEmpty { m.append("about you") }
        }
        if password.count < 6 { m.append("password (6+ characters)") } else if password != confirmPassword { m.append("matching passwords") }
        if !agreed { m.append("agree to the Terms") }
        return m
    }

    var body: some View {
        ZStack {
            form
            if awaitingEmail && !submitted {
                VerifyEmailView(
                    onVerified: {
                        awaitingEmail = false
                        if isExpert { submitted = true } else { onAccountCreated() }
                    },
                    onUseAnotherAccount: { auth.signOut(); onBack() }
                )
            }
            if submitted {
                ApplicationSubmitted { auth.signOut(); onBack() }
            }
        }
        .onAppear { if startAsExpert { role = .vastuExpert } }
    }

    private func leave() {
        if !awaitingEmail { auth.resetPhone() }
        onBack()
    }

    private var form: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 0) {
                    HStack {
                        SquareIconButton(icon: "chevron.left", label: "Back", size: 36, tint: .white,
                                         background: .white.opacity(0.1), borderColor: .white.opacity(0.18), action: leave)
                        Spacer()
                        HStack(spacing: 7) {
                            CompassMark(size: 15)
                            Text("Vastu Talks").font(.vt(12.5, .semibold)).foregroundColor(.white)
                        }
                        Spacer()
                        Color.clear.frame(width: 36, height: 36)
                    }
                    Text("Create your account").font(.vt(24, .bold)).foregroundColor(.white).padding(.top, 22).padding(.bottom, 6)
                    Text(isExpert ? "Share your Vastu expertise and consult clients across India." : "Get AI Vastu insights and guidance from certified experts.")
                        .font(.vt(12.5, .regular)).foregroundColor(.white.opacity(0.75))
                }
                .padding(.horizontal, 22)
                .padding(.top, safeTop + 12)
                .padding(.bottom, 42)
                .background(NightHeroBackground())
                .clipShape(RoundedCornerShape(radius: 32, corners: [.bottomLeft, .bottomRight]))

                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 10) {
                        RoleCard(title: "User", sub: "Seek guidance", icon: "house", selected: role == .normalUser) { role = .normalUser }
                        RoleCard(title: "Vastu Expert", sub: "Offer consultations", icon: "rosette", selected: role == .vastuExpert) { role = .vastuExpert }
                    }
                    if isExpert {
                        HStack(spacing: 14) {
                            ProfilePhotoEditor(photo: "", name: fullName, size: 60, picked: photo) { photo = $0 }
                            Text(photo != nil ? "Tap to change photo" : "Add your profile photo (required)")
                                .font(.vt(12, .regular)).foregroundColor(photo == nil ? .vastuPrimary : .textSecondary)
                        }
                    }
                    VastuTextField(text: $fullName, placeholder: "Full name", icon: "person", contentType: .name)
                    VastuTextField(text: $email, placeholder: "Email", icon: "envelope", keyboard: .emailAddress, contentType: .emailAddress)
                    MobileVerifyField(mobile: $mobile, auth: auth)
                    VastuTextField(text: $password, placeholder: "Password", icon: "lock", isPassword: true, contentType: .newPassword)
                    VStack(alignment: .leading, spacing: 6) {
                        VastuTextField(text: $confirmPassword, placeholder: "Confirm password", icon: "lock", isPassword: true, contentType: .newPassword)
                        if !confirmPassword.isEmpty && password != confirmPassword {
                            Text("Passwords do not match").font(.vt(11, .regular)).foregroundColor(Color(hex: 0xE53E3E)).padding(.leading, 4)
                        }
                    }
                    if isExpert { expertDetails }
                    Group {
                    HStack(spacing: 0) {
                        Button { agreed.toggle() } label: {
                            RoundedRectangle(cornerRadius: 6).fill(agreed ? Color.vastuPrimary : .white)
                                .frame(width: 20, height: 20)
                                .overlay(RoundedRectangle(cornerRadius: 6).stroke(agreed ? Color.vastuPrimary : Color(hex: 0xCBD5E0), lineWidth: 1.5))
                                .overlay(Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundColor(.white).opacity(agreed ? 1 : 0))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Agree to the Terms and Privacy Policy")
                        Text("I agree to the ").font(.vt(11.5, .regular)).foregroundColor(.textSecondary).padding(.leading, 10)
                            .onTapGesture { agreed.toggle() }
                        Button("Terms") { openURL(AppLinks.privacyPolicy) }.font(.vt(11.5, .semibold)).foregroundColor(.vastuPrimary)
                        Text(" and ").font(.vt(11.5, .regular)).foregroundColor(.textSecondary)
                        Button("Privacy Policy") { openURL(AppLinks.privacyPolicy) }.font(.vt(11.5, .semibold)).foregroundColor(.vastuPrimary)
                    }
                    if let error = auth.errorMessage {
                        Text(error).font(.vt(12, .regular)).foregroundColor(Color(hex: 0xE53E3E))
                    }
                    GradientButton(text: isExpert ? "Apply as Expert" : "Create Account", enabled: missing.isEmpty, isLoading: auth.isLoading) {
                        hideKeyboard()
                        auth.signUp(fullName: fullName, email: email, password: password, role: role, photo: photo,
                                    expert: isExpert ? ExpertDetails(specialty: specialty, experienceYears: Int(experience) ?? 0,
                                                                     city: city.trimmingCharacters(in: .whitespaces),
                                                                     bio: bio.trimmingCharacters(in: .whitespacesAndNewlines)) : nil) {
                            awaitingEmail = true
                        }
                    }
                    if !missing.isEmpty {
                        Text("Still needed: " + missing.joined(separator: ", ")).font(.vt(11.5, .regular)).foregroundColor(.textSecondary)
                    }
                    HStack(spacing: 0) {
                        Text("Already have an account? ").font(.vt(12.5, .regular)).foregroundColor(.textSecondary)
                        Button("Sign in", action: leave).font(.vt(12.5, .semibold)).foregroundColor(.vastuPrimary)
                    }
                    .frame(maxWidth: .infinity)
                    SecureNote().padding(.bottom, 16)
                    }
                }
                .padding(.horizontal, 22)
                .padding(.top, 22)
                .background(RoundedCornerShape(radius: 24, corners: [.topLeft, .topRight]).fill(Color.white))
                .offset(y: -20)
            }
        }
        .background(Color.white.ignoresSafeArea())
        .ignoresSafeArea(edges: .top)
        .darkScreenStatusBar()
    }

    @ViewBuilder private var expertDetails: some View {
        HStack(spacing: 10) {
            Text("EXPERT DETAILS").font(.vt(11, .semibold)).kerning(0.4).foregroundColor(.vastuPrimary)
            Rectangle().fill(Color.dividerLine).frame(height: 1)
        }
        .padding(.top, 4)
        FlowLayout(spacing: 6) {
            ForEach(expertSpecialties, id: \.1) { label, option in
                let selected = specialty == option
                Button { specialty = option } label: {
                    Text(label).font(.vt(11.5, .medium)).foregroundColor(selected ? .vastuPrimary : .textBody)
                        .padding(.horizontal, 12).padding(.vertical, 8)
                        .background(Capsule().fill(selected ? Color.vastuPrimarySoft : .white))
                        .overlay(Capsule().stroke(selected ? Color.vastuPrimary : Color.cardBorder, lineWidth: 1))
                }
                .buttonStyle(.plain)
            }
        }
        HStack(spacing: 10) {
            VastuTextField(text: Binding(get: { experience }, set: { experience = String($0.filter(\.isNumber).prefix(2)) }),
                           placeholder: "Experience (yrs)", icon: "rosette", keyboard: .numberPad)
            VastuTextField(text: $city, placeholder: "City", icon: "mappin.and.ellipse", contentType: .addressCity)
        }
        VastuTextField(text: Binding(get: { bio }, set: { bio = String($0.prefix(400)) }),
                       placeholder: "About you: experience, approach and what you help clients with", icon: "info.circle", minLines: 3)
        Text("We verify every expert profile within 24 hours before it goes live.")
            .font(.vt(11, .regular)).foregroundColor(.textSecondary).lineSpacing(3)
    }
}

private struct RoleCard: View {
    let title: String
    let sub: String
    let icon: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 10) {
                Image(systemName: icon).font(.system(size: 15, weight: .semibold))
                    .foregroundColor(selected ? .white : .vastuPrimary)
                    .frame(width: 34, height: 34)
                    .background(RoundedRectangle(cornerRadius: 11).fill(selected ? Color.vastuPrimary : Color.vastuPrimarySoft))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.vt(13, .semibold)).foregroundColor(.textPrimary)
                    Text(sub).font(.vt(10.5, .regular)).foregroundColor(.textSecondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 16).fill(selected ? Color(hex: 0xF7F5FF) : .white))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(selected ? Color.vastuPrimary : Color.cardBorder, lineWidth: 1.5))
            .overlay(alignment: .topTrailing) {
                Circle().fill(selected ? Color.vastuPrimary : .white).frame(width: 18, height: 18)
                    .overlay(Circle().stroke(selected ? Color.vastuPrimary : Color(hex: 0xCBD5E0), lineWidth: 1.5))
                    .overlay(Image(systemName: "checkmark").font(.system(size: 9, weight: .bold)).foregroundColor(.white).opacity(selected ? 1 : 0))
                    .padding(14)
            }
        }
        .buttonStyle(.plain)
    }
}

/// The design's mobile field with its inline Verify step: tap Verify, a
/// 6-digit SMS code is sent, and once it checks out the field locks and shows "Verified".
private struct MobileVerifyField: View {
    @Binding var mobile: String
    @ObservedObject var auth: AuthViewModel
    @State private var code = ""

    private static let verifiedGreen = Color(hex: 0x16A34A)

    var body: some View {
        let step = auth.phoneStep
        let verified: Bool = { if case .verified = step { return true }; return false }()
        let sent: (phone: String, checking: Bool)? = { if case .codeSent(let p, let c) = step { return (p, c) }; return nil }()
        let canSend = normalizeIndianPhone(mobile) != nil && step == .idle
        VStack(alignment: .leading, spacing: 0) {
            VastuTextField(
                text: Binding(get: { mobile }, set: { value in
                    guard !verified else { return }
                    if step != .idle { auth.resetPhone() }
                    mobile = String(value.filter { $0.isNumber || $0 == "+" || $0 == " " }.prefix(16))
                }),
                placeholder: "Mobile number", icon: "iphone", keyboard: .phonePad, contentType: .telephoneNumber,
                trailingPadding: 70
            )
            .overlay(alignment: .trailing) {
                HStack(spacing: 0) {
                    if verified {
                        Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundColor(Self.verifiedGreen)
                        Text(" Verified").font(.vt(11.5, .semibold)).foregroundColor(Self.verifiedGreen)
                        Button("Edit") { auth.resetPhone() }.font(.vt(11.5, .semibold)).foregroundColor(.vastuPrimary).padding(.leading, 10)
                    } else if step == .sending {
                        ProgressView().tint(.vastuPrimary).padding(.trailing, 8)
                    } else if sent != nil {
                        Button("Edit") { auth.resetPhone() }.font(.vt(11.5, .semibold)).foregroundColor(.vastuPrimary).padding(.trailing, 6)
                    } else {
                        Button { hideKeyboard(); auth.sendPhoneCode(mobile) } label: {
                            Text("Verify").font(.vt(11.5, .semibold)).foregroundColor(.white)
                                .padding(.horizontal, 12).frame(height: 32)
                                .background(RoundedRectangle(cornerRadius: 9).fill(Color.vastuPrimary.opacity(canSend ? 1 : 0.45)))
                        }
                        .buttonStyle(.plain)
                        .disabled(!canSend)
                    }
                }
                .padding(.trailing, 9)
            }
            if let sent = sent {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 10) {
                        Image(systemName: "phone.fill").font(.system(size: 13)).foregroundColor(.white)
                            .frame(width: 30, height: 30).background(Circle().fill(Color.vastuPrimary))
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Code sent by SMS").font(.vt(12, .semibold)).foregroundColor(.textPrimary)
                            Text("Enter the 6-digit code sent to \(sent.phone)").font(.vt(10.5, .regular)).foregroundColor(.textSecondary)
                        }
                    }
                    OtpBoxes(code: $code) { value in
                        if value.count == 6 && !sent.checking { auth.verifyPhoneCode(value) }
                    }
                    HStack {
                        Button("Resend code") { code = ""; auth.resetPhone(); auth.sendPhoneCode(mobile) }
                            .font(.vt(11.5, .semibold)).foregroundColor(.vastuPrimary).disabled(sent.checking)
                        Spacer()
                        Button { auth.verifyPhoneCode(code) } label: {
                            ZStack {
                                if sent.checking { ProgressView().tint(.white) } else {
                                    Text("Verify").font(.vt(12.5, .semibold)).foregroundColor(.white)
                                }
                            }
                            .padding(.horizontal, 18).frame(height: 36)
                            .background(RoundedRectangle(cornerRadius: 10).fill(Color.vastuPrimary.opacity(code.count == 6 ? 1 : 0.45)))
                        }
                        .buttonStyle(.plain)
                        .disabled(code.count != 6 || sent.checking)
                    }
                }
                .padding(14)
                .background(RoundedRectangle(cornerRadius: 14).fill(Color(hex: 0xF7F5FF)))
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color(hex: 0xE9E5FF), lineWidth: 1))
                .padding(.top, 10)
            }
            if let error = auth.phoneError {
                Text(error).font(.vt(11, .regular)).foregroundColor(Color(hex: 0xE53E3E)).padding(.leading, 4).padding(.top, 6)
            }
        }
        .onChange(of: step) { newStep in
            if case .codeSent = newStep {} else { code = "" }
        }
    }
}

/// The design's "Application submitted" dialog after an expert applies.
private struct ApplicationSubmitted: View {
    let onDone: () -> Void

    var body: some View {
        ZStack {
            Color(hex: 0x0F0B2E).opacity(0.55).ignoresSafeArea()
            VStack(spacing: 0) {
                Circle().fill(Color(hex: 0xECFDF5)).frame(width: 68, height: 68)
                    .overlay(Circle().fill(Color(hex: 0x10B981)).frame(width: 48, height: 48)
                        .overlay(Image(systemName: "checkmark").font(.system(size: 20, weight: .bold)).foregroundColor(.white)))
                Text("Application submitted").font(.vt(19, .bold)).foregroundColor(.textPrimary).padding(.top, 18)
                Text("Your account has been successfully created and submitted for review! Our team will connect with you within 24 working hours. Thank you for your patience!")
                    .font(.vt(12.5, .regular)).foregroundColor(.textBody).multilineTextAlignment(.center).lineSpacing(4)
                    .padding(.top, 10)
                HStack(spacing: 4) {
                    Image(systemName: "clock").font(.system(size: 12)).foregroundColor(.vastuPrimary)
                    Text("Status: Under review").font(.vt(11, .semibold)).foregroundColor(.vastuPrimary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 9)
                .background(RoundedRectangle(cornerRadius: 12).fill(Color(hex: 0xF7F5FF)))
                .padding(.top, 20)
                PrimaryButton(text: "Back to Sign In", action: onDone).padding(.top, 20)
            }
            .padding(.horizontal, 22).padding(.top, 28).padding(.bottom, 22)
            .background(RoundedRectangle(cornerRadius: 24).fill(Color.white))
            .padding(24)
        }
    }
}

// MARK: - Verify email

/// Shown after sign-up until the emailed link is opened. Checks on its own
/// every few seconds while on screen; "I've verified" checks straight away.
struct VerifyEmailView: View {
    let onVerified: () -> Void
    let onUseAnotherAccount: () -> Void

    @StateObject private var auth = AuthViewModel()
    @State private var checking = false
    @State private var note: String?
    private let email = Auth.auth().currentUser?.email ?? ""

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 7) {
                        CompassMark(size: 15)
                        Text("Vastu Talks").font(.vt(12.5, .semibold)).foregroundColor(.white)
                    }
                    Text("Verify your email").font(.vt(24, .bold)).foregroundColor(.white).padding(.top, 22).padding(.bottom, 6)
                    Text("One last step to secure your account.").font(.vt(12.5, .regular)).foregroundColor(.white.opacity(0.75))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 22).padding(.top, safeTop + 20).padding(.bottom, 42)
                .background(NightHeroBackground())
                .clipShape(RoundedCornerShape(radius: 32, corners: [.bottomLeft, .bottomRight]))

                VStack(spacing: 16) {
                    Image(systemName: "envelope.badge").font(.system(size: 26)).foregroundColor(.vastuPrimary)
                        .frame(width: 68, height: 68).background(Circle().fill(Color.vastuPrimarySoft))
                    VStack(spacing: 4) {
                        Text("We sent a verification link to").font(.vt(13, .regular)).foregroundColor(.textBody)
                        Text(email).font(.vt(14, .semibold)).foregroundColor(.textPrimary)
                    }
                    .multilineTextAlignment(.center)
                    HStack(spacing: 4) {
                        Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundColor(Color(hex: 0x16A34A))
                        Text("Mobile number verified").font(.vt(11.5, .semibold)).foregroundColor(Color(hex: 0x166534))
                        Spacer()
                    }
                    .padding(.horizontal, 12).padding(.vertical, 9)
                    .background(RoundedRectangle(cornerRadius: 12).fill(Color(hex: 0xF0FDF4)))
                    Text("Open the link in that email, then come back here. Can't find it? Check your spam folder.")
                        .font(.vt(12, .regular)).foregroundColor(.textSecondary).multilineTextAlignment(.center).lineSpacing(3)
                    if let note = note {
                        Text(note).font(.vt(12, .regular)).foregroundColor(.vastuPrimary).multilineTextAlignment(.center)
                    }
                    GradientButton(text: "I've verified my email", isLoading: checking) {
                        checking = true
                        note = nil
                        Task {
                            let ok = await auth.refreshEmailVerified()
                            checking = false
                            if ok { onVerified() } else { note = "Not verified yet. Open the link in the email first." }
                        }
                    }
                    HStack(spacing: 18) {
                        Button("Resend link") { auth.resendEmailVerification { note = $0 } }
                            .font(.vt(12.5, .semibold)).foregroundColor(.vastuPrimary)
                        Button("Use another account", action: onUseAnotherAccount)
                            .font(.vt(12.5, .medium)).foregroundColor(.textSecondary)
                    }
                }
                .padding(.horizontal, 22).padding(.top, 28).padding(.bottom, 16)
                .background(RoundedCornerShape(radius: 24, corners: [.topLeft, .topRight]).fill(Color.white))
                .offset(y: -20)
            }
        }
        .background(Color.white.ignoresSafeArea())
        .ignoresSafeArea(edges: .top)
        .darkScreenStatusBar()
        .task {
            // Checks on its own while on screen, so coming back from the mail app is enough.
            while !Task.isCancelled {
                if await auth.refreshEmailVerified() {
                    onVerified()
                    return
                }
                try? await Task.sleep(nanoseconds: 4_000_000_000)
            }
        }
    }
}

// MARK: - Forgot password

/// The design's Forgot Password screen, with the code sent by SMS to the
/// registered mobile: mobile number → 6-digit code → new password → "All Set!".
struct ForgotPasswordView: View {
    let onBack: () -> Void

    @StateObject private var vm = PasswordResetModel()
    @State private var mobile = ""
    @State private var code = ""
    @State private var password = ""
    @State private var confirm = ""

    private var titles: (String, String) {
        switch vm.step {
        case .phone: return ("Forgot Password", "Enter your registered mobile number to receive a code")
        case .code: return ("Verify OTP", "Enter the code sent to \(vm.phone)")
        case .newPassword: return ("New Password", "Create a new secure password")
        case .done: return ("All Set!", "Your password has been reset")
        }
    }

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(hex: 0x4F46E5), Color(hex: 0x9333EA), Color(hex: 0xDB2777)], startPoint: .topLeading, endPoint: .bottomTrailing)
                .ignoresSafeArea()
            ScrollView(showsIndicators: false) {
                VStack(spacing: 0) {
                    VStack(alignment: .leading, spacing: 0) {
                        if vm.step != .done {
                            Button { vm.abandon(); onBack() } label: {
                                HStack(spacing: 2) {
                                    Image(systemName: "chevron.left").font(.system(size: 15, weight: .semibold))
                                    Text("Back").font(.vt(12.25, .regular))
                                }
                                .foregroundColor(.white.opacity(0.9))
                            }
                            .padding(.bottom, 21)
                        }
                        Text(titles.0).font(.vt(26.25, .semibold)).foregroundColor(.white)
                        Text(titles.1).font(.vt(12.25, .regular)).foregroundColor(.white.opacity(0.8)).padding(.top, 7)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 21).padding(.top, 28).padding(.bottom, 14)

                    VStack(alignment: .leading, spacing: 21) { card }
                        .padding(21)
                        .background(RoundedRectangle(cornerRadius: 21).fill(Color.white).shadow(color: Color(hex: 0x581C87).opacity(0.2), radius: 20, y: 10))
                        .padding(.horizontal, 21).padding(.bottom, 21)
                }
            }
        }
        .darkScreenStatusBar()
        .onDisappear { vm.abandon() }
    }

    @ViewBuilder private var card: some View {
        switch vm.step {
        case .phone:
            ResetField(label: "Mobile Number", text: Binding(get: { mobile }, set: {
                mobile = String($0.filter { $0.isNumber || $0 == "+" || $0 == " " }.prefix(16)); vm.error = nil
            }), placeholder: "98765 43210", icon: "iphone", keyboard: .phonePad, secure: false)
            if let error = vm.error { errorText(error) }
            GradientCta(text: vm.busy ? nil : "Send Code", enabled: normalizeIndianPhone(mobile) != nil) { hideKeyboard(); code = ""; vm.sendCode(mobile) }
        case .code:
            VStack(alignment: .leading, spacing: 7) {
                Text("Verification Code").font(.vt(12.25, .medium)).foregroundColor(.textPrimary)
                OtpBoxes(code: $code) { value in
                    vm.error = nil
                    if value.count == 6 && !vm.busy { vm.verifyCode(value) }
                }
                if let error = vm.error { errorText(error) }
            }
            GradientCta(text: vm.busy ? nil : "Verify Code", enabled: code.count == 6) { vm.verifyCode(code) }
            Button("Resend Code") { code = ""; vm.sendCode(mobile) }
                .font(.vt(12.25, .medium)).foregroundColor(.vastuPrimary).frame(maxWidth: .infinity).disabled(vm.busy)
        case .newPassword:
            ResetField(label: "New Password", text: Binding(get: { password }, set: { password = $0; vm.error = nil }),
                       placeholder: "••••••••", icon: "lock", keyboard: .default, secure: true)
            VStack(alignment: .leading, spacing: 0) {
                ResetField(label: "Confirm Password", text: Binding(get: { confirm }, set: { confirm = $0; vm.error = nil }),
                           placeholder: "••••••••", icon: "lock", keyboard: .default, secure: true)
                if !confirm.isEmpty && confirm != password { errorText("Passwords do not match") } else if let error = vm.error { errorText(error) }
            }
            GradientCta(text: vm.busy ? nil : "Reset Password", enabled: !password.isEmpty && password == confirm) {
                hideKeyboard(); vm.setPassword(password, confirm: confirm)
            }
        case .done:
            VStack(spacing: 0) {
                Circle().fill(LinearGradient(colors: [Color(hex: 0x51CF66), Color(hex: 0x22C55E)], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: 84, height: 84)
                    .shadow(color: Color(hex: 0x51CF66).opacity(0.3), radius: 10, y: 4)
                    .overlay(Image(systemName: "checkmark").font(.system(size: 36, weight: .bold)).foregroundColor(.white))
                Text("Password Reset").font(.vt(21, .semibold)).foregroundColor(.textPrimary).padding(.top, 21)
                Text("Your password has been successfully reset. Sign in with your new password.")
                    .font(.vt(12.25, .regular)).foregroundColor(.textSecondary).multilineTextAlignment(.center)
                    .frame(maxWidth: 280).padding(.top, 10.5).padding(.bottom, 28)
                GradientCta(text: "Back to Sign In", enabled: true, action: onBack)
            }
            .frame(maxWidth: .infinity)
            .padding(7)
        }
    }

    private func errorText(_ text: String) -> some View {
        Text(text).font(.vt(12, .regular)).foregroundColor(Color(hex: 0xC53030)).padding(.top, 6).padding(.leading, 3.5)
    }
}

private struct ResetField: View {
    let label: String
    @Binding var text: String
    let placeholder: String
    let icon: String
    let keyboard: UIKeyboardType
    let secure: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(label).font(.vt(12.25, .medium)).foregroundColor(.textPrimary)
            HStack(spacing: 10) {
                Image(systemName: icon).font(.system(size: 15)).foregroundColor(.textSecondary)
                ZStack(alignment: .leading) {
                    if text.isEmpty { Text(placeholder).font(.vt(12.25, .regular)).foregroundColor(.textHint) }
                    Group {
                        if secure { SecureField("", text: $text) } else { TextField("", text: $text) }
                    }
                    .font(.vt(12.25, .regular)).foregroundColor(.textPrimary).tint(.vastuPrimary)
                    .keyboardType(keyboard)
                    .textContentType(secure ? .newPassword : .telephoneNumber)
                }
            }
            .padding(.horizontal, 14).padding(.vertical, 12.25)
            .background(RoundedRectangle(cornerRadius: 14).fill(Color(hex: 0xF9FAFB)).shadow(color: .black.opacity(0.06), radius: 1, y: 1))
        }
    }
}

private struct GradientCta: View {
    let text: String?
    let enabled: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                RoundedRectangle(cornerRadius: 14).fill(Gradients.primaryButton)
                    .shadow(color: Color.vastuPrimary.opacity(0.25), radius: 8, y: 4)
                if let text = text {
                    Text(text).font(.vt(14, .medium)).foregroundColor(.white.opacity(enabled ? 1 : 0.6))
                } else {
                    ProgressView().tint(.white)
                }
            }
            .frame(height: 48)
        }
        .buttonStyle(.plain)
        .disabled(!enabled || text == nil)
    }
}

// MARK: - Expert sign in (Partner app)

enum PartnerStyle {
    /// Dark partner-app gradient used across the expert screens.
    static let hero = LinearGradient(colors: [Color(hex: 0x0B0920), Color(hex: 0x1E1650), Color(hex: 0x2E1A5E)], startPoint: .topLeading, endPoint: .bottomTrailing)
    static let gold = LinearGradient(colors: [Color(hex: 0xFFD93D), Color(hex: 0xF59E0B)], startPoint: .topLeading, endPoint: .bottomTrailing)
    static let ink = Color(hex: 0x1A1440)
    static let slate = Color(hex: 0x64748B)
}

/// The design's "Expert sign in" for the Partner app. Experts sign in with a
/// code sent to their registered mobile, or the email and password they
/// applied with. A non-expert account is turned away.
struct ExpertSignInView: View {
    let onSignedIn: () -> Void
    let onUserSignIn: () -> Void
    let onApply: () -> Void
    let onForgotPassword: () -> Void

    @StateObject private var auth = AuthViewModel()
    @StateObject private var otp = PasswordResetModel()
    @State private var useOtp = true
    @State private var mobile = ""
    @State private var code = ""
    @State private var email = ""
    @State private var password = ""
    @State private var checking = false
    @State private var errorText: String?

    /// Signed in by either tab: only partner accounts get through.
    private func checkRole() {
        checking = true
        Task {
            let role = try? await UserRepository().currentUserRole()
            checking = false
            if role == .vastuExpert {
                onSignedIn()
            } else {
                try? Auth.auth().signOut()
                errorText = "This isn't a partner account. Use User sign in instead."
            }
        }
    }

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 0) {
                PartnerHero(onBack: onUserSignIn)
                VStack(alignment: .leading, spacing: 16) {
                    HStack(spacing: 0) {
                        ForEach([(true, "Mobile OTP"), (false, "Email")], id: \.1) { isOtp, label in
                            let on = useOtp == isOtp
                            Button { useOtp = isOtp; errorText = nil } label: {
                                Text(label).font(.vt(13, on ? .bold : .medium)).foregroundColor(on ? .textPrimary : PartnerStyle.slate)
                                    .frame(maxWidth: .infinity).frame(height: 38)
                                    .background(RoundedRectangle(cornerRadius: 9).fill(on ? Color.white : .clear))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(4)
                    .background(RoundedRectangle(cornerRadius: 12).fill(Color(hex: 0xF1F1F5)))
                    if useOtp { otpForm } else { emailForm }
                    applyCard
                    HStack(spacing: 0) {
                        Text("Looking for Vastu advice? ").font(.vt(12.5, .regular)).foregroundColor(PartnerStyle.slate)
                        Button("User sign in", action: onUserSignIn).font(.vt(12.5, .semibold)).foregroundColor(.vastuPrimary)
                    }
                    .frame(maxWidth: .infinity).padding(.top, 8)
                    HStack(spacing: 6) {
                        Image(systemName: "checkmark.shield").font(.system(size: 12)).foregroundColor(Color(hex: 0x10B981))
                        Text("Client details stay private and encrypted").font(.vt(11, .medium)).foregroundColor(PartnerStyle.slate)
                    }
                    .frame(maxWidth: .infinity).padding(.bottom, 20)
                }
                .padding(.horizontal, 24).padding(.top, 24)
                .background(RoundedCornerShape(radius: 24, corners: [.topLeft, .topRight]).fill(Color.white))
                .offset(y: -20)
            }
        }
        .background(Color.white.ignoresSafeArea())
        .ignoresSafeArea(edges: .top)
        .darkScreenStatusBar()
        .onChange(of: otp.step) { step in
            if step == .newPassword { otp.keepSignedIn(); checkRole() }
        }
    }

    private var otpForm: some View {
        let sent = otp.step == .code
        return VStack(alignment: .leading, spacing: 12) {
            fieldLabel("Registered mobile number")
            VastuTextField(text: Binding(get: { mobile }, set: { value in
                guard !sent else { return }
                mobile = String(value.filter { $0.isNumber || $0 == " " || $0 == "+" }.prefix(16))
                otp.error = nil
            }), placeholder: "98765 43210", keyboard: .phonePad, contentType: .telephoneNumber, trailingPadding: sent ? 30 : 0)
            .overlay(alignment: .trailing) {
                if sent {
                    Button("Edit") { code = ""; otp.editNumber() }.font(.vt(12, .semibold)).foregroundColor(.vastuPrimary).padding(.trailing, 14)
                }
            }
            if sent {
                OtpBoxes(code: $code) { value in
                    otp.error = nil
                    if value.count == 6 && !otp.busy { otp.verifyCode(value) }
                }
                HStack {
                    Text("Code sent to \(otp.phone)").font(.vt(12, .regular)).foregroundColor(PartnerStyle.slate)
                    Spacer()
                    Button("Resend") { code = ""; errorText = nil; otp.sendCode(mobile) }
                        .font(.vt(12, .semibold)).foregroundColor(.vastuPrimary).disabled(otp.busy)
                }
            }
            if let error = otp.error ?? errorText { Text(error).font(.vt(12, .regular)).foregroundColor(.danger) }
            inkButton(sent ? "Verify & sign in" : "Get OTP", busy: otp.busy || checking) {
                if !sent { hideKeyboard(); code = ""; errorText = nil; otp.sendCode(mobile) }
                else if code.count == 6 { otp.verifyCode(code) }
                else { errorText = "Enter the 6-digit OTP" }
            }
        }
    }

    private var emailForm: some View {
        VStack(alignment: .leading, spacing: 12) {
            fieldLabel("Registered email")
            VastuTextField(text: $email, placeholder: "you@example.com", keyboard: .emailAddress, contentType: .username)
            fieldLabel("Password")
            VastuTextField(text: $password, placeholder: "Enter password", isPassword: true, contentType: .password)
            Button("Forgot password?", action: onForgotPassword).font(.vt(12, .medium)).foregroundColor(PartnerStyle.slate)
                .frame(maxWidth: .infinity, alignment: .trailing)
            if let error = errorText ?? auth.errorMessage { Text(error).font(.vt(12, .regular)).foregroundColor(.danger) }
            inkButton("Sign in", busy: auth.isLoading || checking) {
                hideKeyboard()
                errorText = nil
                if email.trimmingCharacters(in: .whitespaces).isEmpty || password.isEmpty {
                    errorText = "Enter your registered email and password"
                    return
                }
                auth.signIn(email: email.trimmingCharacters(in: .whitespaces), password: password, onSuccess: checkRole)
            }
        }
    }

    private var applyCard: some View {
        HStack(spacing: 12) {
            Image(systemName: "person.badge.plus").font(.system(size: 15)).foregroundColor(Color(hex: 0xB45309))
                .frame(width: 34, height: 34).background(RoundedRectangle(cornerRadius: 11).fill(Color(hex: 0xFEF3C7)))
            VStack(alignment: .leading, spacing: 1) {
                Text("Not a partner yet?").font(.vt(12.5, .semibold)).foregroundColor(.textPrimary)
                Text("Apply in 2 minutes · verified within 24 hrs").font(.vt(11, .regular)).foregroundColor(Color(hex: 0x78350F))
            }
            Spacer(minLength: 0)
            Button(action: onApply) {
                Text("Apply").font(.vt(12, .semibold)).foregroundColor(.white)
                    .padding(.horizontal, 14).frame(height: 34)
                    .background(RoundedRectangle(cornerRadius: 10).fill(Color.textPrimary))
            }
            .buttonStyle(.plain)
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 16).fill(Color(hex: 0xFFFBEB)))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color(hex: 0xFDE68A), lineWidth: 1))
    }

    private func fieldLabel(_ text: String) -> some View {
        Text(text).font(.vt(11.5, .semibold)).foregroundColor(Color(hex: 0x4A5568))
    }

    private func inkButton(_ title: String, busy: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            ZStack {
                RoundedRectangle(cornerRadius: 14).fill(PartnerStyle.ink)
                if busy { ProgressView().tint(.white) } else { Text(title).font(.vt(14, .semibold)).foregroundColor(.white) }
            }
            .frame(height: 50)
        }
        .buttonStyle(.plain)
        .disabled(busy)
    }
}

private struct PartnerHero: View {
    let onBack: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                SquareIconButton(icon: "arrow.left", label: "Back to user sign in", size: 36, tint: .white,
                                 background: .white.opacity(0.1), borderColor: .white.opacity(0.18), action: onBack)
                Spacer()
                HStack(spacing: 7) {
                    CompassMark(size: 16)
                    Text("Vastu Talks").font(.vt(13, .bold)).foregroundColor(.white)
                    Text("PARTNER").font(.vt(9.5, .heavy)).kerning(0.6).foregroundColor(.textPrimary)
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(Capsule().fill(PartnerStyle.gold))
                }
                Spacer()
                Color.clear.frame(width: 36, height: 36)
            }
            HStack(spacing: 14) {
                Image(systemName: "rosette").font(.system(size: 26, weight: .semibold)).foregroundColor(.textPrimary)
                    .frame(width: 58, height: 58).background(RoundedRectangle(cornerRadius: 18).fill(PartnerStyle.gold))
                VStack(alignment: .leading, spacing: 4) {
                    Text("Expert sign in").font(.vt(23, .bold)).foregroundColor(.white)
                    Text("Manage consultations, availability and earnings.").font(.vt(12, .regular)).foregroundColor(.white.opacity(0.78))
                }
            }
            .padding(.top, 26)
            HStack(spacing: 6) {
                heroChip("bolt", "Live requests")
                heroChip("indianrupeesign", "Weekly payouts")
                heroChip("sparkles", "AI scan reports")
            }
            .padding(.top, 18)
        }
        .padding(.horizontal, 22).padding(.top, safeTop + 8).padding(.bottom, 44)
        .background(
            ZStack {
                PartnerStyle.hero
                Circle().fill(Color(hex: 0xF59E0B).opacity(0.35)).frame(width: 220, height: 220).blur(radius: 80)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing).offset(x: 50, y: -70)
                Circle().fill(Color.vastuPrimary.opacity(0.45)).frame(width: 200, height: 200).blur(radius: 70)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading).offset(x: -50, y: 90)
            }
        )
        .clipShape(RoundedCornerShape(radius: 32, corners: [.bottomLeft, .bottomRight]))
    }

    private func heroChip(_ icon: String, _ text: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon).font(.system(size: 10, weight: .semibold)).foregroundColor(.vastuSun)
            Text(text).font(.vt(10, .medium)).foregroundColor(.white)
        }
        .padding(.horizontal, 10).padding(.vertical, 6)
        .background(Capsule().fill(Color.white.opacity(0.1)))
        .overlay(Capsule().stroke(Color.white.opacity(0.16), lineWidth: 1))
    }
}

/// A rectangle with only its top corners rounded.
struct UnevenTopRoundedRectangle: Shape {
    let radius: CGFloat

    func path(in rect: CGRect) -> Path {
        Path(UIBezierPath(roundedRect: rect, byRoundingCorners: [.topLeft, .topRight],
                          cornerRadii: CGSize(width: radius, height: radius)).cgPath)
    }
}

func hideKeyboard() {
    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
}

/// Wraps its children onto new lines, like Compose's FlowRow.
struct FlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, maxX: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > width {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            x += size.width + spacing
            maxX = max(maxX, x - spacing)
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: min(maxX, width), height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowHeight: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > bounds.minX && x + size.width > bounds.maxX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            view.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

/// Public pages the app links to (Firebase Hosting, from hosting/ in the Android project).
enum AppLinks {
    static let privacyPolicy = URL(string: "https://vastu-app-1075f.web.app/privacy.html")!
    static let deleteAccount = URL(string: "https://vastu-app-1075f.web.app/delete-account.html")!
}
