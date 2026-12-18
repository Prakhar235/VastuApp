import FirebaseAuth
import FirebaseFirestore
import FirebaseFunctions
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

/// Where the sign-up email is in verification (an emailed link, checked inline like the mobile).
enum EmailStep: Equatable {
    case idle
    case sending
    /// Link sent; waiting for it to be opened.
    case linkSent(email: String)
    case verified(email: String)
}

/// Debug builds only: a mobile number that skips the SMS code and the
/// "already registered" check, so sign-up can be tested end to end again and
/// again (each run makes a fresh email/password account). Release builds never accept it.
let testSignupPhone = "+919999999999"
func isTestSignupPhone(_ phone: String?) -> Bool {
    #if DEBUG
    return phone == testSignupPhone
    #else
    return false
    #endif
}

/// Shared by SignInView and CreateAccountView; each screen gets its own instance.
@MainActor
final class AuthViewModel: ObservableObject {
    @Published var isLoading = false
    @Published var errorMessage: String?
    @Published private(set) var phoneStep = PhoneStep.idle
    @Published var phoneError: String?
    @Published private(set) var emailStep = EmailStep.idle
    @Published var emailError: String?
    /// Set once the account is saved: leaving the screen then keeps the session.
    private var signUpDone = false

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
        if isTestSignupPhone(phone) {
            // Test number: no SMS, no Firebase phone account, never "already registered".
            if (authRepository.currentUser?.email ?? "").isEmpty { authRepository.signOut() }
            phoneStep = .verified(phone: phone)
            return
        }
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

    /// Emails a verification link for `email`. The password is saved with it, so
    /// the mobile must be verified and the password set first.
    func verifyEmail(_ email: String, password: String, confirmPassword: String, displayName: String) {
        emailError = nil
        let trimmed = email.trimmingCharacters(in: .whitespaces)
        let problem: String? = {
            if trimmed.range(of: #"^[^@\s]+@[^@\s]+\.[^@\s]+$"#, options: .regularExpression) == nil { return "Enter a valid email." }
            if case .verified = phoneStep {} else { return "Verify your mobile number first." }
            if password.count < 6 { return "Set a password (6+ characters) first. It's saved with your email." }
            if password != confirmPassword { return "Passwords don't match." }
            return nil
        }()
        if let problem = problem { emailError = problem; return }
        emailStep = .sending
        Task {
            do {
                let verified = try await authRepository.startEmailVerification(email: trimmed, password: password, displayName: displayName)
                emailStep = verified ? .verified(email: trimmed) : .linkSent(email: trimmed)
            } catch {
                emailStep = .idle
                emailError = error.localizedDescription
            }
        }
    }

    /// Checks whether the emailed link has been opened yet.
    func checkEmailVerified() async {
        guard case .linkSent(let email) = emailStep else { return }
        if await authRepository.isEmailVerified(email) { emailStep = .verified(email: email) }
    }

    /// The email was edited: it has to be verified again.
    func resetEmail() {
        emailError = nil
        emailStep = .idle
    }

    /// Leaving sign-up before it's done: drop the half-made session this screen started.
    func abandonSignUp() {
        if signUpDone { return }
        var phoneVerified = false
        if case .verified = phoneStep { phoneVerified = true }
        if phoneVerified || emailStep != .idle { authRepository.signOut() } else { resetPhone() }
    }

    func signUp(fullName: String, email: String, password: String, role: UserRole,
                photo: UIImage?, expert: ExpertDetails?, onSuccess: @escaping () -> Void) {
        guard case .verified(let phone) = phoneStep else {
            errorMessage = "Verify your mobile number first."
            return
        }
        let test = isTestSignupPhone(phone)
        let emailOk: Bool = {
            if case .verified(let e) = emailStep { return e.caseInsensitiveCompare(email.trimmingCharacters(in: .whitespaces)) == .orderedSame }
            return false
        }()
        if !test && !emailOk {
            errorMessage = "Verify your email first."
            return
        }
        isLoading = true
        errorMessage = nil
        Task {
            let user: FirebaseAuthUser
            do {
                if test {
                    // Test number: no phone-verified session to link to, so make a plain email account.
                    user = try await authRepository.signUp(email: email, password: password, displayName: fullName)
                    try? await authRepository.resendEmailVerification()
                } else {
                    user = try await authRepository.finishSignUp(password: password, displayName: fullName)
                }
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
            signUpDone = true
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
    /// An expert can pick several specialties; stored joined as one string (see ExpertProfile.specialties).
    @State private var specialties: [String] = []
    @State private var experience = ""
    @State private var city = ""
    @State private var bio = ""
    @State private var chatFee = ""
    @State private var videoFee = ""
    /// The "Request submitted" dialog is showing.
    @State private var submitted = false
    /// When the expert applied (here, or earlier from this phone and not approved yet):
    /// the form shows the design's "Application under review" countdown and can't apply again.
    @State private var reviewAt: Int64? = PendingApplication.load()?.atMillis
    @Environment(\.openURL) private var openURL

    private var isExpert: Bool { role == .vastuExpert }
    /// Expert role with an application already in review: the form is replaced by the review status.
    private var locked: Bool { isExpert && reviewAt != nil }

    private var emailVerified: Bool {
        if case .verified(let e) = auth.emailStep { return e.caseInsensitiveCompare(email.trimmingCharacters(in: .whitespaces)) == .orderedSame }
        return false
    }

    /// Everything still missing, so the user knows why the button is disabled.
    private var missing: [String] {
        var m: [String] = []
        if isExpert && photo == nil { m.append("profile photo") }
        if fullName.trimmingCharacters(in: .whitespaces).isEmpty { m.append("name") }
        if !email.contains("@") { m.append("email") }
        if case .verified(let phone) = auth.phoneStep {
            // Debug test number: no phone session to verify an email on.
            if email.contains("@") && !isTestSignupPhone(phone) && !emailVerified { m.append("verified email") }
        } else { m.append("verified mobile number") }
        if isExpert {
            if specialties.isEmpty { m.append("specialty") }
            if (Int(experience) ?? 0) < 1 { m.append("years of experience (at least 1)") }
            if city.trimmingCharacters(in: .whitespaces).isEmpty { m.append("city") }
            if bio.trimmingCharacters(in: .whitespacesAndNewlines).count < 20 { m.append("about you") }
            if (Int(chatFee) ?? 0) < ExpertProfile.minRate { m.append("chat fee") }
            if (Int(videoFee) ?? 0) < ExpertProfile.minRate { m.append("video call fee") }
        }
        if password.count < 6 { m.append("password (6+ characters)") } else if password != confirmPassword { m.append("matching passwords") }
        if !agreed { m.append("agree to the Terms") }
        return m
    }

    var body: some View {
        ZStack {
            form
            // "Got it" (or ✕) closes the dialog and, as in the design, stays on the form
            // scrolled to the top, where the "Application under review" countdown shows.
            // The account can't be used until it's approved, so sign it out now.
            if submitted, let at = reviewAt {
                ApplicationSubmitted(submittedAt: at) {
                    submitted = false
                    auth.signOut()
                    scrollToTop = true
                }
            }
        }
        .onAppear { if startAsExpert { role = .vastuExpert } }
    }

    @State private var scrollToTop = false

    /// Leaving sign-up half-way must not leave a half-made session behind.
    private func leave() {
        auth.abandonSignUp()
        onBack()
    }

    private var form: some View {
        ScrollViewReader { proxy in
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
                .id("top")

                VStack(alignment: .leading, spacing: 14) {
                    if isExpert, let at = reviewAt { ApplicationUnderReviewCard(submittedAt: at) }
                    HStack(spacing: 10) {
                        RoleCard(title: "User", sub: "Seek guidance", icon: "house", selected: role == .normalUser) { role = .normalUser }
                        RoleCard(title: "Vastu Expert", sub: "Offer consultations", icon: "rosette", selected: role == .vastuExpert) { role = .vastuExpert }
                    }
                    if locked {
                        let name = PendingApplication.load()?.name ?? ""
                        Text((name.isEmpty ? "Your" : "\(name), your") +
                             " expert application has been sent. You can't send another one while it's being reviewed. " +
                             "We'll let you know once it's approved, then sign in from the Partner app.")
                            .font(.vt(12.5, .regular)).foregroundColor(.textBody).lineSpacing(4)
                        GradientButton(text: "Application under review") { submitted = true }
                    } else {
                        fields
                    }
                    Group {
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
        .onChange(of: scrollToTop) { go in
            if go { withAnimation { proxy.scrollTo("top", anchor: .top) }; scrollToTop = false }
        }
        }
        .background(Color.white.ignoresSafeArea())
        .ignoresSafeArea(edges: .top)
        .darkScreenStatusBar()
    }

    @ViewBuilder private var fields: some View {
        Group {
        // Experts need a photo for their card in the directory.
        if isExpert {
            HStack(spacing: 14) {
                ProfilePhotoEditor(photo: "", name: fullName, size: 64, picked: photo) { photo = $0 }
                VStack(alignment: .leading, spacing: 3) {
                    (Text(photo != nil ? "Change profile photo" : "Add your profile photo")
                        + Text(photo == nil ? " *" : "").foregroundColor(.requiredRed))
                        .font(.vt(13.5, .semibold)).foregroundColor(.vastuPrimary)
                    if photo != nil {
                        Button("Remove photo") { photo = nil }.font(.vt(12, .semibold)).foregroundColor(Color(hex: 0xC53030))
                    } else {
                        Text("A clear photo of your face. Clients see it on your profile.")
                            .font(.vt(12, .regular)).foregroundColor(Color(hex: 0x5B6475)).lineSpacing(2)
                    }
                }
            }
        }
        (Text("Fields marked ") + Text("*").font(.vt(12, .semibold)).foregroundColor(.requiredRed) + Text(" are required"))
            .font(.vt(12, .regular)).foregroundColor(Color(hex: 0x5B6475))
        VastuTextField(text: $fullName, placeholder: "Full name", icon: "person", contentType: .name, required: true)
        EmailVerifyField(email: $email, auth: auth, password: password, confirmPassword: confirmPassword, fullName: fullName)
        // The email is saved on this number's account: changing the number would lose it.
        MobileVerifyField(mobile: $mobile, auth: auth, canEdit: auth.emailStep == .idle)
        VStack(alignment: .leading, spacing: 8) {
            VastuTextField(text: $password, placeholder: "Password", icon: "lock", isPassword: true, contentType: .newPassword, required: true)
            PasswordRules(password: password).padding(.horizontal, 2)
        }
        VStack(alignment: .leading, spacing: 6) {
            VastuTextField(text: $confirmPassword, placeholder: "Confirm password", icon: "lock", isPassword: true, contentType: .newPassword, required: true)
            if !confirmPassword.isEmpty && password != confirmPassword {
                Text("Passwords do not match").font(.vt(11, .regular)).foregroundColor(Color(hex: 0xE53E3E)).padding(.leading, 4)
            }
        }
        }
        if isExpert { expertDetails }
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
            Text(" *").font(.vt(11.5, .semibold)).foregroundColor(.requiredRed)
        }
        if let error = auth.errorMessage {
            Text(error).font(.vt(12, .regular)).foregroundColor(Color(hex: 0xE53E3E))
        }
        GradientButton(text: isExpert ? "Apply as Expert" : "Create Account", enabled: missing.isEmpty, isLoading: auth.isLoading) {
            hideKeyboard()
            let expert: ExpertDetails? = isExpert ? ExpertDetails(
                specialty: ExpertProfile.joinSpecialties(expertSpecialties.map(\.1).filter { specialties.contains($0) }),
                experienceYears: Int(experience) ?? 1,
                city: city.trimmingCharacters(in: .whitespaces),
                bio: bio.trimmingCharacters(in: .whitespacesAndNewlines),
                chatRatePerMin: min(max(Int(chatFee) ?? 0, ExpertProfile.minRate), ExpertProfile.maxRate),
                videoRatePerMin: min(max(Int(videoFee) ?? 0, ExpertProfile.minRate), ExpertProfile.maxRate)
            ) : nil
            auth.signUp(fullName: fullName, email: email, password: password, role: role, photo: photo, expert: expert) {
                if isExpert {
                    // The application now exists: remember it so this phone can't send another.
                    let now = millisNow()
                    if let uid = Auth.auth().currentUser?.uid {
                        PendingApplication.save(uid: uid, atMillis: now, name: fullName.trimmingCharacters(in: .whitespaces))
                    }
                    reviewAt = now
                    submitted = true
                } else {
                    // The email was verified on the form, so the account is ready.
                    onAccountCreated()
                }
            }
        }
        if !missing.isEmpty && isExpert {
            Text("Still needed: " + missing.joined(separator: ", ")).font(.vt(11.5, .regular)).foregroundColor(.textSecondary)
        }
    }

    @ViewBuilder private var expertDetails: some View {
        HStack(spacing: 10) {
            Text("EXPERT DETAILS").font(.vt(11, .semibold)).kerning(0.4).foregroundColor(.vastuPrimary)
            Rectangle().fill(Color.dividerLine).frame(height: 1)
        }
        .padding(.top, 4)
        ExpertDetailsFields(specialties: $specialties, experience: $experience, city: $city, bio: $bio)
        ConsultationFees(chat: $chatFee, video: $videoFee)
        Text("We review every expert profile within 24 working hours before it goes live.")
            .font(.vt(11, .regular)).foregroundColor(.textSecondary).lineSpacing(3)
    }
}

/// Specialties (pick all that apply), experience with "yrs", city and About:
/// the expert details on the Register form and on Update your application.
struct ExpertDetailsFields: View {
    @Binding var specialties: [String]
    @Binding var experience: String
    @Binding var city: String
    @Binding var bio: String

    var body: some View {
        (Text("Your specialties: pick all that apply") + Text(" *").font(.vt(11.5, .semibold)).foregroundColor(.requiredRed))
            .font(.vt(11.5, .regular)).foregroundColor(.textSecondary)
        FlowLayout(spacing: 6) {
            ForEach(expertSpecialties, id: \.1) { label, option in
                let selected = specialties.contains(option)
                Button {
                    if selected { specialties.removeAll { $0 == option } } else { specialties.append(option) }
                } label: {
                    Text(label).font(.vt(11.5, .medium)).foregroundColor(selected ? .vastuPrimary : .textBody)
                        .padding(.horizontal, 12).padding(.vertical, 8)
                        .background(Capsule().fill(selected ? Color.vastuPrimarySoft : .white))
                        .overlay(Capsule().stroke(selected ? Color.vastuPrimary : Color.cardBorder, lineWidth: 1))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        HStack(spacing: 10) {
            // Digits only, no leading zeros, at most 2 (as in the design).
            VastuTextField(text: Binding(get: { experience }, set: { value in
                let digits = value.filter(\.isNumber)
                let trimmed = String(digits.drop(while: { $0 == "0" }).prefix(2))
                experience = trimmed.isEmpty && !digits.isEmpty ? "0" : trimmed
            }), placeholder: "Experience", icon: "rosette", keyboard: .numberPad, required: true, suffix: "yrs")
            VastuTextField(text: $city, placeholder: "City", icon: "mappin.and.ellipse", contentType: .addressCity, required: true)
        }
        if !experience.isEmpty && (Int(experience) ?? 0) < 1 {
            Text("Experience must be at least 1 year").font(.vt(12, .regular)).foregroundColor(Color(hex: 0xC53030)).padding(.leading, 4)
        }
        VastuTextField(text: Binding(get: { bio }, set: { bio = String($0.prefix(400)) }),
                       placeholder: "About you: experience, approach and what you help clients with", icon: "info.circle",
                       minLines: 3, required: true)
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
    var canEdit = true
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
                trailingPadding: 70, required: true
            )
            .overlay(alignment: .trailing) {
                HStack(spacing: 0) {
                    if verified {
                        Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundColor(Self.verifiedGreen)
                        Text(" Verified").font(.vt(11.5, .semibold)).foregroundColor(Self.verifiedGreen).padding(.trailing, canEdit ? 0 : 6)
                        if canEdit {
                            Button("Edit") { auth.resetPhone() }.font(.vt(11.5, .semibold)).foregroundColor(.vastuPrimary).padding(.leading, 10)
                        }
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

/// An expert application sent from this phone that the team hasn't approved
/// yet. The account is signed out right after applying, so the expert's entry
/// can't be read then: this on-device record is what makes sign-up show
/// "Application under review" with the time left instead of letting them apply
/// again. Saved when the application is made, or when Expert Sign In finds the
/// account still pending; cleared once that expert signs in approved.
enum PendingApplication {
    struct Record { let uid: String; let atMillis: Int64; let name: String }
    private static let key = "expert_application"

    static func load() -> Record? {
        guard let d = UserDefaults.standard.dictionary(forKey: key), let uid = d["uid"] as? String else { return nil }
        return Record(uid: uid, atMillis: (d["at"] as? NSNumber)?.int64Value ?? 0, name: d["name"] as? String ?? "")
    }

    static func save(uid: String, atMillis: Int64, name: String) {
        UserDefaults.standard.set(["uid": uid, "at": NSNumber(value: atMillis), "name": name], forKey: key)
    }

    /// Approved (or the record belongs to `uid` and it's no longer pending).
    static func clear(uid: String? = nil) {
        if uid == nil || load()?.uid == uid { UserDefaults.standard.removeObject(forKey: key) }
    }
}

private let reviewMillis: Int64 = 24 * 60 * 60 * 1000

/// What's left of the 24 h review that started at `submittedAt`, at `now`.
private func reviewTimeLeft(_ submittedAt: Int64, now: Date) -> (label: String, fraction: Double) {
    let nowMs = Int64(now.timeIntervalSince1970 * 1000)
    let leftMs = min(max(submittedAt + reviewMillis - nowMs, 0), reviewMillis)
    let left = leftMs / 1000
    return (String(format: "%dh %02dm %02ds", left / 3600, left % 3600 / 60, left % 60), 1 - Double(leftMs) / Double(reviewMillis))
}

/// The design's "Request submitted" dialog after an expert applies, with the
/// time left of the 24 working hours the team takes to review them.
struct ApplicationSubmitted: View {
    let submittedAt: Int64
    let onDone: () -> Void

    var body: some View {
        ZStack {
            Color(hex: 0x0F0B2E).opacity(0.55).ignoresSafeArea()
            VStack(spacing: 0) {
                Circle().fill(Color(hex: 0xECFDF5)).frame(width: 68, height: 68)
                    .overlay(Circle().fill(Color(hex: 0x10B981)).frame(width: 48, height: 48)
                        .overlay(Image(systemName: "checkmark").font(.system(size: 20, weight: .bold)).foregroundColor(.white)))
                Text("Request submitted").font(.vt(19, .bold)).foregroundColor(.textPrimary).padding(.top, 18)
                (Text("Your request has been submitted and will be reviewed by our internal team. We’ll get back to you within ")
                    + Text("24 working hours").font(.vt(13, .bold)).foregroundColor(.textPrimary) + Text("."))
                    .font(.vt(13, .regular)).foregroundColor(.textBody).multilineTextAlignment(.center).lineSpacing(5)
                    .padding(.top, 10)
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    HStack(spacing: 4) {
                        Image(systemName: "clock").font(.system(size: 12)).foregroundColor(Color(hex: 0x5B4BD6))
                        Text("Status: Under review · \(reviewTimeLeft(submittedAt, now: context.date).label) left")
                            .font(.vt(12, .semibold)).foregroundColor(Color(hex: 0x5B4BD6)).monospacedDigit()
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 9).padding(.horizontal, 12)
                    .background(RoundedRectangle(cornerRadius: 12).fill(Color(hex: 0xF7F5FF)))
                }
                .padding(.top, 16)
                PrimaryButton(text: "Got it", action: onDone).padding(.top, 20)
            }
            .padding(.horizontal, 22).padding(.top, 28).padding(.bottom, 22)
            .background(RoundedRectangle(cornerRadius: 24).fill(Color.white))
            .overlay(alignment: .topTrailing) {
                Button(action: onDone) {
                    Image(systemName: "xmark").font(.system(size: 14, weight: .semibold)).foregroundColor(Color(hex: 0x334155))
                        .frame(width: 40, height: 40).background(Circle().fill(Color(hex: 0xF1F1F6)))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close")
                .padding(12)
            }
            .padding(24)
        }
    }
}

/// The design's "Application under review" card: the time left of the 24
/// working hours, a progress bar, and when they applied / can expect a reply.
struct ApplicationUnderReviewCard: View {
    let submittedAt: Int64

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let t = reviewTimeLeft(submittedAt, now: context.date)
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    Image(systemName: "clock").font(.system(size: 16, weight: .semibold)).foregroundColor(.white)
                        .frame(width: 38, height: 38).background(RoundedRectangle(cornerRadius: 12).fill(Color.vastuPrimary))
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Application under review").font(.vt(14, .bold)).foregroundColor(.textPrimary)
                        Text("Our team will get back to you within 24 working hours.").font(.vt(12, .regular)).foregroundColor(.textBody)
                    }
                }
                HStack(alignment: .lastTextBaseline) {
                    Text(t.label).font(.vt(22, .bold)).foregroundColor(.textPrimary).monospacedDigit()
                    Spacer()
                    Text("remaining").font(.vt(12, .regular)).foregroundColor(.textBody)
                }
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color(hex: 0xE9E5FB))
                        Capsule().fill(LinearGradient(colors: [.vastuPrimary, Color(hex: 0xA855F7)], startPoint: .leading, endPoint: .trailing))
                            .frame(width: geo.size.width * max(t.fraction, 0.02))
                    }
                }
                .frame(height: 6)
                Text(Self.whenLine(submittedAt)).font(.vt(12, .regular)).foregroundColor(.textBody).lineSpacing(3)
            }
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 16).fill(LinearGradient(colors: [Color(hex: 0xF7F5FF), Color(hex: 0xFFF7ED)], startPoint: .topLeading, endPoint: .bottomTrailing)))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color(hex: 0xE4DDFE), lineWidth: 1))
        }
    }

    private static func whenLine(_ submittedAt: Int64) -> String {
        let at = Date(timeIntervalSince1970: TimeInterval(submittedAt) / 1000)
        let by = at.addingTimeInterval(TimeInterval(reviewMillis) / 1000)
        let time = DateFormatter(); time.locale = Locale(identifier: "en_IN"); time.dateFormat = "h:mm a"
        let day = DateFormatter(); day.locale = Locale(identifier: "en_IN"); day.dateFormat = "EEE, d MMM"
        let atDay = Calendar.current.isDateInToday(at) ? "today" : day.string(from: at)
        return "Submitted \(atDay), \(time.string(from: at).lowercased()) · Expect a reply by \(day.string(from: by)), \(time.string(from: by).lowercased())"
    }
}

/// ₹30 or ₹22.5, like the design's rounding to two decimals.
private func rupeesLabel(_ amount: Double) -> String {
    let rounded = (amount * 100).rounded() / 100
    return "₹" + (rounded.truncatingRemainder(dividingBy: 1) == 0 ? String(Int(rounded)) : String(rounded))
}

/// The design's "Your consultation fee" card: what clients pay per minute for
/// a chat and a video call, what the expert keeps after the platform fee, and
/// the platform-fee note.
struct ConsultationFees: View {
    @Binding var chat: String
    @Binding var video: String
    @ObservedObject private var wallet = Wallet.shared

    var body: some View {
        let share = min(max(wallet.expertSharePercent, 0), 100)
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Your consultation fee").font(.vt(14, .bold)).foregroundColor(.textPrimary)
                Text("The price clients pay per minute. Set any amount; there is no minimum or maximum.")
                    .font(.vt(12, .regular)).foregroundColor(Color(hex: 0x5B6475)).lineSpacing(2)
            }
            HStack(alignment: .top, spacing: 10) {
                FeeField(label: "Chat", hint: "e.g. 30", value: $chat, sharePercent: share)
                FeeField(label: "Video call", hint: "e.g. 40", value: $video, sharePercent: share)
            }
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "info.circle.fill").font(.system(size: 16)).foregroundColor(Color(hex: 0xB45309))
                VStack(alignment: .leading, spacing: 3) {
                    Text("\(100 - share)% platform fee is deducted from your earnings").font(.vt(12.5, .bold)).foregroundColor(Color(hex: 0x78350F))
                    Text("You receive \(share)% of every paid session. Set your price with this in mind. Example: if you charge ₹40/min, you earn \(rupeesLabel(40 * Double(share) / 100))/min.")
                        .font(.vt(12, .regular)).foregroundColor(Color(hex: 0x78350F)).lineSpacing(3)
                }
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 12).fill(Color(hex: 0xFFFBEB)))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color(hex: 0xFDE68A), lineWidth: 1))
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 16).fill(Color.white))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color(hex: 0xECECF3), lineWidth: 1))
    }
}

private struct FeeField: View {
    let label: String
    let hint: String
    @Binding var value: String
    let sharePercent: Int

    var body: some View {
        let n = Int(value) ?? 0
        VStack(alignment: .leading, spacing: 6) {
            (Text(label) + Text(" *").foregroundColor(.requiredRed)).font(.vt(12, .semibold)).foregroundColor(Color(hex: 0x334155))
            HStack(spacing: 6) {
                Text("₹").font(.vt(14, .semibold)).foregroundColor(Color(hex: 0x334155))
                ZStack(alignment: .leading) {
                    if value.isEmpty { Text(hint).font(.vt(14, .regular)).foregroundColor(.textHint) }
                    TextField("", text: Binding(get: { value }, set: { v in
                        value = String(v.filter(\.isNumber).drop(while: { $0 == "0" }).prefix(5))
                    }))
                    .font(.vt(14, .regular)).foregroundColor(.textPrimary).tint(.vastuPrimary)
                    .keyboardType(.numberPad)
                    .accessibilityLabel("\(label) fee in rupees per minute")
                }
                Text("/min").font(.vt(12, .regular)).foregroundColor(Color(hex: 0x5B6475))
            }
            .padding(.horizontal, 14)
            .frame(height: 50)
            .background(RoundedRectangle(cornerRadius: 14).fill(Color.inputFill))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(n > 0 ? Color(hex: 0xC4B5FD) : .clear, lineWidth: 1))
            Text(n > 0 ? "You earn \(rupeesLabel(Double(n * sharePercent) / 100))/min after \(100 - sharePercent)%" : "Client pays this per minute")
                .font(.vt(12, .regular)).foregroundColor(n > 0 ? Color(hex: 0x15803D) : Color(hex: 0x5B6475)).lineSpacing(2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The design's password hint and its three rules, each ticked green once met.
private struct PasswordRules: View {
    let password: String

    var body: some View {
        let rules: [(String, Bool)] = [
            ("At least 6 characters", password.count >= 6),
            ("Mix letters and numbers (recommended)", password.contains(where: \.isLetter) && password.contains(where: \.isNumber)),
            ("Add a capital letter or symbol (recommended)", password.contains(where: \.isUppercase) || password.contains { !$0.isLetter && !$0.isNumber })
        ]
        VStack(alignment: .leading, spacing: 5) {
            Text("Create a strong password that you don’t use for other apps.").font(.vt(12, .regular)).foregroundColor(Color(hex: 0x5B6475))
            ForEach(rules, id: \.0) { text, ok in
                HStack(spacing: 6) {
                    Image(systemName: "checkmark").font(.system(size: 8, weight: .heavy)).foregroundColor(.white)
                        .frame(width: 16, height: 16).background(Circle().fill(ok ? Color(hex: 0x22C55E) : Color(hex: 0xCBD5E1)))
                    Text(text).font(.vt(12, .regular)).foregroundColor(ok ? Color(hex: 0x15803D) : Color(hex: 0x5B6475))
                }
            }
        }
    }
}

/// The email field with an inline Verify step, like the mobile's: tap Verify
/// and a link is emailed; once it's opened (checked every few seconds, and on
/// "I've opened it") the field shows "Verified". The account is only made after that.
private struct EmailVerifyField: View {
    @Binding var email: String
    @ObservedObject var auth: AuthViewModel
    let password: String
    let confirmPassword: String
    let fullName: String
    @State private var checking = false
    @Environment(\.scenePhase) private var scenePhase

    private static let verifiedGreen = Color(hex: 0x16A34A)

    var body: some View {
        let step = auth.emailStep
        let verified: Bool = { if case .verified = step { return true }; return false }()
        let sentTo: String? = { if case .linkSent(let e) = step { return e }; return nil }()
        let canSend = email.contains("@") && step == .idle
        VStack(alignment: .leading, spacing: 0) {
            VastuTextField(
                text: Binding(get: { email }, set: { value in
                    guard !verified && sentTo == nil else { return }
                    if step != .idle { auth.resetEmail() }
                    email = value.trimmingCharacters(in: .whitespaces)
                }),
                placeholder: "Email", icon: "envelope", keyboard: .emailAddress, contentType: .emailAddress,
                trailingPadding: 70, required: true
            )
            .overlay(alignment: .trailing) {
                HStack(spacing: 0) {
                    if verified {
                        Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundColor(Self.verifiedGreen)
                        Text(" Verified").font(.vt(11.5, .semibold)).foregroundColor(Self.verifiedGreen)
                        Button("Edit") { auth.resetEmail() }.font(.vt(11.5, .semibold)).foregroundColor(.vastuPrimary).padding(.leading, 10)
                    } else if step == .sending {
                        ProgressView().tint(.vastuPrimary).padding(.trailing, 8)
                    } else if sentTo != nil {
                        Button("Edit") { auth.resetEmail() }.font(.vt(11.5, .semibold)).foregroundColor(.vastuPrimary).padding(.trailing, 6)
                    } else {
                        Button {
                            hideKeyboard()
                            auth.verifyEmail(email, password: password, confirmPassword: confirmPassword, displayName: fullName)
                        } label: {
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
            if let sentTo = sentTo {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 10) {
                        Image(systemName: "envelope.fill").font(.system(size: 13)).foregroundColor(.white)
                            .frame(width: 30, height: 30).background(Circle().fill(Color.vastuPrimary))
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Check your email").font(.vt(12, .semibold)).foregroundColor(.textPrimary)
                            Text("Open the link we sent to \(sentTo), then come back. Check spam if it's not there.")
                                .font(.vt(10.5, .regular)).foregroundColor(.textSecondary)
                        }
                    }
                    HStack {
                        Button("Resend link") {
                            auth.resetEmail()
                            auth.verifyEmail(email, password: password, confirmPassword: confirmPassword, displayName: fullName)
                        }
                        .font(.vt(11.5, .semibold)).foregroundColor(.vastuPrimary)
                        Spacer()
                        Button {
                            checking = true
                            Task { await auth.checkEmailVerified(); checking = false }
                        } label: {
                            ZStack {
                                if checking { ProgressView().tint(.white) } else {
                                    Text("I've opened it").font(.vt(12.5, .semibold)).foregroundColor(.white)
                                }
                            }
                            .padding(.horizontal, 18).frame(height: 36)
                            .background(RoundedRectangle(cornerRadius: 10).fill(Color.vastuPrimary))
                        }
                        .buttonStyle(.plain)
                        .disabled(checking)
                    }
                }
                .padding(14)
                .background(RoundedRectangle(cornerRadius: 14).fill(Color(hex: 0xF7F5FF)))
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color(hex: 0xE9E5FF), lineWidth: 1))
                .padding(.top, 10)
                // Coming back from the mail app is enough: keep checking while the link is out.
                .task(id: "\(sentTo)-\(scenePhase == .active)") {
                    guard scenePhase == .active else { return }
                    while !Task.isCancelled {
                        await auth.checkEmailVerified()
                        try? await Task.sleep(nanoseconds: 4_000_000_000)
                    }
                }
            }
            if let error = auth.emailError {
                Text(error).font(.vt(11, .regular)).foregroundColor(Color(hex: 0xE53E3E)).padding(.leading, 4).padding(.top, 6)
            }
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
    @State private var expertId = ""
    @State private var lookingUp = false
    @State private var password = ""
    @State private var checking = false
    @State private var errorText: String?
    /// Signed in while still pending approval: when they applied, for the review countdown.
    @State private var pendingSince: Int64?

    /// Signed in by either tab: only partner accounts get through.
    private func checkRole() {
        checking = true
        Task {
            let repo = UserRepository()
            let role = try? await repo.currentUserRole()
            var expert: ExpertProfile?
            if role == .vastuExpert, let uid = Auth.auth().currentUser?.uid { expert = try? await repo.getExpert(uid) }
            checking = false
            if let expert = expert, expert.pendingReview {
                try? Auth.auth().signOut()
                // Same "Request submitted" dialog and 24 h countdown as after applying,
                // and sign-up on this phone now shows "under review" instead of a new application.
                let at = expert.createdAtMillis > 0 ? expert.createdAtMillis : millisNow()
                PendingApplication.save(uid: expert.uid, atMillis: at, name: expert.name)
                pendingSince = at
            } else if role == .vastuExpert {
                if let uid = expert?.uid { PendingApplication.clear(uid: uid) }
                onSignedIn()
            } else {
                try? Auth.auth().signOut()
                errorText = "This isn't a partner account. Use User sign in instead."
            }
        }
    }

    /// The design's Expert ID tab: the expertSignIn function checks the ID and
    /// password on the server and only then gives back the account's email, which
    /// signs in as usual (so an Expert ID can't be turned into an email without the password).
    private func signInWithExpertId() {
        hideKeyboard()
        errorText = nil
        let id = expertId.trimmingCharacters(in: .whitespaces).uppercased()
        if id.isEmpty || password.isEmpty {
            errorText = "Enter your Expert ID and password"
            return
        }
        lookingUp = true
        Task {
            var email: String?
            do {
                let result = try await Functions.functions().httpsCallable("expertSignIn").call(["expertId": id, "password": password])
                email = (result.data as? [String: Any])?["email"] as? String
                if email == nil { errorText = "Couldn't sign in. Try again." }
            } catch {
                let ns = error as NSError
                if ns.domain == FunctionsErrorDomain, let code = FunctionsErrorCode(rawValue: ns.code) {
                    switch code {
                    case .invalidArgument, .permissionDenied, .resourceExhausted: errorText = ns.localizedDescription
                    case .unavailable: errorText = "No internet connection. Try again."
                    default: errorText = "Couldn't sign in. Try again."
                    }
                } else {
                    errorText = "Couldn't sign in. Try again."
                }
            }
            lookingUp = false
            if let email = email { auth.signIn(email: email, password: password, onSuccess: checkRole) }
        }
    }

    var body: some View {
        ZStack {
            content
            if let at = pendingSince { ApplicationSubmitted(submittedAt: at) { pendingSince = nil } }
        }
    }

    private var content: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 0) {
                PartnerHero(onBack: onUserSignIn)
                VStack(alignment: .leading, spacing: 16) {
                    HStack(spacing: 0) {
                        ForEach([(true, "Mobile OTP"), (false, "Expert ID")], id: \.1) { isOtp, label in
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
            fieldLabel("Expert ID")
            VastuTextField(text: Binding(get: { expertId }, set: { value in
                expertId = String(value.uppercased().filter { !$0.isWhitespace }.prefix(14))
            }), placeholder: "VT-EXP-1024", keyboard: .asciiCapable, contentType: .username)
            .textInputAutocapitalization(.characters)
            fieldLabel("Password")
            VastuTextField(text: $password, placeholder: "Enter password", isPassword: true, contentType: .password)
            Button("Forgot password?", action: onForgotPassword).font(.vt(12, .medium)).foregroundColor(PartnerStyle.slate)
                .frame(maxWidth: .infinity, alignment: .trailing)
            if let error = errorText ?? auth.errorMessage { Text(error).font(.vt(12, .regular)).foregroundColor(.danger) }
            inkButton("Sign in", busy: auth.isLoading || checking || lookingUp, action: signInWithExpertId)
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

// MARK: - Update your application

/// Opened from the "Update my application" link in a Request info email
/// (vastutalks://update-application?r=<request id>). The applicant signs in,
/// sees what the team asked for, and gets their application filled in to edit:
/// photo, name, specialties, experience, city, about and fees. Send saves it to
/// their experts/{uid} entry and marks the request answered, which emails the
/// team and puts the application back in the admin console's Pending tab
/// (functions/notifications.js onInfoResponded).
struct UpdateApplicationView: View {
    let requestId: String
    let onForgotPassword: () -> Void
    let onDone: () -> Void

    private enum Load: Equatable {
        case signIn, loading
        /// The link isn't for the account that's signed in (or the request is gone).
        case wrongAccount
        case ready(InfoRequest, ExpertProfile)
        case sent
    }

    /// What the team asked for, from infoRequests/{id}.
    fileprivate struct InfoRequest: Equatable {
        let uid: String
        let items: [String]
        let message: String
        let respondedAtMillis: Int64
    }

    @StateObject private var auth = AuthViewModel()
    @State private var state: Load = Auth.auth().currentUser == nil ? .signIn : .loading
    @State private var signedInUid = Auth.auth().currentUser?.uid

    private var db: Firestore { Firestore.firestore() }

    /// Signed in: fetch the request and the application it's about.
    private func load(_ uid: String) async {
        state = .loading
        do {
            let doc = try await db.collection("infoRequests").document(requestId).getDocument()
            guard doc.exists, let d = doc.data(), d["uid"] as? String == uid else { state = .wrongAccount; return }
            let request = InfoRequest(uid: uid, items: d["items"] as? [String] ?? [], message: d["message"] as? String ?? "",
                                      respondedAtMillis: (d["respondedAtMillis"] as? NSNumber)?.int64Value ?? 0)
            guard let data = try await db.collection("experts").document(uid).getDocument().data() else { state = .wrongAccount; return }
            var expert = ExpertProfile(data: data)
            expert.uid = uid
            state = .ready(request, expert)
        } catch {
            state = .wrongAccount // permission denied = someone else's request
        }
    }

    private func leave() {
        // Pending applicants aren't kept signed in; approved experts stay signed in.
        switch state {
        case .ready(_, let expert) where !expert.pendingReview: break
        default: auth.signOut()
        }
        onDone()
    }

    var body: some View {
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
                    Text("Update your application").font(.vt(24, .bold)).foregroundColor(.white).padding(.top, 22).padding(.bottom, 6)
                    Text("Your details are filled in. Change what our team asked for, then send it back for review.")
                        .font(.vt(12.5, .regular)).foregroundColor(.white.opacity(0.75))
                }
                .padding(.horizontal, 22)
                .padding(.top, safeTop + 12)
                .padding(.bottom, 42)
                .background(NightHeroBackground())
                .clipShape(RoundedCornerShape(radius: 32, corners: [.bottomLeft, .bottomRight]))

                VStack(alignment: .leading, spacing: 14) {
                    switch state {
                    case .signIn:
                        UpdateSignInPart(auth: auth, onForgotPassword: onForgotPassword) { signedInUid = Auth.auth().currentUser?.uid }
                    case .loading:
                        ProgressView().tint(.vastuPrimary).frame(maxWidth: .infinity).padding(40)
                    case .wrongAccount:
                        Text("This link isn't for the account you're signed in with, or it has expired. Sign in with the email you applied with.")
                            .font(.vt(13, .regular)).foregroundColor(.textBody).lineSpacing(4)
                        GradientButton(text: "Sign in with another account") {
                            auth.signOut()
                            signedInUid = nil
                            state = .signIn
                        }
                    case .ready(let request, let expert):
                        UpdateEditPart(request: request, expert: expert) { changed in
                            // Marks the request answered: that's what tells the team (onInfoResponded).
                            try await db.collection("infoRequests").document(requestId)
                                .updateData(["respondedAtMillis": millisNow(), "changed": changed])
                            state = .sent
                        }
                    case .sent:
                        Circle().fill(Color(hex: 0xDCFCE7)).frame(width: 64, height: 64)
                            .overlay(Image(systemName: "checkmark").font(.system(size: 26, weight: .bold)).foregroundColor(Color(hex: 0x15803D)))
                            .frame(maxWidth: .infinity)
                        Text("Update sent").font(.vt(19, .bold)).foregroundColor(.textPrimary).frame(maxWidth: .infinity)
                        Text("Thank you. Our team will review your application again and get back to you within 24 working hours.")
                            .font(.vt(13, .regular)).foregroundColor(.textSecondary).multilineTextAlignment(.center).lineSpacing(4)
                            .frame(maxWidth: .infinity)
                        GradientButton(text: "Done", action: leave)
                    }
                    SecureNote().padding(.bottom, 16)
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
        .task(id: signedInUid) { if let uid = signedInUid { await load(uid) } }
    }
}

/// Email + password, for an applicant who isn't signed in on this phone.
private struct UpdateSignInPart: View {
    @ObservedObject var auth: AuthViewModel
    let onForgotPassword: () -> Void
    let onSignedIn: () -> Void
    @State private var email = ""
    @State private var password = ""

    var body: some View {
        Text("Sign in with the email and password you applied with.").font(.vt(13, .regular)).foregroundColor(.textBody).lineSpacing(4)
        VastuTextField(text: Binding(get: { email }, set: { email = $0.trimmingCharacters(in: .whitespaces) }),
                       placeholder: "Email", icon: "envelope", keyboard: .emailAddress, contentType: .username)
        VastuTextField(text: $password, placeholder: "Password", icon: "lock", isPassword: true, contentType: .password)
        if let error = auth.errorMessage { Text(error).font(.vt(12, .regular)).foregroundColor(Color(hex: 0xC53030)) }
        Button("Forgot password?", action: onForgotPassword).font(.vt(12.5, .semibold)).foregroundColor(.vastuPrimary)
        GradientButton(text: "Sign in", enabled: email.contains("@") && !password.isEmpty, isLoading: auth.isLoading) {
            hideKeyboard()
            auth.signIn(email: email, password: password, onSuccess: onSignedIn)
        }
    }
}

/// The application, filled in, with what the team asked for at the top.
private struct UpdateEditPart: View {
    let request: UpdateApplicationView.InfoRequest
    let expert: ExpertProfile
    let onSaved: (_ changed: [String]) async throws -> Void

    @State private var photo: UIImage?
    @State private var name = ""
    @State private var specialties: [String] = []
    @State private var experience = ""
    @State private var city = ""
    @State private var bio = ""
    @State private var chatFee = ""
    @State private var videoFee = ""
    @State private var sending = false
    @State private var error: String?
    @State private var loaded = false

    private var missing: [String] {
        var m: [String] = []
        if name.trimmingCharacters(in: .whitespaces).isEmpty { m.append("name") }
        if specialties.isEmpty { m.append("specialty") }
        if (Int(experience) ?? 0) < 1 { m.append("years of experience (at least 1)") }
        if city.trimmingCharacters(in: .whitespaces).isEmpty { m.append("city") }
        if bio.trimmingCharacters(in: .whitespacesAndNewlines).count < 20 { m.append("about you") }
        if (Int(chatFee) ?? 0) < ExpertProfile.minRate { m.append("chat fee") }
        if (Int(videoFee) ?? 0) < ExpertProfile.minRate { m.append("video call fee") }
        return m
    }

    var body: some View {
        Group {
            // What the team asked for.
            VStack(alignment: .leading, spacing: 8) {
                Text("Our team asked for").font(.vt(13, .bold)).foregroundColor(Color(hex: 0x1E3A8A))
                ForEach(request.items, id: \.self) { item in
                    HStack(spacing: 8) {
                        Circle().fill(Color(hex: 0x1D6FE0)).frame(width: 6, height: 6)
                        Text(item).font(.vt(13, .medium)).foregroundColor(Color(hex: 0x1E3A8A))
                    }
                }
                if !request.message.isEmpty {
                    Text(request.message).font(.vt(12.5, .regular)).foregroundColor(Color(hex: 0x334155)).lineSpacing(3)
                }
                if request.respondedAtMillis > 0 {
                    Text("You already sent an update. You can send another one.").font(.vt(12, .regular)).foregroundColor(Color(hex: 0x5B6475))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 16).fill(Color(hex: 0xEFF6FF)))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color(hex: 0xBFDBFE), lineWidth: 1))

            HStack(spacing: 14) {
                ProfilePhotoEditor(photo: expert.photo, name: name, size: 64, picked: photo) { photo = $0 }
                VStack(alignment: .leading, spacing: 3) {
                    Text("Change profile photo").font(.vt(13.5, .semibold)).foregroundColor(.vastuPrimary)
                    Text("A clear photo of your face. Clients see it on your profile.").font(.vt(12, .regular)).foregroundColor(Color(hex: 0x5B6475))
                }
            }
            VastuTextField(text: $name, placeholder: "Full name", icon: "person", contentType: .name, required: true)
        }
        ExpertDetailsFields(specialties: $specialties, experience: $experience, city: $city, bio: $bio)
        ConsultationFees(chat: $chatFee, video: $videoFee)
        Group {
            if let error = error { Text(error).font(.vt(12, .regular)).foregroundColor(Color(hex: 0xC53030)) }
            GradientButton(text: "Send updated details", enabled: missing.isEmpty && !sending, isLoading: sending, action: send)
            if !missing.isEmpty {
                Text("Still needed: " + missing.joined(separator: ", ")).font(.vt(11.5, .regular)).foregroundColor(.textSecondary)
            }
        }
        .onAppear {
            guard !loaded else { return }
            loaded = true
            name = expert.name
            specialties = expert.specialties
            experience = expert.experienceYears > 0 ? String(expert.experienceYears) : ""
            city = expert.city
            bio = expert.bio
            chatFee = expert.chatRatePerMin > 0 ? String(expert.chatRatePerMin) : ""
            videoFee = expert.videoRatePerMin > 0 ? String(expert.videoRatePerMin) : ""
        }
    }

    private func send() {
        hideKeyboard()
        let spec = ExpertProfile.joinSpecialties(expertSpecialties.map(\.1).filter { specialties.contains($0) })
        let exp = Int(experience) ?? 1
        let chat = min(max(Int(chatFee) ?? 0, ExpertProfile.minRate), ExpertProfile.maxRate)
        let video = min(max(Int(videoFee) ?? 0, ExpertProfile.minRate), ExpertProfile.maxRate)
        let trimmedName = name.trimmingCharacters(in: .whitespaces)
        let trimmedCity = city.trimmingCharacters(in: .whitespaces)
        let trimmedBio = bio.trimmingCharacters(in: .whitespacesAndNewlines)
        // Plain words for the team: what this update changed.
        var changed: [String] = []
        if photo != nil { changed.append("profile photo") }
        if trimmedName != expert.name { changed.append("name") }
        if spec != expert.specialty { changed.append("specialties") }
        if exp != expert.experienceYears { changed.append("experience") }
        if trimmedCity != expert.city { changed.append("city") }
        if trimmedBio != expert.bio { changed.append("about") }
        if chat != expert.chatRatePerMin || video != expert.videoRatePerMin { changed.append("fees") }
        sending = true
        error = nil
        let picked = photo
        let changes = changed
        Task {
            do {
                let encoded = await Task.detached { picked.map(ProfilePhotos.encode) }.value
                let db = Firestore.firestore()
                var fields: [String: Any] = [
                    "name": trimmedName, "specialty": spec, "experienceYears": exp, "city": trimmedCity,
                    "bio": trimmedBio, "chatRatePerMin": chat, "videoRatePerMin": video
                ]
                if let encoded = encoded { fields["photo"] = encoded }
                try await db.collection("experts").document(expert.uid).updateData(fields)
                var userFields: [String: Any] = ["name": trimmedName]
                if let encoded = encoded { userFields["photo"] = encoded }
                try await db.collection("users").document(expert.uid).updateData(userFields)
                try await onSaved(changes)
            } catch {
                self.error = "Couldn't send your update: \(error.localizedDescription)"
            }
            sending = false
        }
    }
}
