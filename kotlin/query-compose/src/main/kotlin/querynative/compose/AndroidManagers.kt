package querynative.compose

import android.content.Context
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import androidx.lifecycle.DefaultLifecycleObserver
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleOwner
import androidx.lifecycle.ProcessLifecycleOwner
import querynative.FocusManager
import querynative.OnlineManager

/**
 * Focus from the app process lifecycle: focused while any activity is STARTED. Create it on the main thread,
 * e.g. in `Application.onCreate`, and pass it to `QueryClient(focusManager = ...)`.
 */
public class AndroidFocusManager(
    private val lifecycleOwner: LifecycleOwner = ProcessLifecycleOwner.get(),
) : FocusManager(initiallyFocused = lifecycleOwner.lifecycle.currentState.isAtLeast(Lifecycle.State.STARTED)) {

    private val observer = object : DefaultLifecycleObserver {
        override fun onStart(owner: LifecycleOwner) = setFocused(true)
        override fun onStop(owner: LifecycleOwner) = setFocused(false)
    }

    init {
        lifecycleOwner.lifecycle.addObserver(observer)
    }

    /** Stops following the lifecycle (main thread). */
    public fun dispose() {
        lifecycleOwner.lifecycle.removeObserver(observer)
    }
}

/**
 * Online state from the default network (needs `ACCESS_NETWORK_STATE`, declared by this library). Pass it to
 * `QueryClient(onlineManager = ...)`.
 */
public class AndroidOnlineManager(context: Context) : OnlineManager(initiallyOnline = isOnlineNow(context)) {

    private val connectivity = context.applicationContext.getSystemService(ConnectivityManager::class.java)

    private val callback = object : ConnectivityManager.NetworkCallback() {
        override fun onCapabilitiesChanged(network: Network, capabilities: NetworkCapabilities) {
            setOnline(capabilities.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET))
        }

        override fun onLost(network: Network) = setOnline(false)

        override fun onUnavailable() = setOnline(false)
    }

    init {
        connectivity.registerDefaultNetworkCallback(callback)
    }

    /** Stops listening to the network. */
    public fun dispose() {
        connectivity.unregisterNetworkCallback(callback)
    }

    private companion object {
        fun isOnlineNow(context: Context): Boolean {
            val cm = context.applicationContext.getSystemService(ConnectivityManager::class.java)
            val capabilities = cm.activeNetwork?.let(cm::getNetworkCapabilities) ?: return false
            return capabilities.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
        }
    }
}
