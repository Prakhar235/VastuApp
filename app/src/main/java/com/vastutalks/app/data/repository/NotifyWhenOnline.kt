package com.vastutalks.app.data.repository

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.google.firebase.auth.FirebaseAuth
import com.google.firebase.firestore.FieldValue
import com.google.firebase.firestore.FirebaseFirestore
import com.google.firebase.firestore.ListenerRegistration
import com.google.firebase.firestore.SetOptions

/**
 * "Notify me" on offline experts. The list lives on the user's own profile
 * (users/{uid}.notifyExperts); the onExpertPresence Cloud Function pushes a
 * notification when one of them comes online and takes them off the list.
 */
object NotifyWhenOnline {
    var experts by mutableStateOf<Set<String>>(emptySet())
        private set

    private var registration: ListenerRegistration? = null
    private var started = false

    fun start() {
        if (started) return
        started = true
        FirebaseAuth.getInstance().addAuthStateListener { auth ->
            registration?.remove()
            registration = null
            experts = emptySet()
            val uid = auth.currentUser?.uid ?: return@addAuthStateListener
            registration = FirebaseFirestore.getInstance().collection("users").document(uid)
                .addSnapshotListener { snap, _ ->
                    @Suppress("UNCHECKED_CAST")
                    experts = ((snap?.get("notifyExperts") as? List<String>) ?: emptyList()).toSet()
                }
        }
    }

    /** Turns the reminder for [expertUid] on or off; returns whether it's now on. */
    fun toggle(expertUid: String): Boolean {
        val uid = FirebaseAuth.getInstance().currentUser?.uid ?: return false
        val on = expertUid !in experts
        experts = if (on) experts + expertUid else experts - expertUid
        FirebaseFirestore.getInstance().collection("users").document(uid).set(
            mapOf("notifyExperts" to if (on) FieldValue.arrayUnion(expertUid) else FieldValue.arrayRemove(expertUid)),
            SetOptions.merge()
        )
        return on
    }
}
