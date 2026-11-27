package app.gyrogolf.phone

import android.content.Context
import android.net.nsd.NsdManager
import android.net.nsd.NsdServiceInfo
import android.net.wifi.WifiManager
import android.util.Log
import org.json.JSONObject

/** Finds one kind of LAN service and reports each resolved one to the page as window.__ggNative.<hook>(info). */
class NsdBrowser(private val activity: MainActivity, private val type: String, private val hook: String) {
    private val nsd = activity.getSystemService(Context.NSD_SERVICE) as NsdManager
    private var listener: NsdManager.DiscoveryListener? = null
    private var multicast: WifiManager.MulticastLock? = null
    private val queue = ArrayDeque<NsdServiceInfo>()
    private var resolving = false

    fun start() = activity.runOnUiThread {
        if (listener != null) return@runOnUiThread
        val wifi = activity.applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
        multicast = wifi.createMulticastLock("gyrogolf-$hook").apply { setReferenceCounted(false); acquire() }
        val l = object : NsdManager.DiscoveryListener {
            override fun onServiceFound(info: NsdServiceInfo) { activity.runOnUiThread { queue.addLast(info); next() } }
            override fun onServiceLost(info: NsdServiceInfo) {}
            override fun onDiscoveryStarted(t: String) {}
            override fun onDiscoveryStopped(t: String) {}
            override fun onStartDiscoveryFailed(t: String, code: Int) { Log.w(TAG, "discovery failed $code") }
            override fun onStopDiscoveryFailed(t: String, code: Int) {}
        }
        listener = l
        try { nsd.discoverServices(type, NsdManager.PROTOCOL_DNS_SD, l) } catch (e: Exception) { Log.w(TAG, "nsd", e) }
    }

    @Suppress("DEPRECATION")
    private fun next() {
        if (resolving) return
        val info = queue.removeFirstOrNull() ?: return
        resolving = true
        nsd.resolveService(info, object : NsdManager.ResolveListener {
            override fun onResolveFailed(i: NsdServiceInfo, code: Int) {
                activity.runOnUiThread {
                    resolving = false
                    // Another resolve in flight (the TV-game browser): try this one again shortly.
                    if (code == NsdManager.FAILURE_ALREADY_ACTIVE) activity.web.postDelayed({ queue.addLast(info); next() }, 300) else next()
                }
            }
            override fun onServiceResolved(i: NsdServiceInfo) {
                val host = i.host?.hostAddress
                if (host != null && !host.contains(':')) {
                    val room = i.attributes["room"]?.let { String(it) } ?: ""
                    val o = JSONObject().put("name", i.serviceName).put("host", host).put("port", i.port).put("room", room)
                    activity.callHook(hook, o.toString())
                }
                activity.runOnUiThread { resolving = false; next() }
            }
        })
    }

    fun stop() = activity.runOnUiThread {
        listener?.let { runCatching { nsd.stopServiceDiscovery(it) } }
        listener = null
        multicast?.let { runCatching { it.release() } }
        multicast = null
    }

    companion object { private const val TAG = "GyroGolfNsd" }
}
