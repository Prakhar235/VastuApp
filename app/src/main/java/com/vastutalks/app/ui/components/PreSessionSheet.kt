package com.vastutalks.app.ui.components

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.Verified
import androidx.compose.material.icons.outlined.ErrorOutline
import androidx.compose.material.icons.outlined.Replay
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.vastutalks.app.data.billing.PlayBilling
import com.vastutalks.app.data.billing.Wallet
import com.vastutalks.app.data.model.ExpertProfile
import com.vastutalks.app.data.repository.NotifyWhenOnline
import com.vastutalks.app.ui.theme.TextPrimary
import com.vastutalks.app.ui.theme.VastuPrimary
import kotlinx.coroutines.launch

private const val REFUND_LINE = "Not satisfied with your first paid session? Tell us within 24 hours for a full refund."

/**
 * The design's sheet before a session with an expert. Offline: when
 * they're usually back, Notify me, and See who's online now. Online: rate,
 * free minutes (none — only Anayra has them), balance and how long that
 * lasts, a low-balance warning under 10 minutes, "Share my Anayra report",
 * the refund promise, and Start. [onStart] gets whether to share.
 */
@Composable
fun PreSessionSheet(
    expert: ExpertProfile,
    now: Long,
    video: Boolean,
    onDismiss: () -> Unit,
    onStart: (share: Boolean) -> Unit,
    onSeeOnline: () -> Unit,
    onToast: (String) -> Unit
) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val first = expert.name.removePrefix("Dr. ").substringBefore(' ')
    val online = expert.isPresentAt(now)
    val perMin = (if (video) expert.callRate else expert.chatRate).coerceAtLeast(1)
    val mins = Wallet.balance / perMin
    val low = mins < 10
    var share by remember { mutableStateOf(true) }
    var buying by remember { mutableStateOf(false) }

    DesignSheet(onDismiss = onDismiss) {
        Column(verticalArrangement = Arrangement.spacedBy(14.dp), modifier = Modifier.padding(bottom = 16.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                ProfileAvatar(expert.photo, expert.name, size = 52.dp)
                Column(Modifier.padding(start = 12.dp)) {
                    Text(
                        if (!online) "$first is offline" else if (video) "Start a video call" else "Start a chat",
                        fontSize = 17.sp, fontWeight = FontWeight.Bold, color = TextPrimary
                    )
                    Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.padding(top = 2.dp)) {
                        Text("${expert.name} ", fontSize = 12.5.sp, color = Color(0xFF5B6475))
                        Icon(Icons.Filled.Verified, null, tint = VastuPrimary, modifier = Modifier.size(13.dp))
                        Text(" Verified", fontSize = 12.5.sp, color = Color(0xFF5B6475))
                    }
                }
            }

            if (!online) {
                val back = expert.backLabel(now)?.removePrefix("back ")
                Text(
                    "$first is offline right now" + (if (back != null && back != "soon") " and is usually back by $back" else "") +
                        ". We’ll notify you the moment they’re online. You won’t be charged until a session starts.",
                    fontSize = 13.sp, color = Color(0xFF334155), lineHeight = 20.sp,
                    modifier = Modifier.fillMaxWidth().clip(RoundedCornerShape(14.dp)).background(Color(0xFFF7F7FB)).padding(14.dp)
                )
                val notified = expert.uid in NotifyWhenOnline.experts
                SheetButton(if (notified) "You’ll be notified ✓" else "Notify me when online", filled = true) {
                    if (!notified) NotifyWhenOnline.toggle(expert.uid)
                    onToast("We’ll notify you when $first is online")
                    onDismiss()
                }
                SheetButton("See who’s online now", filled = false) { onDismiss(); onSeeOnline() }
            } else {
                val rows = listOf(
                    "Rate" to "₹$perMin/min (₹${"%,d".format(perMin * 60)}/hr)",
                    "Free minutes" to "None (Anayra has ${Wallet.freeSecondsPerDay / 60} free)",
                    "Wallet balance" to "₹" + java.text.NumberFormat.getIntegerInstance(java.util.Locale("en", "IN")).format(Wallet.balance),
                    "You can talk for" to if (mins >= 60) "about ${mins / 60} hr ${mins % 60} min" else "about $mins min"
                )
                Column(
                    Modifier.fillMaxWidth().clip(RoundedCornerShape(16.dp)).border(1.dp, Color(0xFFECECF3), RoundedCornerShape(16.dp)).padding(horizontal = 14.dp, vertical = 2.dp)
                ) {
                    rows.forEachIndexed { i, (k, v) ->
                        Row(Modifier.fillMaxWidth().padding(vertical = 11.dp)) {
                            Text(k, fontSize = 13.5.sp, color = Color(0xFF5B6475), modifier = Modifier.weight(1f))
                            Text(v, fontSize = 13.5.sp, fontWeight = FontWeight.Bold, color = TextPrimary, textAlign = TextAlign.End)
                        }
                        if (i < rows.size - 1) Box(Modifier.fillMaxWidth().height(1.dp).background(Color(0xFFF1F1F5)))
                    }
                }
                if (low) {
                    Row(Modifier.fillMaxWidth().clip(RoundedCornerShape(14.dp)).background(Color(0xFFFEF2F2)).padding(12.dp)) {
                        Icon(Icons.Outlined.ErrorOutline, null, tint = Color(0xFF7F1D1D), modifier = Modifier.size(18.dp))
                        Text(
                            "Low balance: about $mins min at this rate. Add money now so your session doesn’t drop midway.",
                            fontSize = 13.sp, fontWeight = FontWeight.Medium, color = Color(0xFF7F1D1D), lineHeight = 19.sp,
                            modifier = Modifier.padding(start = 10.dp)
                        )
                    }
                }
                Row(
                    Modifier.fillMaxWidth().clip(RoundedCornerShape(14.dp)).background(Color(0xFFF7F7FB)).clickable { share = !share }.padding(12.dp)
                ) {
                    Box(
                        Modifier
                            .padding(top = 1.dp)
                            .size(22.dp)
                            .clip(RoundedCornerShape(7.dp))
                            .background(if (share) VastuPrimary else Color.White)
                            .border(2.dp, VastuPrimary, RoundedCornerShape(7.dp)),
                        contentAlignment = Alignment.Center
                    ) {
                        if (share) Icon(Icons.Filled.Check, null, tint = Color.White, modifier = Modifier.size(14.dp))
                    }
                    Column(Modifier.padding(start = 12.dp)) {
                        Text("Share my Anayra report and home scan", fontSize = 13.5.sp, fontWeight = FontWeight.SemiBold, color = TextPrimary)
                        Text("So you don’t repeat yourself or pay for set-up time.", fontSize = 12.sp, color = Color(0xFF5B6475), modifier = Modifier.padding(top = 2.dp))
                    }
                }
                Row {
                    Icon(Icons.Outlined.Replay, null, tint = Color(0xFF334155), modifier = Modifier.size(16.dp))
                    Text(REFUND_LINE, fontSize = 12.5.sp, color = Color(0xFF334155), lineHeight = 19.sp, modifier = Modifier.padding(start = 8.dp))
                }
                if (low) {
                    SheetButton("Add ₹500 with UPI", filled = true, busy = buying || PlayBilling.confirming) {
                        val activity = context.findActivityOrNull() ?: return@SheetButton
                        buying = true
                        scope.launch {
                            PlayBilling.buy(activity, 500)?.let(onToast)
                            buying = false
                        }
                    }
                    SheetButton("Start anyway", filled = false) { onStart(share) }
                } else {
                    SheetButton((if (video) "Start video call" else "Start chat") + " · ₹$perMin/min", filled = true) { onStart(share) }
                }
            }
        }
    }
}

@Composable
private fun SheetButton(label: String, filled: Boolean, busy: Boolean = false, onClick: () -> Unit) {
    Box(
        Modifier
            .fillMaxWidth()
            .height(50.dp)
            .clip(RoundedCornerShape(14.dp))
            .then(if (filled) Modifier.background(VastuPrimary) else Modifier.background(Color.White).border(1.5.dp, VastuPrimary, RoundedCornerShape(14.dp)))
            .clickable(enabled = !busy, onClick = onClick),
        contentAlignment = Alignment.Center
    ) {
        if (busy) CircularProgressIndicator(color = if (filled) Color.White else VastuPrimary, strokeWidth = 2.dp, modifier = Modifier.size(18.dp))
        else Text(label, fontSize = 14.sp, fontWeight = FontWeight.SemiBold, color = if (filled) Color.White else Color(0xFF5B4BD6))
    }
}

private tailrec fun android.content.Context.findActivityOrNull(): android.app.Activity? = when (this) {
    is android.app.Activity -> this
    is android.content.ContextWrapper -> baseContext.findActivityOrNull()
    else -> null
}
