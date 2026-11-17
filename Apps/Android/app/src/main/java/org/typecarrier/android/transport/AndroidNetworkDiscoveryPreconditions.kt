package org.typecarrier.android.transport

import android.content.Context
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest

object AndroidNetworkDiscoveryPreconditions {
    /**
     * Available when any Wi-Fi or Ethernet network is up, not only the default one: a Wi-Fi LAN
     * without internet access often sits beside mobile data as the default, and receivers on it
     * are still reachable.
     */
    @Suppress("DEPRECATION") // allNetworks reads the current set; observe() tracks changes.
    fun current(context: Context): AndroidDiscoveryPrecondition {
        val connectivityManager = context.connectivityManager() ?: return AndroidDiscoveryPrecondition.NoNetwork
        val hasLocalNetwork = connectivityManager.allNetworks.any { network ->
            connectivityManager.getNetworkCapabilities(network)?.isLocalNetwork() == true
        }
        return precondition(hasLocalNetwork, connectivityManager.activeNetwork != null)
    }

    /**
     * Reports the precondition whenever a network comes or goes, until the returned handle is
     * called; null when the system refused the callback. Wi-Fi and Ethernet networks are tracked from the callbacks themselves: when one is
     * lost, the system's own network list can still include it for a moment.
     */
    fun observe(context: Context, onChange: (AndroidDiscoveryPrecondition) -> Unit): (() -> Unit)? {
        val connectivityManager = context.connectivityManager() ?: return null
        val localNetworks = mutableSetOf<Network>()
        val lock = Any()
        fun report() {
            val hasLocal = synchronized(lock) { localNetworks.isNotEmpty() }
            onChange(precondition(hasLocal, connectivityManager.activeNetwork != null))
        }
        val callback = object : ConnectivityManager.NetworkCallback() {
            override fun onCapabilitiesChanged(network: Network, capabilities: NetworkCapabilities) {
                synchronized(lock) {
                    if (capabilities.isLocalNetwork()) localNetworks += network else localNetworks -= network
                }
                report()
            }

            override fun onLost(network: Network) {
                synchronized(lock) { localNetworks -= network }
                report()
            }
        }
        val request = NetworkRequest.Builder()
            .removeCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
            .build()
        runCatching { connectivityManager.registerNetworkCallback(request, callback) }
            .onFailure { return null }
        return { runCatching { connectivityManager.unregisterNetworkCallback(callback) } }
    }

    private fun precondition(hasLocalNetwork: Boolean, hasAnyNetwork: Boolean) = when {
        hasLocalNetwork -> AndroidDiscoveryPrecondition.Available
        hasAnyNetwork -> AndroidDiscoveryPrecondition.NotLocalNetwork
        else -> AndroidDiscoveryPrecondition.NoNetwork
    }

    private fun Context.connectivityManager(): ConnectivityManager? =
        applicationContext.getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager

    private fun NetworkCapabilities.isLocalNetwork(): Boolean =
        hasTransport(NetworkCapabilities.TRANSPORT_WIFI) || hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET)
}
