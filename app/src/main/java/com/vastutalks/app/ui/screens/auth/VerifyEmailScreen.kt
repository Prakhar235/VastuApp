package com.vastutalks.app.ui.screens.auth

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.outlined.MarkEmailUnread
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.repeatOnLifecycle
import androidx.lifecycle.viewmodel.compose.viewModel
import com.google.firebase.auth.FirebaseAuth
import com.vastutalks.app.ui.components.CompassMark
import com.vastutalks.app.ui.components.DarkScreenStatusBar
import com.vastutalks.app.ui.components.GradientButton
import com.vastutalks.app.ui.components.NightHero
import com.vastutalks.app.ui.theme.TextBody
import com.vastutalks.app.ui.theme.TextPrimary
import com.vastutalks.app.ui.theme.TextSecondary
import com.vastutalks.app.ui.theme.VastuPrimary
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/**
 * Shown after sign-up (users and experts) until the emailed link is opened.
 * Checks on its own every few seconds while on screen, so coming back from
 * the mail app is enough; "I've verified" checks straight away.
 */
@Composable
fun VerifyEmailScreen(
    onVerified: () -> Unit,
    onUseAnotherAccount: () -> Unit,
    authViewModel: AuthViewModel = viewModel()
) {
    val email = remember { FirebaseAuth.getInstance().currentUser?.email.orEmpty() }
    var checking by remember { mutableStateOf(false) }
    var note by remember { mutableStateOf<String?>(null) }
    val scope = rememberCoroutineScope()
    val lifecycle = LocalLifecycleOwner.current.lifecycle

    LaunchedEffect(Unit) {
        lifecycle.repeatOnLifecycle(Lifecycle.State.RESUMED) {
            while (true) {
                if (authViewModel.refreshEmailVerified()) {
                    onVerified()
                    return@repeatOnLifecycle
                }
                delay(4_000)
            }
        }
    }

    DarkScreenStatusBar()
    Column(
        Modifier
            .fillMaxSize()
            .background(Color.White)
            .verticalScroll(rememberScrollState())
    ) {
        NightHero(Modifier.fillMaxWidth()) {
            Column(Modifier.statusBarsPadding().padding(start = 22.dp, end = 22.dp, top = 20.dp, bottom = 42.dp)) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    CompassMark(15.dp)
                    Text("Vastu Talks", color = Color.White, fontSize = 12.5.sp, fontWeight = FontWeight.SemiBold, modifier = Modifier.padding(start = 7.dp))
                }
                Text("Verify your email", color = Color.White, fontSize = 24.sp, fontWeight = FontWeight.Bold, modifier = Modifier.padding(top = 22.dp, bottom = 6.dp))
                Text("One last step to secure your account.", color = Color.White.copy(alpha = 0.75f), fontSize = 12.5.sp)
            }
        }

        Column(
            Modifier
                .offset(y = (-20).dp)
                .clip(RoundedCornerShape(topStart = 24.dp, topEnd = 24.dp))
                .background(Color.White)
                .navigationBarsPadding()
                .padding(start = 22.dp, end = 22.dp, top = 28.dp, bottom = 16.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(16.dp)
        ) {
            Box(Modifier.size(68.dp).clip(CircleShape).background(Color(0xFFF3F0FF)), contentAlignment = Alignment.Center) {
                Icon(Icons.Outlined.MarkEmailUnread, null, tint = VastuPrimary, modifier = Modifier.size(30.dp))
            }
            Text(
                "We sent a verification link to",
                fontSize = 13.sp, color = TextBody, textAlign = TextAlign.Center
            )
            Text(email, fontSize = 14.sp, fontWeight = FontWeight.SemiBold, color = TextPrimary, textAlign = TextAlign.Center, modifier = Modifier.offset(y = (-10).dp))
            Row(
                Modifier
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(12.dp))
                    .background(Color(0xFFF0FDF4))
                    .padding(horizontal = 12.dp, vertical = 9.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                Icon(Icons.Filled.Check, null, tint = Color(0xFF16A34A), modifier = Modifier.size(14.dp))
                Text(" Mobile number verified", fontSize = 11.5.sp, fontWeight = FontWeight.SemiBold, color = Color(0xFF166534))
            }
            Text(
                "Open the link in that email, then come back here. Can't find it? Check your spam folder.",
                fontSize = 12.sp, lineHeight = 18.sp, color = TextSecondary, textAlign = TextAlign.Center
            )
            note?.let { Text(it, fontSize = 12.sp, color = VastuPrimary, textAlign = TextAlign.Center) }
            GradientButton(
                text = "I've verified my email",
                isLoading = checking,
                onClick = {
                    checking = true
                    note = null
                    scope.launch {
                        val ok = authViewModel.refreshEmailVerified()
                        checking = false
                        if (ok) onVerified() else note = "Not verified yet. Open the link in the email first."
                    }
                }
            )
            Row(horizontalArrangement = Arrangement.spacedBy(18.dp)) {
                Text(
                    "Resend link",
                    color = VastuPrimary, fontSize = 12.5.sp, fontWeight = FontWeight.SemiBold,
                    modifier = Modifier.clickable { authViewModel.resendEmailVerification { note = it } }
                )
                Text(
                    "Use another account",
                    color = TextSecondary, fontSize = 12.5.sp, fontWeight = FontWeight.Medium,
                    modifier = Modifier.clickable(onClick = onUseAnotherAccount)
                )
            }
        }
    }
}
