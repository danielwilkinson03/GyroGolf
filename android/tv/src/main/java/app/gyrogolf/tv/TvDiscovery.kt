package app.gyrogolf.tv

import android.content.Context
import android.net.nsd.NsdManager
import android.net.nsd.NsdServiceInfo
import android.util.Log
import java.net.Inet4Address
import java.net.NetworkInterface

/** Advertises the TV as _gyrogolf._tcp on the LAN so phones can find it without typing an IP. */
class TvDiscovery(context: Context, private val port: Int) {
    private val nsd = context.getSystemService(Context.NSD_SERVICE) as NsdManager
    private var listener: NsdManager.RegistrationListener? = null
    private var room: String = ""

    fun setRoom(code: String) {
        if (code == room && listener != null) return
        room = code
        stop()
        val info = NsdServiceInfo().apply {
            serviceName = "GyroGolf TV"
            serviceType = SERVICE_TYPE
            port = this@TvDiscovery.port
            setAttribute("room", code)
        }
        val l = object : NsdManager.RegistrationListener {
            override fun onServiceRegistered(info: NsdServiceInfo) { Log.i(TAG, "registered ${info.serviceName}") }
            override fun onRegistrationFailed(info: NsdServiceInfo, error: Int) { Log.w(TAG, "register failed $error") }
            override fun onServiceUnregistered(info: NsdServiceInfo) {}
            override fun onUnregistrationFailed(info: NsdServiceInfo, error: Int) {}
        }
        listener = l
        try { nsd.registerService(info, NsdManager.PROTOCOL_DNS_SD, l) } catch (e: Exception) { Log.w(TAG, "nsd", e) }
    }

    fun stop() {
        listener?.let { try { nsd.unregisterService(it) } catch (_: Exception) {} }
        listener = null
    }

    companion object {
        const val SERVICE_TYPE = "_gyrogolf._tcp."
        private const val TAG = "GyroGolfNsd"

        /** Best LAN IPv4 address of this device (Wi-Fi or Ethernet). */
        fun lanAddress(): String {
            val candidates = NetworkInterface.getNetworkInterfaces().toList()
                .filter { it.isUp && !it.isLoopback && !it.isVirtual }
                .flatMap { nif -> nif.inetAddresses.toList().filterIsInstance<Inet4Address>().map { nif.name to it } }
                .filter { (_, a) -> a.isSiteLocalAddress }
            val best = candidates.firstOrNull { (n, _) -> n.startsWith("wlan") || n.startsWith("eth") } ?: candidates.firstOrNull()
            return best?.second?.hostAddress ?: "0.0.0.0"
        }
    }
}
