import FirebaseAuth
import FirebaseMessaging
import SwiftUI
import UserNotifications

enum RootScreen {
    case splash, onboarding, signIn, home
    /// New accounts confirm their email here before Home.
    case verifyEmail
}

/// Screens pushed on top of the root, mirroring the Android nav graph's routes.
enum Route: Hashable {
    /// `expert`: opened from the Partner app's "Apply", starting on the Vastu Expert role.
    case createAccount(expert: Bool)
    /// The Partner app's sign-in for Vastu experts.
    case expertSignIn
    case forgotPassword
    case profile
    case expertProfile(uid: String, name: String)
    case liveCalling(calleeUid: String, calleeName: String, callType: CallType)
    case liveInCall(channelName: String, peerName: String, callType: CallType)
    /// `video`: start with the camera on; switchable during the call either way.
    case agentCalling(video: Bool)
    case agentInCall(video: Bool)
    /// Text chat with Ananya (same agent, no voice).
    case agentChat
    /// Guided room scan: a photo of each wall, then Ananya's read of the room.
    case roomScan
    /// A room report saved in the chat with Ananya, opened from its message.
    case roomReport(messageId: Int)
    /// One-to-one chat with a user or expert, and the list of all chats.
    case conversation(otherUid: String, otherName: String)
    case chats
    case postDetail(postId: String)
    case notifications
    /// Vastu experts write a post for the users' Posts tab.
    case createPost
    /// An expert updating their application after a Request info email.
    case updateApplication(requestId: String)
}

final class AppRouter: ObservableObject {
    static let shared = AppRouter()

    @Published var root: RootScreen = .splash
    @Published var path: [Route] = []
    /// Set when the user taps an incoming-call notification.
    @Published var incomingCall: IncomingCallPush?
    /// Opened from a chat or like/comment notification before Home was up; shown after Splash.
    var pendingRoute: Route?
    /// An "Update my application" link opened before Splash finished; shown signed in or not.
    private var pendingUpdateRequest: String?

    /// vastutalks://update-application?r=<id>, from a Request info email (via hosting/update.html).
    /// Signed in or not, go to that screen: it signs in itself.
    func open(url: URL) {
        guard url.scheme == "vastutalks", url.host == "update-application",
              let id = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "r" })?.value,
              id.range(of: "^[A-Za-z0-9_-]{1,64}$", options: .regularExpression) != nil else { return }
        if root == .splash { pendingUpdateRequest = id } else { push(.updateApplication(requestId: id)) }
    }

    /// Leaving Update your application: Home if still signed in (approved experts), else the Partner sign-in.
    func finishUpdateApplication() {
        if Auth.auth().currentUser != nil { setRoot(.home) } else { setRoot(.signIn, path: [.expertSignIn]) }
    }

    func setRoot(_ screen: RootScreen, path newPath: [Route] = []) {
        path = newPath
        root = screen
    }

    func push(_ route: Route) { path.append(route) }

    func pop() {
        if !path.isEmpty { path.removeLast() }
    }

    /// Replaces the top screen (Android's popUpTo(current) { inclusive = true }).
    func replaceTop(with route: Route) {
        if !path.isEmpty { path.removeLast() }
        path.append(route)
    }

    func popToRoot() { path = [] }

    /// Back to `route` if it's further down the stack; false if it isn't there.
    func popBack(to route: Route) -> Bool {
        guard let index = path.lastIndex(of: route) else { return false }
        path.removeSubrange((index + 1)...)
        return true
    }

    /// Opens a screen from a notification: straight away when signed in and
    /// past Splash, otherwise once Splash lands on Home.
    func open(fromNotification route: Route) {
        if root == .home {
            push(route)
        } else {
            pendingRoute = route
        }
    }

    /// Where Splash goes: a signed-in user lands on Home, a signed-out
    /// user who hasn't seen onboarding sees it once first.
    func finishSplash() {
        // A phone-only session is a sign-up that was never finished.
        if let user = Auth.auth().currentUser, (user.email ?? "").isEmpty { try? Auth.auth().signOut() }
        if let user = Auth.auth().currentUser {
            if user.needsEmailVerification {
                setRoot(.verifyEmail)
            } else {
                setRoot(.home, path: pendingRoute.map { [$0] } ?? [])
            }
            pendingRoute = nil
        } else if !UserDefaults.standard.bool(forKey: "has_seen_onboarding") {
            setRoot(.onboarding)
        } else {
            setRoot(.signIn)
        }
        if let id = pendingUpdateRequest {
            pendingUpdateRequest = nil
            if root == .onboarding { setRoot(.signIn) }
            push(.updateApplication(requestId: id))
        }
    }

    /// Signed in: Home, or Verify Email for new accounts that haven't opened the link yet.
    func goHomeOrVerify() {
        setRoot(Auth.auth().currentUser?.needsEmailVerification == true ? .verifyEmail : .home)
    }

    func finishOnboarding() {
        UserDefaults.standard.set(true, forKey: "has_seen_onboarding")
        setRoot(.signIn)
    }

    func signOut() {
        Task { @MainActor in
            // Experts show as offline straight away (fails harmlessly for normal users).
            try? await UserRepository().heartbeat(present: false)
            // Stop this account's pushes reaching the phone once it's signed out.
            await UserRepository().clearFcmToken()
            try? await Messaging.messaging().deleteToken()
            PushTokens.forget()
            let center = UNUserNotificationCenter.current()
            center.removeAllDeliveredNotifications()
            center.removeAllPendingNotificationRequests()
            AuthRepository().signOut()
            setRoot(.signIn)
        }
    }
}
