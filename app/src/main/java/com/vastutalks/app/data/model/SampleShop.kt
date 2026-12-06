package com.vastutalks.app.data.model

import android.content.Context
import android.content.SharedPreferences
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue

/**
 * Wallet shortcuts and followed experts. The balance is the real one from
 * [com.vastutalks.app.data.billing.Wallet]; follows are kept on this device
 * only (SharedPreferences).
 */
object SampleShop {
    private var prefs: SharedPreferences? = null

    /** The signed-in user's wallet balance, in rupees. */
    val balance: Int get() = com.vastutalks.app.data.billing.Wallet.balance

    var following by mutableStateOf<Set<String>>(emptySet())
        private set

    fun init(context: Context) {
        val p = context.getSharedPreferences("sample_shop", Context.MODE_PRIVATE)
        prefs = p
        // Drop the old simulated balance and store cart from earlier builds.
        p.edit().remove("balance").remove("cart").apply()
        following = p.getStringSet("following", emptySet())!!.toSet()
    }

    /** "₹0" in Indian grouping. */
    val balanceText: String get() = rupees(balance)

    fun toggleFollow(uid: String) {
        following = if (uid in following) following - uid else following + uid
        prefs?.edit()?.putStringSet("following", following)?.apply()
    }

    fun rupees(n: Int): String = "₹" + java.text.NumberFormat.getIntegerInstance(java.util.Locale("en", "IN")).format(n)
}
