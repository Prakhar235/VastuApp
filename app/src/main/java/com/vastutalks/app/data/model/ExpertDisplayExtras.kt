package com.vastutalks.app.data.model

/**
 * Calls with experts are free for now: prices, the wallet and per-call
 * cost are hidden everywhere. Flip this to show them again once real
 * billing exists.
 */
object CallPricing {
    const val PAID_CALLS = false
}

/**
 * Rating and reviews shown for an expert, from expertStats/{uid}, which only
 * the rateSession Cloud Function writes (ratings come only from paid
 * sessions). 0 until someone has rated them.
 */
data class ExpertDisplayExtras(
    val rating: Double = 0.0,
    val reviewCount: Int = 0,
    val likes: Int = 0,
    val pricePerSession: Int = 0
) {
    /** "New" with no ratings, otherwise one decimal ("4.8"). */
    val ratingLabel: String get() = if (rating <= 0.0) "New" else String.format(java.util.Locale.US, "%.1f", rating)
}

private val NO_RATINGS_YET = ExpertDisplayExtras()

fun expertDisplayExtrasFor(uid: String): ExpertDisplayExtras = ExpertStats.stats[uid] ?: NO_RATINGS_YET

/** Live ratings for every expert (expertStats/), started once at app launch. */
object ExpertStats {
    val stats = androidx.compose.runtime.mutableStateMapOf<String, ExpertDisplayExtras>()
    private var started = false

    fun start() {
        if (started) return
        started = true
        com.google.firebase.auth.FirebaseAuth.getInstance().addAuthStateListener { auth ->
            if (auth.currentUser == null || registration != null) return@addAuthStateListener
            registration = com.google.firebase.firestore.FirebaseFirestore.getInstance().collection("expertStats")
                .addSnapshotListener { snap, _ ->
                    snap ?: return@addSnapshotListener
                    stats.clear()
                    snap.documents.forEach { d ->
                        val count = (d.getLong("ratingCount") ?: 0L).toInt()
                        val sum = d.getLong("ratingSum") ?: 0L
                        stats[d.id] = ExpertDisplayExtras(
                            rating = if (count > 0) sum.toDouble() / count else 0.0,
                            reviewCount = count,
                            likes = (d.getLong("likes") ?: 0L).toInt()
                        )
                    }
                }
        }
    }

    private var registration: com.google.firebase.firestore.ListenerRegistration? = null
}
