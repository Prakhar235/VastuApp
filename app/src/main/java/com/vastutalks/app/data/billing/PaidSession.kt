package com.vastutalks.app.data.billing

import android.util.Log
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import com.google.firebase.functions.FirebaseFunctions
import kotlinx.coroutines.delay
import kotlinx.coroutines.tasks.await

enum class PaidKind(internal val wire: String) { AGENT("agent"), EXPERT("expert") }

/**
 * Anayra is free: AI chat, the AI call and the room scan cost nothing, with
 * no daily limit. Nothing is charged for them and no billing session is
 * opened, so none of the free-minute, low-balance or Add money UI appears.
 *
 * The server refuses to charge agent sessions as well (billingTick in
 * functions/billing.js), so installs older than this build stop being
 * charged too, not just this one.
 *
 * Only human experts are billed. The wallet, top-ups and expert earnings are
 * unchanged.
 */
const val AGENT_IS_FREE = true

/**
 * What a paid session (AI chat, AI call, expert call) shows: free time left
 * today, the rate once that's used, what this session has cost, and whether
 * the wallet has run out. Charging itself happens on the server
 * (billingTick), one minute at a time.
 */
class PaidSessionState internal constructor(private val kind: PaidKind) {
    /** Free with no limit and nothing to count down: Anayra, see [AGENT_IS_FREE]. */
    val unlimitedFree: Boolean = kind == PaidKind.AGENT && AGENT_IS_FREE

    var ratePerMin by mutableIntStateOf(
        when {
            unlimitedFree -> 0
            kind == PaidKind.AGENT -> Wallet.agentRatePerMin
            else -> Wallet.expertRatePerMin
        }
    )
        internal set
    /** Seconds of free time left, counting down live; 0 once charging, and 0 when free has no end. */
    var freeLeftSeconds by mutableIntStateOf(
        if (kind == PaidKind.AGENT && !AGENT_IS_FREE) Wallet.freeSecondsLeftToday else 0
    )
        internal set
    /** Rupees charged in this session so far. */
    var sessionCost by mutableIntStateOf(0)
        internal set
    /** No free minutes left and less than a minute's worth in the wallet: stop the session and offer Add money. */
    var outOfBalance by mutableStateOf(false)
        internal set
    /**
     * Time to warn: as in the design, five minutes' worth or less with an expert
     * (also when the balance chip turns red); under two minutes' with Anayra.
     */
    val lowBalance: Boolean get() = !unlimitedFree && !isFree && ratePerMin > 0 &&
        Wallet.balance <= ratePerMin * (if (kind == PaidKind.EXPERT) 5 else 2)
    /** Minutes charged so far plus free ones, for the summary. */
    var minutes by mutableIntStateOf(0)
        internal set
    /** The billing session id, needed to rate the session afterwards. */
    var sessionId: String = ""
        internal set
    internal var retryKey by mutableIntStateOf(0)

    val isFree: Boolean get() = unlimitedFree || freeLeftSeconds > 0

    /** Try again after the user adds money. */
    fun retry() {
        if (outOfBalance) { outOfBalance = false; retryKey++ }
    }
}

/**
 * Starts billing a session while [active] (e.g. once the expert has
 * joined). [label] is how it appears in the wallet history. With
 * [pauseInBackground] (chats), nothing is charged while the app is in the
 * background; calls keep going, so they keep billing.
 */
@Composable
fun rememberPaidSession(
    kind: PaidKind,
    targetId: String,
    label: String,
    active: Boolean = true,
    pauseInBackground: Boolean = false,
    /** For expert sessions, "chat" or "video": which of the expert's prices applies. */
    mode: String = "video"
): PaidSessionState {
    val state = remember { PaidSessionState(kind) }
    // Anayra costs nothing: no session is opened and billingTick is never
    // called, so there is nothing to charge, count down or run out of. [kind]
    // never changes at a call site, so returning here keeps the composition
    // stable.
    if (state.unlimitedFree) return state

    val lifecycleState by androidx.lifecycle.compose.LocalLifecycleOwner.current.lifecycle.currentStateFlow
        .collectAsState()
    val inForeground = lifecycleState.isAtLeast(androidx.lifecycle.Lifecycle.State.STARTED)
    @Suppress("NAME_SHADOWING")
    val active = active && (inForeground || !pauseInBackground)
    val sessionId = remember { java.util.UUID.randomUUID().toString().replace("-", "").also { state.sessionId = it } }
    var tickAt by remember { mutableLongStateOf(0L) }
    var freeAtTick by remember { mutableIntStateOf(-1) }

    LaunchedEffect(active, state.retryKey) {
        if (!active || state.outOfBalance) return@LaunchedEffect
        while (true) {
            val wait = try {
                val response = FirebaseFunctions.getInstance()
                    .getHttpsCallable("billingTick")
                    .call(mapOf("sessionId" to sessionId, "kind" to kind.wire, "targetId" to targetId, "label" to label, "mode" to mode))
                    .await()
                @Suppress("UNCHECKED_CAST")
                val d = response.getData() as Map<String, Any?>
                fun num(key: String) = (d[key] as? Number)?.toLong() ?: 0L
                Wallet.updateFromServer(num("balance").toInt())
                state.ratePerMin = num("ratePerMin").toInt()
                state.sessionCost = num("sessionCost").toInt()
                if (d["allowed"] != true) {
                    state.outOfBalance = true
                    state.freeLeftSeconds = 0
                    return@LaunchedEffect
                }
                val paidFor = num("paidForMs")
                if (paidFor >= 55_000) state.minutes++
                tickAt = System.currentTimeMillis()
                // Free time = the free minute now running (if it is one) + whole free minutes still unused today.
                freeAtTick = if (d["freeMinute"] == true) num("freeSecondsLeft").toInt() + (paidFor / 1000).toInt() else 0
                state.freeLeftSeconds = freeAtTick
                (paidFor - 3_000).coerceAtLeast(5_000)
            } catch (e: Exception) {
                // Network hiccup: keep the session going and try again shortly.
                Log.w("PaidSession", "billingTick failed", e)
                10_000L
            }
            delay(wait)
        }
    }

    // Smooth countdown between ticks.
    LaunchedEffect(tickAt) {
        if (freeAtTick < 0) return@LaunchedEffect
        while (true) {
            state.freeLeftSeconds = (freeAtTick - ((System.currentTimeMillis() - tickAt) / 1000).toInt()).coerceAtLeast(0)
            delay(1_000)
        }
    }

    // Money added while stopped: carry on by itself.
    LaunchedEffect(state.outOfBalance, Wallet.balance) {
        if (state.outOfBalance && Wallet.balance >= state.ratePerMin) state.retry()
    }
    return state
}
