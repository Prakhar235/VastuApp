package com.vastutalks.app.data.repository

import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import com.google.firebase.auth.FirebaseAuth
import com.google.firebase.firestore.FirebaseFirestore
import com.google.firebase.functions.FirebaseFunctions
import kotlinx.coroutines.tasks.await

/** One paid session's share for the expert (expertEarnings/{uid}/entries). */
data class EarningEntry(val id: String, val paise: Long, val minutes: Long, val clientName: String, val atMillis: Long)

/** A withdrawal the expert asked for (payoutRequests/), paid by hand by the team. */
data class PayoutRequest(val id: String, val paise: Long, val upiId: String, val status: String, val atMillis: Long)

/** The signed-in expert's earnings, kept live from Firestore (written only by the server). */
class ExpertEarningsState {
    var balancePaise by mutableStateOf(0L)
        internal set
    var upiId by mutableStateOf("")
        internal set
    var entries by mutableStateOf<List<EarningEntry>>(emptyList())
        internal set
    var payouts by mutableStateOf<List<PayoutRequest>>(emptyList())
        internal set

    fun earnedBetween(from: Long, to: Long): Long = entries.filter { it.atMillis in from until to }.sumOf { it.paise }
}

@Composable
fun rememberExpertEarnings(): ExpertEarningsState {
    val state = remember { ExpertEarningsState() }
    val uid = FirebaseAuth.getInstance().currentUser?.uid
    DisposableEffect(uid) {
        if (uid == null) return@DisposableEffect onDispose { }
        val db = FirebaseFirestore.getInstance()
        val doc = db.collection("expertEarnings").document(uid)
        val a = doc.addSnapshotListener { snap, _ ->
            state.balancePaise = snap?.getLong("balancePaise") ?: 0L
            state.upiId = snap?.getString("upiId").orEmpty()
        }
        val b = doc.collection("entries").orderBy("updatedAt", com.google.firebase.firestore.Query.Direction.DESCENDING).limit(200)
            .addSnapshotListener { snap, _ ->
                state.entries = snap?.documents.orEmpty().map {
                    EarningEntry(
                        id = it.id,
                        paise = it.getLong("paise") ?: 0L,
                        minutes = it.getLong("minutes") ?: 0L,
                        clientName = it.getString("clientName").orEmpty(),
                        atMillis = it.getLong("createdAtMillis") ?: it.getTimestamp("updatedAt")?.toDate()?.time ?: 0L
                    )
                }
            }
        val c = db.collection("payoutRequests").whereEqualTo("expertUid", uid)
            .addSnapshotListener { snap, _ ->
                state.payouts = snap?.documents.orEmpty().map {
                    PayoutRequest(
                        id = it.id,
                        paise = it.getLong("amountPaise") ?: 0L,
                        upiId = it.getString("upiId").orEmpty(),
                        status = it.getString("status") ?: "requested",
                        atMillis = it.getLong("createdAtMillis") ?: 0L
                    )
                }.sortedByDescending { it.atMillis }
            }
        onDispose { a.remove(); b.remove(); c.remove() }
    }
    return state
}

object ExpertPayouts {
    /** Asks for the whole balance to be paid to [upiId]; null on success, else the reason. */
    suspend fun request(upiId: String): String? = try {
        FirebaseFunctions.getInstance().getHttpsCallable("requestPayout").call(mapOf("upiId" to upiId.trim())).await()
        null
    } catch (e: Exception) {
        (e as? com.google.firebase.functions.FirebaseFunctionsException)?.message ?: "Couldn't send the request. Try again."
    }
}

/** "₹1,234.50" (paise dropped when whole). */
fun rupeesFromPaise(paise: Long): String {
    val nf = java.text.NumberFormat.getNumberInstance(java.util.Locale("en", "IN")).apply {
        minimumFractionDigits = if (paise % 100 == 0L) 0 else 2
        maximumFractionDigits = 2
    }
    return "₹" + nf.format(paise / 100.0)
}
