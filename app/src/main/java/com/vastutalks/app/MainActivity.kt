package com.vastutalks.app

import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import com.vastutalks.app.ui.navigation.CallDeepLink
import com.vastutalks.app.ui.navigation.VastuNavGraph
import com.vastutalks.app.ui.theme.VastuTalksTheme

class MainActivity : ComponentActivity() {

    companion object {
        const val EXTRA_DEEP_LINK_CHANNEL = "deep_link_channel"
        const val EXTRA_DEEP_LINK_PEER_NAME = "deep_link_peer_name"
        const val EXTRA_DEEP_LINK_CALL_TYPE = "deep_link_call_type"
        /** Set by a like/comment notification: open this post after Splash. */
        const val EXTRA_OPEN_POST_ID = "open_post_id"
        /** Set by a chat notification: open the chat with this person after Splash. */
        const val EXTRA_OPEN_CHAT_UID = "open_chat_uid"
        const val EXTRA_OPEN_CHAT_NAME = "open_chat_name"

        /** The app is on screen, so it shows its own "You're back online" instead of a notification. */
        @Volatile var isVisible = false
            private set
    }

    override fun onStart() {
        super.onStart()
        isVisible = true
    }

    override fun onStop() {
        isVisible = false
        super.onStop()
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        // Deliberately passing null here, not savedInstanceState: Compose
        // Navigation's back stack survives process death via saved-state
        // restoration, which was letting the app skip straight back to
        // whatever screen (e.g. Home) was last visible instead of always
        // showing Splash first. Discarding saved state forces every launch
        // — including a cold start after Android killed the background
        // process — to rebuild the NavHost from Routes.SPLASH.
        super.onCreate(null)
        enableEdgeToEdge()

        // Set when IncomingCallActivity has already accepted a call and
        // joined the Agora channel — this activity's job is just to land
        // straight on the in-call screen instead of Home.
        val channelName = intent.getStringExtra(EXTRA_DEEP_LINK_CHANNEL)
        val peerName = intent.getStringExtra(EXTRA_DEEP_LINK_PEER_NAME)
        val callType = intent.getStringExtra(EXTRA_DEEP_LINK_CALL_TYPE)
        val deepLink = if (channelName != null && peerName != null && callType != null) {
            CallDeepLink(channelName, peerName, callType)
        } else {
            null
        }

        setContent {
            VastuTalksTheme {
                // Results of Google Play top-ups, wherever the user is.
                androidx.compose.runtime.LaunchedEffect(Unit) {
                    com.vastutalks.app.data.billing.PlayBilling.messages.collect {
                        android.widget.Toast.makeText(this@MainActivity, it, android.widget.Toast.LENGTH_LONG).show()
                    }
                }
                androidx.compose.foundation.layout.Box {
                VastuNavGraph(
                    initialCallDeepLink = deepLink,
                    initialPostId = intent.getStringExtra(EXTRA_OPEN_POST_ID),
                    initialChat = intent.getStringExtra(EXTRA_OPEN_CHAT_UID)?.let { it to intent.getStringExtra(EXTRA_OPEN_CHAT_NAME).orEmpty() },
                    // vastutalks://update-application?r=<id>, from a Request info email.
                    initialUpdateRequest = intent.data
                        ?.takeIf { it.scheme == "vastutalks" && it.host == "update-application" }
                        ?.getQueryParameter("r")
                        ?.takeIf { it.matches(Regex("[A-Za-z0-9_-]{1,64}")) }
                )
                com.vastutalks.app.ui.components.BackOnlineNotice(
                    androidx.compose.ui.Modifier.align(androidx.compose.ui.Alignment.TopCenter)
                )
                }
            }
        }
    }
}
