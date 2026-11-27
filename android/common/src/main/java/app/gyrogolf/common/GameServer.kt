package app.gyrogolf.common

import android.util.Log
import org.java_websocket.WebSocket
import org.java_websocket.handshake.ClientHandshake
import org.java_websocket.server.WebSocketServer
import java.net.InetSocketAddress
import java.net.ServerSocket
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.atomic.AtomicInteger

/**
 * Plain ws:// server on the LAN that the phone controllers connect to. It is a dumb pipe: every
 * frame goes to the page's room logic (shared/rooms.js), which decides what to send back.
 */
/** Receives socket events; [hook] is called from server threads. */
fun interface ServerHooks { fun hook(name: String, vararg args: Any) }

class GameServer(private val hooks: ServerHooks) {
    var port = DEFAULT_PORT
        private set
    private val clients = ConcurrentHashMap<Int, WebSocket>()
    private val ids = AtomicInteger(0)
    private var ws: WebSocketServer? = null

    fun startOnFreePort() {
        port = (DEFAULT_PORT until DEFAULT_PORT + 10).firstOrNull { free(it) } ?: DEFAULT_PORT
        val s = object : WebSocketServer(InetSocketAddress(port)) {
            override fun onOpen(conn: WebSocket, handshake: ClientHandshake) {
                if (clients.size >= MAX_CLIENTS) { conn.close(1013, "Too many connections"); return }
                val id = ids.incrementAndGet()
                conn.setAttachment(id)
                clients[id] = conn
                hooks.hook("onClientOpen", id)
            }

            override fun onClose(conn: WebSocket, code: Int, reason: String?, remote: Boolean) {
                val id = conn.getAttachment<Int>() ?: return
                clients.remove(id)
                hooks.hook("onClientClose", id)
            }

            override fun onMessage(conn: WebSocket, message: String) {
                val id = conn.getAttachment<Int>() ?: return
                if (message.length > 64_000) return
                hooks.hook("onClientMessage", id, message)
            }

            override fun onError(conn: WebSocket?, ex: Exception) { Log.w(TAG, "socket error", ex) }
            override fun onStart() { Log.i(TAG, "listening on $port") }
        }
        s.isReuseAddr = true
        s.connectionLostTimeout = 20
        s.start()
        ws = s
    }

    fun send(id: Int, text: String) {
        clients[id]?.let { if (it.isOpen) it.send(text) }
    }

    fun close(id: Int) { clients[id]?.close() }

    fun closeAll() {
        if (clients.isNotEmpty()) Log.i(TAG, "page reloaded: closing ${clients.size} phone connection(s) so they rejoin")
        for (c in clients.values) c.close(1012, "Game page reloaded")
    }

    fun shutdown() {
        try { ws?.stop(500) } catch (e: Exception) { Log.w(TAG, "stop", e) }
    }

    private fun free(p: Int) = try { ServerSocket(p).use { true } } catch (e: Exception) { false }

    companion object {
        const val DEFAULT_PORT = 8765
        const val MAX_CLIENTS = 16
        private const val TAG = "GyroGolfServer"
    }
}
