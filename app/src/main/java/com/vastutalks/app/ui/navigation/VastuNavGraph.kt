package com.vastutalks.app.ui.navigation

import androidx.compose.ui.platform.LocalUriHandler
import com.vastutalks.app.util.AppLinks
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.ui.Modifier
import androidx.navigation.NavType
import androidx.navigation.compose.NavHost
import androidx.navigation.compose.composable
import androidx.navigation.compose.rememberNavController
import androidx.navigation.navArgument
import com.google.firebase.auth.FirebaseAuth
import com.vastutalks.app.data.model.CallHistoryEntry
import com.vastutalks.app.data.model.CallType
import com.vastutalks.app.data.repository.CallHistoryRepository
import com.vastutalks.app.data.repository.UserRepository
import com.vastutalks.app.data.repository.needsEmailVerification
import com.vastutalks.app.ui.screens.auth.CreateAccountScreen
import com.vastutalks.app.ui.screens.auth.SignInScreen
import com.vastutalks.app.ui.screens.call.AgentCallingScreen
import com.vastutalks.app.ui.screens.call.AgentInCallScreen
import com.vastutalks.app.ui.screens.call.LiveCallingScreen
import com.vastutalks.app.ui.screens.chat.AgentChatScreen
import com.vastutalks.app.ui.screens.scan.RoomScanScreen
import com.vastutalks.app.ui.screens.call.LiveInCallScreen
import com.vastutalks.app.ui.screens.home.HomeScreen
import com.vastutalks.app.ui.screens.profile.ProfileScreen
import com.vastutalks.app.ui.screens.splash.SplashScreen
import kotlinx.coroutines.launch
import kotlinx.coroutines.tasks.await
import java.net.URLDecoder

/** Set by MainActivity when launched right after IncomingCallActivity accepted+joined a call. */
data class CallDeepLink(val channelName: String, val peerName: String, val callType: String)

@Composable
fun VastuNavGraph(
    initialCallDeepLink: CallDeepLink? = null,
    initialPostId: String? = null,
    /** (uid, name) of the person whose chat to open, from a chat notification. */
    initialChat: Pair<String, String>? = null,
    /** An expert's info request id, from the "Update my application" email link. */
    initialUpdateRequest: String? = null
) {
    val navController = rememberNavController()

    // Holds duration/cost from the most recently ended call so the
    // summary screen can show a receipt. A small in-memory holder is
    // enough for this prototype; swap for a ViewModel-backed repository
    // when wiring real billing.
    // Lives as long as the NavHost itself (not tied to any one screen's
    // back-stack entry), so logging a finished call to Firestore isn't
    // cut short by that screen leaving composition right after this runs.
    val navScope = rememberCoroutineScope()
    val callHistoryRepository = remember { CallHistoryRepository() }
    val userRepository = remember { UserRepository() }
    val context = androidx.compose.ui.platform.LocalContext.current

    /** New accounts that haven't opened the email link yet go to Verify Email instead of Home. */
    fun homeOrVerify(): String =
        if (FirebaseAuth.getInstance().currentUser?.needsEmailVerification() == true) Routes.VERIFY_EMAIL else Routes.HOME

    fun signOut() {
        navScope.launch {
            // Experts show as offline straight away (no-op for normal users).
            userRepository.heartbeat(present = false)
            // Stop this account's pushes reaching the phone once it's signed out.
            userRepository.clearFcmToken()
            runCatching { com.google.firebase.messaging.FirebaseMessaging.getInstance().deleteToken().await() }
            com.vastutalks.app.notifications.PushTokens.forget(context)
            androidx.core.app.NotificationManagerCompat.from(context).cancelAll()
            FirebaseAuth.getInstance().signOut()
            navController.navigate(Routes.SIGN_IN) {
                popUpTo(0) { inclusive = true }
            }
        }
    }

    Box(modifier = Modifier.fillMaxSize()) {
        NavHost(navController = navController, startDestination = Routes.SPLASH) {

            composable(Routes.SPLASH) {
            SplashScreen(onFinished = {
                if (initialCallDeepLink != null) {
                    // Already accepted + joined via IncomingCallActivity — go straight to the call.
                    navController.navigate(
                        Routes.liveInCall(initialCallDeepLink.channelName, initialCallDeepLink.peerName, initialCallDeepLink.callType)
                    ) {
                        popUpTo(Routes.SPLASH) { inclusive = true }
                    }
                    return@SplashScreen
                }
                // Firebase persists sessions on-device, so a signed-in user
                // skips Sign In and lands straight on Home. A signed-out
                // user who hasn't seen onboarding yet sees it once first.
                val prefs = context.getSharedPreferences("vastu_prefs", android.content.Context.MODE_PRIVATE)
                val hasSeenOnboarding = prefs.getBoolean("has_seen_onboarding", false)
                val user = FirebaseAuth.getInstance().currentUser
                // A phone-only session is a sign-up that was never finished.
                if (user != null && user.email.isNullOrBlank()) FirebaseAuth.getInstance().signOut()
                val signedIn = user != null && !user.email.isNullOrBlank()
                val destination = when {
                    signedIn && user!!.needsEmailVerification() -> Routes.VERIFY_EMAIL
                    signedIn -> Routes.HOME
                    !hasSeenOnboarding -> Routes.ONBOARDING
                    else -> Routes.SIGN_IN
                }
                navController.navigate(destination) {
                    popUpTo(Routes.SPLASH) { inclusive = true }
                }
                // Opened from a like/comment notification: show that post (Back returns to Home).
                if (destination == Routes.HOME && initialPostId != null) {
                    navController.navigate(Routes.postDetail(initialPostId))
                }
                // Opened from a chat notification: show that chat.
                if (destination == Routes.HOME && initialChat != null) {
                    navController.navigate(Routes.conversation(initialChat.first, initialChat.second))
                }
                // "Update my application" email link: signed in or not, go to that screen (it signs in itself).
                if (initialUpdateRequest != null) {
                    navController.navigate(Routes.updateApplication(initialUpdateRequest))
                }
            })
        }

        composable(Routes.ONBOARDING) {
            com.vastutalks.app.ui.screens.onboarding.OnboardingScreen(onDone = {
                context.getSharedPreferences("vastu_prefs", android.content.Context.MODE_PRIVATE)
                    .edit()
                    .putBoolean("has_seen_onboarding", true)
                    .apply()
                navController.navigate(Routes.SIGN_IN) {
                    popUpTo(Routes.ONBOARDING) { inclusive = true }
                }
            })
        }

        composable(Routes.SIGN_IN) {
            SignInScreen(
                onSignInSuccess = {
                    navController.navigate(homeOrVerify()) {
                        popUpTo(Routes.SIGN_IN) { inclusive = true }
                    }
                },
                onNavigateToCreateAccount = { navController.navigate(Routes.createAccount()) },
                onForgotPassword = { navController.navigate(Routes.FORGOT_PASSWORD) },
                onExpertSignIn = { navController.navigate(Routes.EXPERT_SIGN_IN) }
            )
        }

        composable(Routes.EXPERT_SIGN_IN) {
            com.vastutalks.app.ui.screens.auth.ExpertSignInScreen(
                onSignedIn = {
                    navController.navigate(homeOrVerify()) {
                        popUpTo(0) { inclusive = true }
                    }
                },
                onUserSignIn = {
                    if (!navController.popBackStack(Routes.SIGN_IN, inclusive = false)) {
                        navController.navigate(Routes.SIGN_IN) { popUpTo(Routes.EXPERT_SIGN_IN) { inclusive = true } }
                    }
                },
                onApply = { navController.navigate(Routes.createAccount(expert = true)) },
                onForgotPassword = { navController.navigate(Routes.FORGOT_PASSWORD) }
            )
        }

        composable(Routes.VERIFY_EMAIL) {
            com.vastutalks.app.ui.screens.auth.VerifyEmailScreen(
                onVerified = {
                    navController.navigate(Routes.HOME) { popUpTo(0) { inclusive = true } }
                },
                onUseAnotherAccount = ::signOut
            )
        }

        composable(Routes.UPDATE_APPLICATION) { entry ->
            com.vastutalks.app.ui.screens.auth.UpdateApplicationScreen(
                requestId = entry.arguments?.getString("requestId").orEmpty(),
                onForgotPassword = { navController.navigate(Routes.FORGOT_PASSWORD) },
                onDone = {
                    // Pending applicants aren't kept signed in (same as after applying).
                    navController.navigate(Routes.EXPERT_SIGN_IN) { popUpTo(0) { inclusive = true } }
                }
            )
        }

        composable(Routes.FORGOT_PASSWORD) {
            com.vastutalks.app.ui.screens.auth.ForgotPasswordScreen(onBack = { navController.popBackStack() })
        }

        composable(
            route = Routes.CREATE_ACCOUNT,
            arguments = listOf(navArgument("expert") { type = NavType.BoolType; defaultValue = false })
        ) { backStackEntry ->
            val uriHandler = LocalUriHandler.current
            CreateAccountScreen(
                startAsExpert = backStackEntry.arguments?.getBoolean("expert") ?: false,
                onBack = { navController.popBackStack() },
                onAccountCreated = {
                    // Mobile and email are both verified by now (CreateAccountScreen).
                    navController.navigate(Routes.HOME) {
                        popUpTo(Routes.SIGN_IN) { inclusive = true }
                    }
                },
                onOpenTerms = { /* TODO: open terms screen / web view */ },
                onOpenPrivacyPolicy = { uriHandler.openUri(AppLinks.PRIVACY_POLICY) }
            )
        }

        composable(Routes.HOME) {
            HomeScreen(
                onNotificationsClick = { navController.navigate(Routes.NOTIFICATIONS) },
                onProfileClick = { navController.navigate(Routes.PROFILE) },
                onCallExpert = { expertId, expertName, callType ->
                    navController.navigate(Routes.liveCalling(expertId, expertName, callType.name))
                },
                onAcceptIncomingCall = { channelName, callType, peerName ->
                    navController.navigate(Routes.liveInCall(channelName, peerName, callType.name)) {
                        launchSingleTop = true
                    }
                },
                onExpertCardClick = { expertUid, expertName ->
                    navController.navigate(Routes.realExpertProfile(expertUid, expertName))
                },
                onCallAgent = { navController.navigate(Routes.agentCalling(video = false)) },
                onChatAgent = { navController.navigate(Routes.AGENT_CHAT) },
                onScanHome = { navController.navigate(Routes.ROOM_SCAN) },
                onCreatePost = { navController.navigate(Routes.CREATE_POST) },
                onOpenPost = { navController.navigate(Routes.postDetail(it)) },
                onChatExpert = { uid, name -> navController.navigate(Routes.conversation(uid, name)) },
                onOpenChats = { navController.navigate(Routes.CHATS) },
                onSignOut = ::signOut
            )
        }

        composable(
            route = Routes.CONVERSATION,
            arguments = listOf(
                navArgument("otherUid") { type = NavType.StringType },
                navArgument("otherName") { type = NavType.StringType }
            )
        ) {
            com.vastutalks.app.ui.screens.chat.ConversationScreen(
                onBack = { navController.popBackStack() },
                onCall = { uid, name ->
                    navController.navigate(Routes.liveCalling(uid, name, CallType.VIDEO.name))
                }
            )
        }

        composable(Routes.CHATS) {
            com.vastutalks.app.ui.screens.chat.ChatsListScreen(
                onBack = { navController.popBackStack() },
                onOpenChat = { uid, name -> navController.navigate(Routes.conversation(uid, name)) }
            )
        }

        composable(
            route = Routes.POST_DETAIL,
            arguments = listOf(navArgument("postId") { type = NavType.StringType })
        ) {
            com.vastutalks.app.ui.screens.post.PostDetailScreen(
                onBack = { navController.popBackStack() },
                onAuthorClick = { uid, name -> navController.navigate(Routes.realExpertProfile(uid, name)) }
            )
        }

        composable(Routes.NOTIFICATIONS) {
            com.vastutalks.app.ui.screens.post.NotificationsScreen(
                onBack = { navController.popBackStack() },
                onOpenPost = { navController.navigate(Routes.postDetail(it)) }
            )
        }

        composable(Routes.CREATE_POST) {
            com.vastutalks.app.ui.screens.home.CreatePostScreen(onDone = { navController.popBackStack() })
        }

        composable(Routes.AGENT_CHAT) {
            AgentChatScreen(
                onBack = { navController.popBackStack() },
                onScanRoom = { navController.navigate(Routes.ROOM_SCAN) },
                onOpenReport = { navController.navigate(Routes.roomReport(it)) }
            )
        }

        composable(
            route = Routes.ROOM_REPORT,
            arguments = listOf(navArgument("messageId") { type = NavType.IntType })
        ) { backStackEntry ->
            com.vastutalks.app.ui.screens.scan.RoomReportScreen(
                messageId = backStackEntry.arguments?.getInt("messageId") ?: -1,
                onClose = { navController.popBackStack() }
            )
        }

        composable(Routes.ROOM_SCAN) {
            RoomScanScreen(
                onClose = { navController.popBackStack() },
                onAskAgent = {
                    // Back to the chat if the scan was started from it, else open the chat in place of the scan.
                    if (!navController.popBackStack(Routes.AGENT_CHAT, inclusive = false)) {
                        navController.navigate(Routes.AGENT_CHAT) { popUpTo(Routes.ROOM_SCAN) { inclusive = true } }
                    }
                }
            )
        }

        composable(Routes.PROFILE) {
            ProfileScreen(
                onBack = { navController.popBackStack() },
                onSignOut = ::signOut,
                onOpenNotifications = { navController.navigate(Routes.NOTIFICATIONS) },
                onOpenAgentChat = { navController.navigate(Routes.AGENT_CHAT) },
                onOpenChat = { uid, name -> navController.navigate(Routes.conversation(uid, name)) },
                onOpenPost = { navController.navigate(Routes.postDetail(it)) }
            )
        }

        composable(
            route = Routes.REAL_EXPERT_PROFILE,
            arguments = listOf(
                navArgument("expertUid") { type = NavType.StringType },
                navArgument("expertName") { type = NavType.StringType }
            )
        ) { backStackEntry ->
            val expertUid = URLDecoder.decode(backStackEntry.arguments?.getString("expertUid") ?: "", "UTF-8")
            val expertName = URLDecoder.decode(backStackEntry.arguments?.getString("expertName") ?: "", "UTF-8")
            com.vastutalks.app.ui.screens.expert.RealExpertProfileScreen(
                expertUid = expertUid,
                expertName = expertName,
                onBack = { navController.popBackStack() },
                onCall = {
                    navController.navigate(Routes.liveCalling(expertUid, expertName, CallType.VIDEO.name))
                },
                onChat = { navController.navigate(Routes.conversation(expertUid, expertName)) }
            )
        }

        composable(
            route = Routes.AGENT_CALLING,
            arguments = listOf(navArgument("video") { type = NavType.BoolType })
        ) { backStackEntry ->
            val video = backStackEntry.arguments?.getBoolean("video") ?: false
            AgentCallingScreen(
                isVideo = video,
                onConnected = {
                    navController.navigate(Routes.agentInCall(video)) {
                        popUpTo(Routes.AGENT_CALLING) { inclusive = true }
                    }
                },
                onCancel = { navController.popBackStack() }
            )
        }

        composable(
            route = Routes.AGENT_IN_CALL,
            arguments = listOf(navArgument("video") { type = NavType.BoolType })
        ) { backStackEntry ->
            AgentInCallScreen(
                startWithVideo = backStackEntry.arguments?.getBoolean("video") ?: false,
                // Back to the chat with Anayra, where the conversation was saved.
                onEndCall = {
                    if (!navController.popBackStack(Routes.AGENT_CHAT, inclusive = false)) {
                        navController.navigate(Routes.AGENT_CHAT) { popUpTo(Routes.HOME) }
                    }
                }
            )
        }

        composable(
            route = Routes.LIVE_CALLING,
            arguments = listOf(
                navArgument("calleeUid") { type = NavType.StringType },
                navArgument("calleeName") { type = NavType.StringType },
                navArgument("callType") { type = NavType.StringType }
            )
        ) { backStackEntry ->
            val calleeUid = URLDecoder.decode(backStackEntry.arguments?.getString("calleeUid") ?: "", "UTF-8")
            val calleeName = URLDecoder.decode(backStackEntry.arguments?.getString("calleeName") ?: "", "UTF-8")
            val callType = CallType.valueOf(backStackEntry.arguments?.getString("callType") ?: CallType.AUDIO.name)
            // Calls to experts are paid: with no free minutes left today and less
            // than a minute's worth in the wallet, offer Add money before ringing.
            // Each expert sets their own price, so look them up first (null while loading).
            val wallet = com.vastutalks.app.data.billing.Wallet
            val calleeExpert by androidx.compose.runtime.produceState<Result<com.vastutalks.app.data.model.ExpertProfile?>?>(null, calleeUid) {
                value = com.vastutalks.app.data.repository.UserRepository().getExpert(calleeUid)
            }
            val callRate = calleeExpert?.getOrNull()?.callRate
            var placeCall by androidx.compose.runtime.saveable.rememberSaveable { androidx.compose.runtime.mutableStateOf(false) }
            // Not an expert (or the lookup failed: the server still checks the balance) → just call.
            if (calleeExpert != null && (callRate == null || wallet.balance >= callRate)) placeCall = true
            if (!placeCall) {
                Box(Modifier.fillMaxSize().background(androidx.compose.ui.graphics.Color.White))
                if (callRate != null) {
                    com.vastutalks.app.ui.components.AddMoneySheet(
                        onDismiss = { navController.popBackStack() },
                        message = "Calls with $calleeName are ₹$callRate/min — add money to call."
                    )
                }
                return@composable
            }
            LiveCallingScreen(
                calleeUid = calleeUid,
                calleeName = calleeName,
                callType = callType,
                onConnected = { channelName, peerName ->
                    navController.navigate(Routes.liveInCall(channelName, peerName, callType.name)) {
                        popUpTo(Routes.LIVE_CALLING) { inclusive = true }
                    }
                },
                onCancel = { navController.popBackStack() }
            )
        }

        composable(
            route = Routes.LIVE_IN_CALL,
            arguments = listOf(
                navArgument("channelName") { type = NavType.StringType },
                navArgument("peerName") { type = NavType.StringType },
                navArgument("callType") { type = NavType.StringType }
            )
        ) { backStackEntry ->
            val channelName = URLDecoder.decode(backStackEntry.arguments?.getString("channelName") ?: "", "UTF-8")
            val peerName = URLDecoder.decode(backStackEntry.arguments?.getString("peerName") ?: "", "UTF-8")
            val callType = CallType.valueOf(backStackEntry.arguments?.getString("callType") ?: CallType.AUDIO.name)
            LiveInCallScreen(
                channelName = channelName,
                peerName = peerName,
                callType = callType,
                onEndCall = { durationSeconds, startTimeMillis, cost ->
                    // channelName is "expert-<expertUid>" (see CallSignalingRepository),
                    // so this recovers the expert's uid without needing another nav param.
                    val otherPartyId = channelName.removePrefix("expert-")
                    val myUid = FirebaseAuth.getInstance().currentUser?.uid
                    navScope.launch {
                        callHistoryRepository.logCall(
                            CallHistoryEntry(
                                expertId = otherPartyId,
                                expertName = peerName,
                                callType = callType.name,
                                startTimeMillis = startTimeMillis,
                                durationSeconds = durationSeconds,
                                cost = cost, // what this device paid (the client); 0 on the expert's side
                                channelName = channelName
                            )
                        )
                        // Only bump the counter from the expert's own device (i.e. when
                        // this device's uid IS the expert whose channel this was) — the
                        // caller's device also runs this handler, and we don't want to
                        // double-count one call as two consultations.
                        if (myUid != null && myUid == otherPartyId) {
                            userRepository.incrementConsultationCount(otherPartyId)
                        }
                    }
                    navController.navigate(Routes.HOME) {
                        popUpTo(Routes.HOME) { inclusive = true }
                    }
                }
            )
        }

    }
    // Rate a finished session with an expert, over whichever screen comes next.
    com.vastutalks.app.ui.components.SessionRatingHost()
    com.vastutalks.app.ui.components.ExpertSummaryHost()
    }
}
