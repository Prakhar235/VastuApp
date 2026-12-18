package com.vastutalks.app.ui.screens.auth

import android.content.Context

/**
 * An expert application sent from this phone that the team hasn't approved
 * yet. The account is signed out right after applying, so the expert's
 * Firestore entry can't be read then: this on-device record is what makes
 * sign-up show "Application under review" with the time left (from the last
 * request) instead of letting them apply again.
 *
 * Saved when the application is made, or when Expert Sign In finds the account
 * still pending (so it also works after a reinstall); cleared once that
 * expert signs in approved.
 */
object PendingApplication {
    data class Record(val uid: String, val atMillis: Long, val name: String)

    private const val PREFS = "expert_application"

    fun load(context: Context): Record? {
        val p = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val uid = p.getString("uid", null) ?: return null
        return Record(uid, p.getLong("at", 0L), p.getString("name", "").orEmpty())
    }

    fun save(context: Context, uid: String, atMillis: Long, name: String) {
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
            .putString("uid", uid).putLong("at", atMillis).putString("name", name).apply()
    }

    /** Approved (or the record belongs to [uid] and it's no longer pending). */
    fun clear(context: Context, uid: String? = null) {
        val p = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        if (uid == null || p.getString("uid", null) == uid) p.edit().clear().apply()
    }
}
