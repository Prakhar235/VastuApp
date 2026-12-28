package com.vastutalks.app.data.net

import android.content.Context
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.util.Log
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow

/** Whether the phone has working internet (not just Wi-Fi with nothing behind it), live. */
object Connectivity {
    private val _online = MutableStateFlow(true)
    val online: StateFlow<Boolean> = _online

    /** Called once, from VastuApplication. */
    fun start(context: Context) {
        val manager = context.getSystemService(ConnectivityManager::class.java) ?: return
        _online.value = manager.getNetworkCapabilities(manager.activeNetwork).hasInternet()
        runCatching {
            manager.registerDefaultNetworkCallback(object : ConnectivityManager.NetworkCallback() {
                override fun onCapabilitiesChanged(network: Network, capabilities: NetworkCapabilities) {
                    _online.value = capabilities.hasInternet()
                }

                override fun onLost(network: Network) {
                    _online.value = false
                }
            })
        }.onFailure {
            // Can't watch the network: assume it's there, as before.
            Log.w("Connectivity", "Couldn't watch the network", it)
            _online.value = true
        }
    }

    private fun NetworkCapabilities?.hasInternet() = this != null &&
        hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET) &&
        hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED)
}
