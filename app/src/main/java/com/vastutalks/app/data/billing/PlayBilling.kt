package com.vastutalks.app.data.billing

import android.app.Activity
import android.content.Context
import android.util.Log
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.android.billingclient.api.BillingClient
import com.android.billingclient.api.BillingClientStateListener
import com.android.billingclient.api.BillingFlowParams
import com.android.billingclient.api.BillingResult
import com.android.billingclient.api.ConsumeParams
import com.android.billingclient.api.PendingPurchasesParams
import com.android.billingclient.api.Purchase
import com.android.billingclient.api.QueryProductDetailsParams
import com.android.billingclient.api.QueryPurchasesParams
import com.android.billingclient.api.consumePurchase
import com.android.billingclient.api.queryProductDetails
import com.android.billingclient.api.queryPurchasesAsync
import com.google.firebase.auth.FirebaseAuth
import com.google.firebase.functions.FirebaseFunctions
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.SharedFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.tasks.await
import kotlinx.coroutines.withTimeoutOrNull

/**
 * Wallet top-ups through Google Play Billing. Each pack is a consumable
 * in-app product ("wallet_500" …, see [Wallet.topUps]). After Play reports a
 * purchase, the verifyPlayPurchase Cloud Function checks it with Google and
 * credits the wallet; only then is it consumed. Purchases that were paid but
 * not yet credited (app killed, no network) are picked up again on the next
 * start, so money is never lost.
 */
object PlayBilling {
    private const val TAG = "PlayBilling"
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)
    private var client: BillingClient? = null
    private var ready: CompletableDeferred<Boolean>? = null

    /** True while a payment is being confirmed with the server. */
    var confirming by mutableStateOf(false)
        private set

    private val _messages = MutableSharedFlow<String>(extraBufferCapacity = 4)
    /** Short results to show the user ("₹1,100 added to your wallet"). */
    val messages: SharedFlow<String> = _messages

    fun init(context: Context) {
        if (client != null) return
        client = BillingClient.newBuilder(context.applicationContext)
            .setListener { result, purchases -> onPurchasesUpdated(result, purchases) }
            .enablePendingPurchases(PendingPurchasesParams.newBuilder().enableOneTimeProducts().build())
            .enableAutoServiceReconnection()
            .build()
        // Finish any purchase left over from last time once someone is signed in.
        FirebaseAuth.getInstance().addAuthStateListener { auth ->
            if (auth.currentUser != null) scope.launch { recoverUnfinished() }
        }
    }

    private suspend fun connected(): BillingClient? {
        val c = client ?: return null
        if (c.isReady) return c
        val pending = ready?.takeIf { !it.isCompleted } ?: CompletableDeferred<Boolean>().also { deferred ->
            ready = deferred
            c.startConnection(object : BillingClientStateListener {
                override fun onBillingSetupFinished(result: BillingResult) {
                    deferred.complete(result.responseCode == BillingClient.BillingResponseCode.OK)
                }
                override fun onBillingServiceDisconnected() {
                    deferred.complete(false)
                }
            })
        }
        return if (withTimeoutOrNull(10_000) { pending.await() } == true) c else null
    }

    /**
     * Opens Google Play's payment sheet for the [amount] pack. Returns an
     * error to show, or null once the sheet is open; the outcome arrives
     * through [messages].
     */
    suspend fun buy(activity: Activity, amount: Int): String? {
        val uid = FirebaseAuth.getInstance().currentUser?.uid ?: return "Sign in to add money."
        val c = connected() ?: return "Google Play isn't available right now. Please try again."
        val params = QueryProductDetailsParams.newBuilder()
            .setProductList(
                listOf(
                    QueryProductDetailsParams.Product.newBuilder()
                        .setProductId(Wallet.productIdFor(amount))
                        .setProductType(BillingClient.ProductType.INAPP)
                        .build()
                )
            )
            .build()
        val details = c.queryProductDetails(params)
        val product = details.productDetailsList?.firstOrNull()
            ?: return "This amount isn't available yet. Please try again later.".also {
                Log.w(TAG, "No product ${Wallet.productIdFor(amount)}: ${details.billingResult.debugMessage}")
            }
        val flow = BillingFlowParams.newBuilder()
            .setProductDetailsParamsList(listOf(BillingFlowParams.ProductDetailsParams.newBuilder().setProductDetails(product).build()))
            // Ties the purchase to this account; the server checks it before crediting.
            .setObfuscatedAccountId(accountIdFor(uid))
            .build()
        val result = c.launchBillingFlow(activity, flow)
        return if (result.responseCode == BillingClient.BillingResponseCode.OK) null
        else "Couldn't open Google Play payment (${result.debugMessage.ifBlank { result.responseCode.toString() }})."
    }

    private fun onPurchasesUpdated(result: BillingResult, purchases: List<Purchase>?) {
        when (result.responseCode) {
            BillingClient.BillingResponseCode.OK -> purchases.orEmpty().forEach { scope.launch { finish(it, announce = true) } }
            BillingClient.BillingResponseCode.USER_CANCELED -> {}
            BillingClient.BillingResponseCode.ITEM_ALREADY_OWNED -> scope.launch { recoverUnfinished() }
            else -> _messages.tryEmit("Payment didn't go through. You haven't been charged.")
        }
    }

    private suspend fun recoverUnfinished() {
        val c = connected() ?: return
        val owned = c.queryPurchasesAsync(QueryPurchasesParams.newBuilder().setProductType(BillingClient.ProductType.INAPP).build())
        owned.purchasesList.forEach { finish(it, announce = true) }
    }

    /** Credits a paid purchase on the server, then consumes it. */
    private suspend fun finish(purchase: Purchase, announce: Boolean) {
        if (purchase.purchaseState == Purchase.PurchaseState.PENDING) {
            if (announce) _messages.tryEmit("Payment pending. Money will be added once it completes.")
            return
        }
        if (purchase.purchaseState != Purchase.PurchaseState.PURCHASED) return
        val productId = purchase.products.firstOrNull() ?: return
        confirming = true
        try {
            val response = FirebaseFunctions.getInstance()
                .getHttpsCallable("verifyPlayPurchase")
                .call(mapOf("productId" to productId, "purchaseToken" to purchase.purchaseToken))
                .await()
            @Suppress("UNCHECKED_CAST")
            val data = response.getData() as? Map<String, Any?>
            (data?.get("balance") as? Number)?.let { Wallet.updateFromServer(it.toInt()) }
            if (data?.get("credited") == true && announce) {
                val credited = Wallet.topUps.firstOrNull { Wallet.productIdFor(it.first) == productId }?.let { it.first + it.second }
                _messages.tryEmit(if (credited != null) "${com.vastutalks.app.data.model.SampleShop.rupees(credited * purchase.quantity)} added to your wallet" else "Money added to your wallet")
            }
            // The server consumes too; this is a fallback, so failures don't matter.
            client?.let { c ->
                runCatching { c.consumePurchase(ConsumeParams.newBuilder().setPurchaseToken(purchase.purchaseToken).build()) }
            }
        } catch (e: Exception) {
            Log.e(TAG, "verifyPlayPurchase failed", e)
            if (announce) _messages.tryEmit("Payment received. Adding it to your wallet is taking longer than usual — it will appear shortly.")
        } finally {
            confirming = false
        }
    }

    /** Same as accountIdFor() in functions/billing.js: sha256 of the uid, hex. */
    private fun accountIdFor(uid: String): String =
        java.security.MessageDigest.getInstance("SHA-256").digest(uid.toByteArray())
            .joinToString("") { "%02x".format(it) }
}
