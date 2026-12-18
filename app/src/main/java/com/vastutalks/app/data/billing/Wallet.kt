package com.vastutalks.app.data.billing

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.google.firebase.auth.FirebaseAuth
import com.google.firebase.firestore.FirebaseFirestore
import com.google.firebase.firestore.ListenerRegistration
import com.google.firebase.firestore.Query

/** One line in the wallet history: money added (amount > 0) or spent on a session. */
data class WalletTransaction(
    val id: String,
    val amount: Int,
    val title: String,
    val method: String,
    val timeMillis: Long
)

/**
 * The signed-in user's wallet, live from Firestore (wallets/{uid}). Only
 * Cloud Functions change it — top-ups in verifyPlayPurchase, per-minute
 * charges in billingTick — so this is read-only.
 */
object Wallet {
    /** Top-up packs on the Add money sheet: rupees paid to bonus. Each is a Play Console product "wallet_<amount>"; credits must match TOP_UPS in functions/billing.js. */
    val topUps = listOf(500 to 0, 1000 to 100, 2000 to 250, 5000 to 750)

    fun productIdFor(amount: Int) = "wallet_$amount"

    var balance by mutableStateOf(0)
        private set
    var transactions by mutableStateOf<List<WalletTransaction>>(emptyList())
        private set

    /** Rates from config/billing, with the same defaults as the server. */
    var agentRatePerMin by mutableStateOf(5)
        private set
    var expertRatePerMin by mutableStateOf(5)
        private set
    /** The expert's share of each paid minute, in percent (config/billing.expertSharePercent). */
    var expertSharePercent by mutableStateOf(75)
        private set
    var freeSecondsPerDay by mutableStateOf(10 * 60)
        private set

    private var freeDay: String? = null
    private var freeSecondsUsed = 0
    private var listeners = emptyList<ListenerRegistration>()
    private var started = false

    /** Free seconds still left today (the server is the one that actually decides). */
    val freeSecondsLeftToday: Int
        get() = (freeSecondsPerDay - if (freeDay == indiaDay()) freeSecondsUsed else 0).coerceAtLeast(0)

    fun start() {
        if (started) return
        started = true
        FirebaseAuth.getInstance().addAuthStateListener { auth -> listen(auth.currentUser?.uid) }
    }

    private fun listen(uid: String?) {
        listeners.forEach { it.remove() }
        listeners = emptyList()
        balance = 0
        transactions = emptyList()
        freeDay = null
        freeSecondsUsed = 0
        if (uid == null) return
        val db = FirebaseFirestore.getInstance()
        val wallet = db.collection("wallets").document(uid)
        listeners = listOf(
            wallet.addSnapshotListener { snap, _ ->
                if (snap == null) return@addSnapshotListener
                balance = (snap.getLong("balance") ?: 0L).toInt()
                freeDay = snap.getString("freeDay")
                freeSecondsUsed = (snap.getLong("freeSecondsUsed") ?: 0L).toInt()
            },
            wallet.collection("transactions")
                .orderBy("updatedAt", Query.Direction.DESCENDING)
                .limit(100)
                .addSnapshotListener { snap, _ ->
                    if (snap == null) return@addSnapshotListener
                    transactions = snap.documents.map { d ->
                        WalletTransaction(
                            id = d.id,
                            amount = (d.getLong("amount") ?: 0L).toInt(),
                            title = d.getString("title").orEmpty(),
                            method = d.getString("method").orEmpty(),
                            timeMillis = (d.getTimestamp("createdAt") ?: d.getTimestamp("updatedAt"))?.toDate()?.time ?: 0L
                        )
                    }
                },
            db.collection("config").document("billing").addSnapshotListener { snap, _ ->
                if (snap == null) return@addSnapshotListener
                snap.getLong("agentRatePerMin")?.let { agentRatePerMin = it.toInt() }
                snap.getLong("expertRatePerMin")?.let { expertRatePerMin = it.toInt() }
                snap.getLong("expertSharePercent")?.let { expertSharePercent = it.toInt() }
                snap.getLong("freeSecondsPerDay")?.let { freeSecondsPerDay = it.toInt() }
            }
        )
    }

    /** Called with the server's figures after a tick, so the UI doesn't wait for the snapshot. */
    internal fun updateFromServer(newBalance: Int) {
        balance = newBalance
    }

    /** "2026-12-05" in India, matching indiaDay() in functions/billing.js. */
    private fun indiaDay(): String {
        val f = java.text.SimpleDateFormat("yyyy-MM-dd", java.util.Locale.US)
        f.timeZone = java.util.TimeZone.getTimeZone("Asia/Kolkata")
        return f.format(java.util.Date())
    }
}
