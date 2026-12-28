package com.vastutalks.app.ui.components

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutVertically
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.CloudOff
import androidx.compose.material.icons.outlined.Wifi
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.State
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import com.vastutalks.app.data.ai.tr
import com.vastutalks.app.data.net.Connectivity
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.flow.first

/** True once the internet has been gone for a moment, so switching from Wi-Fi to mobile data doesn't count. */
@Composable
fun rememberIsOffline(): State<Boolean> = produceState(initialValue = !Connectivity.online.value) {
    Connectivity.online.collectLatest { online ->
        if (!online) delay(1_500)
        value = !online
    }
}

/** Under a chat's header while there's no internet. */
@Composable
fun OfflineStrip(offline: Boolean, text: String) {
    AnimatedVisibility(visible = offline) {
        Row(
            Modifier
                .fillMaxWidth()
                .background(Color(0xFFFFF4E5))
                .padding(horizontal = 17.5.dp, vertical = 8.dp)
                .semantics { liveRegion = LiveRegionMode.Polite },
            verticalAlignment = Alignment.CenterVertically
        ) {
            Icon(Icons.Outlined.CloudOff, contentDescription = null, tint = Color(0xFF92400E), modifier = Modifier.size(16.dp))
            Text(text, fontSize = 12.sp, color = Color(0xFF92400E), fontWeight = FontWeight.Medium, modifier = Modifier.padding(start = 8.dp))
        }
    }
}

/** "You're back online", shown over any screen for a few seconds when the internet returns. */
@Composable
fun BackOnlineNotice(modifier: Modifier = Modifier) {
    val offline by rememberIsOffline()
    val lifecycle = LocalLifecycleOwner.current.lifecycle
    var wasOffline by remember { mutableStateOf(false) }
    var visible by remember { mutableStateOf(false) }
    LaunchedEffect(offline) {
        if (offline) {
            wasOffline = true
            visible = false
        } else if (wasOffline) {
            // Came back while the app was in the background: say so when it's next opened.
            lifecycle.currentStateFlow.first { it.isAtLeast(Lifecycle.State.RESUMED) }
            wasOffline = false
            visible = true
            delay(3_500)
            visible = false
        }
    }
    AnimatedVisibility(
        visible = visible,
        enter = fadeIn() + slideInVertically { -it },
        exit = fadeOut() + slideOutVertically { -it },
        modifier = modifier.statusBarsPadding().padding(top = 8.dp)
    ) {
        Row(
            Modifier
                .padding(8.dp)
                .shadow(8.dp, RoundedCornerShape(999.dp))
                .clip(RoundedCornerShape(999.dp))
                .background(Color(0xFF047857))
                .padding(horizontal = 16.dp, vertical = 10.dp)
                .semantics { liveRegion = LiveRegionMode.Polite },
            verticalAlignment = Alignment.CenterVertically
        ) {
            Icon(Icons.Outlined.Wifi, contentDescription = null, tint = Color.White, modifier = Modifier.size(16.dp))
            Text(
                tr("You're back online", "आप फिर से ऑनलाइन हैं"),
                fontSize = 13.sp, color = Color.White, fontWeight = FontWeight.SemiBold,
                modifier = Modifier.padding(start = 8.dp)
            )
        }
    }
}
