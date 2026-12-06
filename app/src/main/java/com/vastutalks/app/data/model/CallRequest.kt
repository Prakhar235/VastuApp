package com.vastutalks.app.data.model

enum class CallRequestStatus {
    RINGING,
    ACCEPTED,
    DECLINED,
    ENDED,
    CANCELLED
}

/**
 * Stored at callRequests/{callId} — this is the whole real-time
 * signaling mechanism. The caller writes one of these; the callee's
 * app has a live Firestore listener watching for new ones addressed
 * to their uid, which is what makes the "expert gets a call in
 * real-time" part work without any push-notification setup.
 */
data class CallRequest(
    val callId: String = "",
    val channelName: String = "",
    val callerUid: String = "",
    val callerName: String = "",
    val calleeUid: String = "",
    val calleeName: String = "",
    val callType: String = "", // CallType.name
    val status: String = CallRequestStatus.RINGING.name,
    val createdAtMillis: Long = 0L,
    /** The caller's Anayra report / home scan, when they chose to share it before the call. */
    val sharedReport: String = ""
)

/** What the caller ticked "Share my Anayra report" for, picked up when the call request is made. */
object PendingShare {
    @Volatile var report: String = ""
}

/** Expert side: the call they accepted, for the client's shared report and the summary afterwards. */
object ExpertActiveCall {
    @Volatile var call: CallRequest? = null
}

/** The caller's current call request id, so the rating sheet can show the expert's remedies. */
object ActiveCall {
    @Volatile var callId: String = ""
}
