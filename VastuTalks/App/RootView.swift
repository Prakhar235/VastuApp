import FirebaseAuth
import SwiftUI

struct RootView: View {
    @ObservedObject private var router = AppRouter.shared
    /// Results of App Store top-ups, shown wherever the user is.
    @ObservedObject private var billing = AppStoreBilling.shared

    var body: some View {
        if !FirebaseSetup.isConfigured {
            FirebaseSetupNeededView()
        } else {
            NavigationStack(path: $router.path) {
                rootScreen
                    .hiddenNavigationBar()
                    .navigationDestination(for: Route.self) { route in
                        destination(route).hiddenNavigationBar()
                    }
            }
            // Rate a finished session with an expert, over whichever screen comes next.
            .overlay { SessionSheetsHost() }
            .toast($billing.message)
            .overlay(alignment: .top) { BackOnlineNotice() }
            .fullScreenCover(item: $router.incomingCall) { call in
                IncomingCallView(call: call)
            }
        }
    }

    @ViewBuilder private var rootScreen: some View {
        switch router.root {
        case .splash:
            SplashView { router.finishSplash() }
        case .onboarding:
            OnboardingView { router.finishOnboarding() }
        case .signIn:
            SignInView(
                onSignInSuccess: { router.goHomeOrVerify() },
                onCreateAccount: { router.push(.createAccount(expert: false)) },
                onForgotPassword: { router.push(.forgotPassword) },
                onExpertSignIn: { router.push(.expertSignIn) }
            )
        case .verifyEmail:
            VerifyEmailView(onVerified: { router.setRoot(.home) }, onUseAnotherAccount: { router.signOut() })
        case .home:
            HomeView()
        }
    }

    @ViewBuilder private func destination(_ route: Route) -> some View {
        switch route {
        case .createAccount(let expert):
            // Mobile and email are both verified by the time it's done.
            CreateAccountView(startAsExpert: expert, onBack: { router.pop() }, onAccountCreated: { router.setRoot(.home) })
        case .expertSignIn:
            ExpertSignInView(
                onSignedIn: { router.goHomeOrVerify() },
                onUserSignIn: { router.pop() },
                onApply: { router.push(.createAccount(expert: true)) },
                onForgotPassword: { router.push(.forgotPassword) }
            )
        case .forgotPassword:
            ForgotPasswordView(onBack: { router.pop() })
        case .updateApplication(let requestId):
            UpdateApplicationView(requestId: requestId,
                                  onForgotPassword: { router.push(.forgotPassword) },
                                  onDone: { router.finishUpdateApplication() })
        case .profile:
            ProfileView(onBack: { router.pop() }, onSignOut: { router.signOut() },
                        onOpenNotifications: { router.push(.notifications) })
        case .expertProfile(let uid, let name):
            RealExpertProfileView(
                expertUid: uid,
                expertName: name,
                onBack: { router.pop() },
                onCall: { router.push(.liveCalling(calleeUid: uid, calleeName: name, callType: .video)) },
                onChat: { router.push(.conversation(otherUid: uid, otherName: name)) }
            )
        case .liveCalling(let calleeUid, let calleeName, let callType):
            AffordCallGate(calleeUid: calleeUid, calleeName: calleeName) {
                LiveCallingView(
                    calleeUid: calleeUid,
                    calleeName: calleeName,
                    callType: callType,
                    onConnected: { channelName, peerName in
                        router.replaceTop(with: .liveInCall(channelName: channelName, peerName: peerName, callType: callType))
                    },
                    onCancel: { router.pop() }
                )
            }
        case .liveInCall(let channelName, let peerName, let callType):
            LiveInCallView(channelName: channelName, peerName: peerName, callType: callType) { duration, startMillis, cost in
                CallLog.record(channelName: channelName, peerName: peerName, callType: callType,
                               durationSeconds: duration, startTimeMillis: startMillis, cost: cost)
                router.popToRoot()
            }
        case .agentCalling(let video):
            AgentCallingView(
                isVideo: video,
                onConnected: { router.replaceTop(with: .agentInCall(video: video)) },
                onCancel: { router.pop() }
            )
        case .agentInCall(let video):
            AgentInCallView(startWithVideo: video, onEndCall: { router.popToRoot() })
        case .agentChat:
            AgentChatView(
                onBack: { router.pop() },
                onScanRoom: { router.push(.roomScan) },
                onOpenReport: { router.push(.roomReport(messageId: $0)) },
                onAskExpert: { router.popToRoot() }
            )
        case .roomScan:
            NewRoomScanView(
                onClose: { router.pop() },
                onAskAgent: {
                    // Back to the chat if the scan was started from it, else open the chat in place of the scan.
                    if !router.popBack(to: .agentChat) { router.replaceTop(with: .agentChat) }
                }
            )
        case .roomReport(let messageId):
            RoomReportView(messageId: messageId, onClose: { router.pop() })
        case .conversation(let otherUid, let otherName):
            ConversationView(
                otherUid: otherUid,
                otherName: otherName,
                onBack: { router.pop() },
                onCall: { uid, name in router.push(.liveCalling(calleeUid: uid, calleeName: name, callType: .audio)) }
            )
        case .chats:
            ChatsListView(
                onBack: { router.pop() },
                onOpenChat: { uid, name in router.push(.conversation(otherUid: uid, otherName: name)) }
            )
        case .postDetail(let postId):
            PostDetailView(
                postId: postId,
                onBack: { router.pop() },
                onAuthorTap: { uid, name in router.push(.expertProfile(uid: uid, name: name)) }
            )
        case .notifications:
            NotificationsView(onBack: { router.pop() }, onOpenPost: { router.push(.postDetail(postId: $0)) },
                              onOpenExpert: { router.push(.expertProfile(uid: $0, name: $1)) })
        case .createPost:
            CreatePostView(onDone: { router.pop() })
        }
    }
}

/// Logs a finished call. Runs in a detached task so navigating away doesn't cut it short.
enum CallLog {
    static func record(channelName: String, peerName: String, callType: CallType, durationSeconds: Int, startTimeMillis: Int64, cost: Int) {
        // channelName is "expert-<expertUid>", which recovers the expert's uid.
        let otherPartyId = channelName.hasPrefix("expert-") ? String(channelName.dropFirst("expert-".count)) : channelName
        let myUid = Auth.auth().currentUser?.uid
        Task.detached {
            try? await CallHistoryRepository().logCall(CallHistoryEntry(
                expertId: otherPartyId, expertName: peerName, callType: callType.rawValue,
                startTimeMillis: startTimeMillis, durationSeconds: durationSeconds,
                cost: cost, // what this device paid (the client); 0 on the expert's side
                channelName: channelName
            ))
            // Only count the consultation from the expert's own device, so one call isn't counted twice.
            if let myUid = myUid, myUid == otherPartyId {
                try? await UserRepository().incrementConsultationCount(expertUid: otherPartyId)
            }
        }
    }
}

/// Shown instead of crashing when GoogleService-Info.plist hasn't been added yet.
/// Calls to experts are paid: with less than a minute's worth in the wallet,
/// offer Add money before ringing. Calls to non-experts go straight through.
private struct AffordCallGate<Content: View>: View {
    let calleeUid: String
    let calleeName: String
    @ViewBuilder let content: () -> Content

    @ObservedObject private var wallet = Wallet.shared
    @State private var placeCall = false
    /// Each expert sets their own price, so look them up first.
    @State private var looked = false
    /// The expert's video price; nil if not an expert (or the lookup failed: the server still checks the balance).
    @State private var callRate: Int?

    var body: some View {
        Group {
            if placeCall || (looked && (callRate.map { wallet.balance >= $0 } ?? true)) {
                content().onAppear { placeCall = true }
            } else {
                Color.white.ignoresSafeArea()
                    .overlay {
                        if let rate = callRate {
                            AddMoneySheet(onDismiss: { if !placeCall { AppRouter.shared.pop() } },
                                          message: "Calls with \(calleeName) are ₹\(rate)/min — add money to call.")
                        }
                    }
                    .task {
                        let expert = try? await UserRepository().getExpert(calleeUid)
                        callRate = expert?.callRate
                        looked = true
                    }
            }
        }
    }
}

/// The rating sheet (caller) and "Session complete" sheet (expert) after a paid call.
private struct SessionSheetsHost: View {
    @ObservedObject private var sheets = SessionSheets.shared

    var body: some View {
        if let request = sheets.rating {
            SessionRatingSheet(request: request) { sheets.rating = nil }.id(request.sessionId)
        } else if let request = sheets.expertSummary {
            ExpertSummarySheet(request: request) { sheets.expertSummary = nil }.id(request.callId)
        }
    }
}

private struct FirebaseSetupNeededView: View {
    var body: some View {
        ZStack {
            Gradients.auth.ignoresSafeArea()
            VStack(spacing: 14) {
                Image(systemName: "sparkles").font(.system(size: 44, weight: .bold)).foregroundColor(.white)
                Text("Firebase isn't set up yet").font(.vt(22)).foregroundColor(.white)
                Text("Add GoogleService-Info.plist for the iOS app (bundle ID com.vastucompany.vastutalks) to the VastuTalks folder and rebuild. See README.md.")
                    .font(.vt(14, .medium))
                    .foregroundColor(.white.opacity(0.85))
                    .multilineTextAlignment(.center)
            }
            .padding(32)
        }
    }
}
