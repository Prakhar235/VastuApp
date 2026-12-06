package com.vastutalks.app.ui.components

import androidx.compose.foundation.verticalScroll
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Star
import androidx.compose.material.icons.outlined.ErrorOutline
import androidx.compose.material.icons.outlined.StarOutline
import androidx.compose.material.icons.outlined.WarningAmber
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Dialog
import com.google.firebase.firestore.FirebaseFirestore
import com.google.firebase.functions.FirebaseFunctions
import com.vastutalks.app.ui.theme.TextPrimary
import com.vastutalks.app.ui.theme.VastuIndigo
import com.vastutalks.app.ui.theme.VastuPrimary
import kotlinx.coroutines.launch
import kotlinx.coroutines.tasks.await

/** "mm:ss" or "h:mm:ss". */
fun sessionDuration(seconds: Int): String =
    if (seconds >= 3600) "%d:%02d:%02d".format(seconds / 3600, seconds / 60 % 60, seconds % 60)
    else "%02d:%02d".format(seconds / 60, seconds % 60)

/** The design's orange "Low Balance Warning" card, floated near the top of a session. */
@Composable
fun LowBalanceBanner(text: String, onAddCredits: () -> Unit, onDismiss: () -> Unit, modifier: Modifier = Modifier) {
    Row(
        modifier
            .fillMaxWidth()
            .padding(horizontal = 17.5.dp)
            .shadow(20.dp, RoundedCornerShape(14.dp))
            .clip(RoundedCornerShape(14.dp))
            .background(Brush.horizontalGradient(listOf(Color(0xFFF97316), Color(0xFFEF4444))))
            .border(2.dp, Color.White, RoundedCornerShape(14.dp))
            .padding(14.dp),
        verticalAlignment = Alignment.Top
    ) {
        Box(Modifier.size(35.dp).clip(CircleShape).background(Color.White.copy(alpha = 0.2f)), contentAlignment = Alignment.Center) {
            Icon(Icons.Outlined.WarningAmber, null, tint = Color.White, modifier = Modifier.size(18.dp))
        }
        Column(Modifier.weight(1f).padding(start = 10.5.dp)) {
            Text("Low Balance Warning", color = Color.White, fontWeight = FontWeight.Bold, fontSize = 12.25.sp)
            Text(text, color = Color.White.copy(alpha = 0.9f), fontSize = 12.sp, modifier = Modifier.padding(top = 3.5.dp, bottom = 10.5.dp))
            Text(
                "Add Credits",
                color = Color(0xFFEA580C), fontWeight = FontWeight.Bold, fontSize = 12.sp,
                modifier = Modifier.clip(RoundedCornerShape(18.dp)).background(Color.White).clickable(onClick = onAddCredits).padding(horizontal = 14.dp, vertical = 7.dp)
            )
        }
        Icon(Icons.Filled.Close, "Dismiss", tint = Color.White.copy(alpha = 0.8f), modifier = Modifier.size(18.dp).clickable(onClick = onDismiss))
    }
}

/**
 * The design's "Session Disconnected" / "Call Disconnected" card: why it
 * ended, how long it lasted and what it cost, then Go Back.
 */
@Composable
fun SessionEndedDialog(call: Boolean, durationSeconds: Int, cost: Int, onBack: () -> Unit) {
    Dialog(onDismissRequest = onBack) {
        Column(
            Modifier
                .fillMaxWidth()
                .clip(RoundedCornerShape(21.dp))
                .background(Color.White)
                .padding(28.dp),
            horizontalAlignment = Alignment.CenterHorizontally
        ) {
            Box(Modifier.size(70.dp).clip(CircleShape).background(Color(0xFFFEE2E2)), contentAlignment = Alignment.Center) {
                Icon(Icons.Outlined.ErrorOutline, null, tint = Color(0xFFF56565), modifier = Modifier.size(35.dp))
            }
            Text(
                if (call) "Call Disconnected" else "Session Disconnected",
                fontSize = 17.5.sp, fontWeight = FontWeight.Bold, color = TextPrimary, modifier = Modifier.padding(top = 14.dp)
            )
            Text(
                if (call) "Your call has been disconnected due to insufficient balance. Please add credits to make another call."
                else "Your session has been disconnected due to insufficient balance. Please add credits to continue.",
                fontSize = 12.25.sp, color = Color(0xFF5B6475), textAlign = TextAlign.Center,
                modifier = Modifier.padding(top = 7.dp, bottom = 21.dp)
            )
            Column(
                Modifier.fillMaxWidth().clip(RoundedCornerShape(14.dp)).background(Color(0xFFF9FAFB)).padding(14.dp),
                horizontalAlignment = Alignment.CenterHorizontally
            ) {
                Text(if (call) "Call Duration" else "Session Duration", fontSize = 12.sp, color = Color(0xFF5B6475))
                Text(sessionDuration(durationSeconds), fontSize = 15.75.sp, fontWeight = FontWeight.Bold, color = TextPrimary, modifier = Modifier.padding(top = 3.5.dp))
                Text("Total Cost", fontSize = 12.sp, color = Color(0xFF5B6475), modifier = Modifier.padding(top = 10.5.dp))
                Text("₹$cost", fontSize = 17.5.sp, fontWeight = FontWeight.Bold, color = VastuPrimary, modifier = Modifier.padding(top = 3.5.dp))
            }
            Box(
                Modifier
                    .padding(top = 21.dp)
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(14.dp))
                    .background(Brush.horizontalGradient(listOf(VastuPrimary, VastuIndigo)))
                    .clickable(onClick = onBack)
                    .padding(vertical = 10.5.dp),
                contentAlignment = Alignment.Center
            ) {
                Text("Go Back", color = Color.White, fontWeight = FontWeight.Bold, fontSize = 14.sp)
            }
        }
    }
}

/** A finished session with an expert, waiting for the caller to rate it. */
data class RatingRequest(
    val sessionId: String,
    val expertName: String,
    val video: Boolean,
    val durationSeconds: Int,
    val cost: Int,
    /** The call request, whose "remedies" the expert fills in when they finish. */
    val callId: String
)

/** Set when a paid call with an expert ends; [SessionRatingHost] shows the sheet over whatever screen comes next. */
object PendingRating {
    var request by mutableStateOf<RatingRequest?>(null)
}

/**
 * The design's "How was your session with …?" sheet: stars, the expert's
 * summary (remedies) once they send it, Submit rating or Skip. The rating
 * goes to the rateSession Cloud Function, which only accepts it for a
 * session the user was billed for.
 */
@Composable
fun SessionRatingHost() {
    val r = PendingRating.request ?: return
    val scope = rememberCoroutineScope()
    var stars by remember(r) { mutableIntStateOf(0) }
    var hint by remember(r) { mutableStateOf<String?>(null) }
    var remedies by remember(r) { mutableStateOf<List<String>>(emptyList()) }
    DisposableEffect(r.callId) {
        val registration = if (r.callId.isBlank()) null else FirebaseFirestore.getInstance().collection("callRequests").document(r.callId)
            .addSnapshotListener { snap, _ ->
                @Suppress("UNCHECKED_CAST")
                remedies = (snap?.get("remedies") as? List<String>).orEmpty()
            }
        onDispose { registration?.remove() }
    }
    val first = r.expertName.removePrefix("Dr. ").substringBefore(' ')
    fun close() { PendingRating.request = null }

    DesignSheet(onDismiss = ::close) {
        Column(verticalArrangement = Arrangement.spacedBy(14.dp), modifier = Modifier.padding(top = 12.dp, bottom = 16.dp)) {
            Column {
                Text("How was your session with $first?", fontSize = 18.sp, fontWeight = FontWeight.Bold, color = TextPrimary)
                Text(
                    (if (r.video) "Video call" else "Chat") + " · " + sessionDuration(r.durationSeconds) + " · ₹${r.cost}",
                    fontSize = 12.5.sp, color = Color(0xFF5B6475), modifier = Modifier.padding(top = 3.dp)
                )
            }
            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.Center) {
                (1..5).forEach { n ->
                    Box(Modifier.size(52.dp).clickable { stars = n; hint = null }, contentAlignment = Alignment.Center) {
                        Icon(
                            if (n <= stars) Icons.Filled.Star else Icons.Outlined.StarOutline,
                            "$n star" + if (n > 1) "s" else "",
                            tint = if (n <= stars) Color(0xFFFBBF24) else Color(0xFFCBD5E0),
                            modifier = Modifier.size(36.dp)
                        )
                    }
                }
            }
            if (remedies.isNotEmpty()) {
                Column(
                    Modifier.fillMaxWidth().clip(RoundedCornerShape(16.dp)).border(1.dp, Color(0xFFECECF3), RoundedCornerShape(16.dp)).padding(14.dp),
                    verticalArrangement = Arrangement.spacedBy(6.dp)
                ) {
                    Text("Summary · saved to your History", fontSize = 13.sp, fontWeight = FontWeight.Bold, color = TextPrimary)
                    remedies.forEach { Text("•  $it", fontSize = 12.5.sp, color = Color(0xFF334155), lineHeight = 19.sp) }
                }
            }
            hint?.let { Text(it, fontSize = 12.sp, color = Color(0xFFDC2626), textAlign = TextAlign.Center, modifier = Modifier.fillMaxWidth()) }
            Box(
                Modifier
                    .fillMaxWidth()
                    .height(50.dp)
                    .clip(RoundedCornerShape(14.dp))
                    .background(if (stars > 0) VastuPrimary else Color(0xFFECECF3))
                    .clickable {
                        if (stars == 0) { hint = "Tap a star to rate"; return@clickable }
                        val chosen = stars
                        close()
                        scope.launch {
                            runCatching {
                                FirebaseFunctions.getInstance().getHttpsCallable("rateSession")
                                    .call(mapOf("sessionId" to r.sessionId, "stars" to chosen)).await()
                            }.onFailure { android.util.Log.w("SessionRating", "rateSession failed", it) }
                        }
                    },
                contentAlignment = Alignment.Center
            ) {
                Text("Submit rating", fontSize = 14.sp, fontWeight = FontWeight.SemiBold, color = if (stars > 0) Color.White else Color(0xFF5B6475))
            }
            Text(
                "Skip",
                fontSize = 13.sp, fontWeight = FontWeight.SemiBold, color = Color(0xFF5B6475), textAlign = TextAlign.Center,
                modifier = Modifier.fillMaxWidth().clip(RoundedCornerShape(10.dp)).clickable(onClick = ::close).padding(vertical = 12.dp)
            )
        }
    }
}

/** Expert side: a call just ended, waiting for the "Session complete" summary. */
data class ExpertSummaryRequest(val callId: String, val clientName: String, val durationSeconds: Int, val earnedPaise: Long)

object PendingExpertSummary {
    var request by mutableStateOf<ExpertSummaryRequest?>(null)
}

/**
 * The design's "Session complete" sheet for the expert: duration, what
 * they earned, and remedy notes for the client. The notes (one per line)
 * go on the call request as "remedies", which the client's rating sheet
 * shows as the session summary.
 */
@Composable
fun ExpertSummaryHost() {
    val r = PendingExpertSummary.request ?: return
    val scope = rememberCoroutineScope()
    var note by remember(r) { mutableStateOf("") }
    val first = r.clientName.substringBefore(' ').ifBlank { "your client" }
    fun close() { PendingExpertSummary.request = null }

    DesignSheet(onDismiss = ::close) {
        Column(verticalArrangement = Arrangement.spacedBy(14.dp), modifier = Modifier.padding(top = 12.dp, bottom = 16.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Box(Modifier.size(44.dp).clip(CircleShape).background(Color(0xFFECFDF5)), contentAlignment = Alignment.Center) {
                    Icon(Icons.Filled.Check, null, tint = Color(0xFF15803D), modifier = Modifier.size(22.dp))
                }
                Column(Modifier.padding(start = 12.dp)) {
                    Text("Session complete", fontSize = 18.sp, fontWeight = FontWeight.Bold, color = TextPrimary)
                    Text("with ${r.clientName.ifBlank { "a client" }}", fontSize = 12.5.sp, color = Color(0xFF5B6475))
                }
            }
            Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                listOf("Duration" to sessionDuration(r.durationSeconds), "You earned" to com.vastutalks.app.data.repository.rupeesFromPaise(r.earnedPaise)).forEach { (k, v) ->
                    Column(Modifier.weight(1f).clip(RoundedCornerShape(14.dp)).background(Color(0xFFF7F7FB)).padding(12.dp)) {
                        Text(k, fontSize = 12.sp, color = Color(0xFF5B6475))
                        Text(v, fontSize = 17.sp, fontWeight = FontWeight.Bold, color = if (k == "You earned") Color(0xFF15803D) else TextPrimary)
                    }
                }
            }
            Text("Remedy notes for $first", fontSize = 12.5.sp, fontWeight = FontWeight.SemiBold, color = TextPrimary)
            androidx.compose.foundation.text.BasicTextField(
                value = note,
                onValueChange = { note = it.take(1500) },
                textStyle = androidx.compose.ui.text.TextStyle(fontSize = 13.sp, color = TextPrimary),
                modifier = Modifier
                    .fillMaxWidth()
                    .height(96.dp)
                    .clip(RoundedCornerShape(14.dp))
                    .background(Color(0xFFFAFAFC))
                    .border(1.dp, Color(0xFFCBD5E1), RoundedCornerShape(14.dp))
                    .padding(12.dp),
                decorationBox = { inner ->
                    if (note.isEmpty()) Text("e.g. Brass pyramid near the SW door, cream door colour, keep NE clutter-free.", fontSize = 13.sp, color = Color(0xFF94A3B8))
                    inner()
                }
            )
            Box(
                Modifier
                    .fillMaxWidth()
                    .height(50.dp)
                    .clip(RoundedCornerShape(14.dp))
                    .background(if (note.isNotBlank()) VastuPrimary else Color(0xFFECECF3))
                    .clickable(enabled = note.isNotBlank()) {
                        val remedies = note.split('\n', ',').map { it.trim().trimStart('-', '•', ' ') }.filter { it.isNotEmpty() }.take(12)
                        close()
                        if (r.callId.isNotBlank()) scope.launch {
                            runCatching {
                                FirebaseFirestore.getInstance().collection("callRequests").document(r.callId)
                                    .update("remedies", remedies).await()
                            }.onFailure { android.util.Log.w("ExpertSummary", "Couldn't save remedies", it) }
                        }
                    },
                contentAlignment = Alignment.Center
            ) {
                Text("Send summary & finish", fontSize = 14.sp, fontWeight = FontWeight.SemiBold, color = if (note.isNotBlank()) Color.White else Color(0xFF5B6475))
            }
            Text(
                "Skip for now",
                fontSize = 13.sp, fontWeight = FontWeight.SemiBold, color = Color(0xFF5B6475), textAlign = TextAlign.Center,
                modifier = Modifier.fillMaxWidth().clip(RoundedCornerShape(10.dp)).clickable(onClick = ::close).padding(vertical = 12.dp)
            )
        }
    }
}

/** The client's Anayra report / home scan, as they shared it before the call. */
@Composable
fun SharedReportSheet(clientName: String, report: String, onDismiss: () -> Unit) {
    DesignSheet(onDismiss = onDismiss) {
        Column(
            verticalArrangement = Arrangement.spacedBy(10.dp),
            modifier = Modifier.padding(top = 12.dp, bottom = 16.dp).heightIn(max = 520.dp).verticalScroll(rememberScrollState())
        ) {
            Text("${clientName.ifBlank { "Client" }}’s Anayra report", fontSize = 18.sp, fontWeight = FontWeight.Bold, color = TextPrimary)
            Text("Shared by the client before the call", fontSize = 12.sp, color = Color(0xFF5B6475))
            Text(
                report.replace("**", ""),
                fontSize = 13.sp, color = Color(0xFF334155), lineHeight = 20.sp,
                modifier = Modifier.fillMaxWidth().clip(RoundedCornerShape(14.dp)).background(Color(0xFFF7F7FB)).padding(14.dp)
            )
        }
    }
}
