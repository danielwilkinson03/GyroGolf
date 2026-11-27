package app.gyrogolf.phone

import android.util.Log
import app.gyrogolf.common.StreamProtocol
import org.json.JSONObject
import java.io.BufferedInputStream
import java.io.BufferedOutputStream
import java.io.DataInputStream
import java.io.DataOutputStream
import java.net.InetSocketAddress
import java.net.Socket
import java.util.concurrent.LinkedBlockingQueue
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicLong

/**
 * TCP link to the TV screen (see [StreamProtocol]). Keeps reconnecting while hosting, never blocks the
 * encoder: if the network falls behind, queued frames are dropped and a key frame is requested.
 */
class StreamSender(
    private val host: String,
    private val port: Int,
    private val hello: JSONObject,
    private val onTvHello: (JSONObject) -> Unit,
    private val onNeedKey: () -> Unit,
    private val onState: (String) -> Unit,
) {
    private val queue = LinkedBlockingQueue<StreamProtocol.Packet>()
    private val queuedBytes = AtomicLong(0)
    @Volatile private var running = true
    @Volatile private var socket: Socket? = null
    @Volatile private var connected = false
    @Volatile private var dropping = false
    @Volatile var config: ByteArray? = null
    @Volatile var tvStats: JSONObject? = null
        private set
    @Volatile var rttMs = -1L
        private set
    // stats since last read
    private val sentFrames = AtomicLong(0)
    private val sentBytes = AtomicLong(0)
    private val droppedFrames = AtomicLong(0)
    private var bestRtt = Long.MAX_VALUE
    private var rttSamples = 0

    /** Connect once (blocking); returns the TV's hello or throws. Then keeps the link up in the background. */
    fun connectFirst(): JSONObject {
        val tv = openSocket()
        Thread({ writeLoop() }, "stream-write").start()
        Thread({ pingLoop() }, "stream-ping").start()
        return tv
    }

    private fun openSocket(): JSONObject {
        val s = Socket()
        s.tcpNoDelay = true
        s.sendBufferSize = 1 shl 20
        s.connect(InetSocketAddress(host, port), 4000)
        val out = DataOutputStream(BufferedOutputStream(s.getOutputStream(), 1 shl 16))
        val inp = DataInputStream(BufferedInputStream(s.getInputStream()))
        StreamProtocol.writeHello(out, hello.toString())
        s.soTimeout = 5000
        val tv = JSONObject(StreamProtocol.readHello(inp))
        s.soTimeout = 0
        socket = s
        outStream = out
        connected = true
        bestRtt = Long.MAX_VALUE; rttSamples = 0
        onTvHello(tv)
        config?.let { send(StreamProtocol.CONFIG, 0, it) }
        dropping = true // nothing but a fresh key frame is useful to a new decoder
        onNeedKey()
        Thread({ readLoop(s, inp) }, "stream-read").start()
        onState("streaming")
        return tv
    }

    @Volatile private var outStream: DataOutputStream? = null

    /** Encoded video from the encoder thread. */
    fun sendVideo(type: Int, ptsUs: Long, data: ByteArray) {
        if (type == StreamProtocol.CONFIG) { config = data; send(type, ptsUs, data); return }
        if (!connected) return
        if (type == StreamProtocol.KEYFRAME) dropping = false
        // More than ~0.5 s of video waiting: the Wi-Fi can't keep up. Drop, and restart from a key frame.
        if (queuedBytes.get() > 1_200_000 && type == StreamProtocol.FRAME) {
            if (!dropping) { dropping = true; onNeedKey() }
        }
        if (dropping && type == StreamProtocol.FRAME) { droppedFrames.incrementAndGet(); return }
        send(type, ptsUs, data)
    }

    private fun send(type: Int, t: Long, data: ByteArray) {
        queuedBytes.addAndGet(data.size.toLong())
        queue.offer(StreamProtocol.Packet(type, t, data))
    }

    private fun writeLoop() {
        while (running) {
            val p = queue.poll(200, TimeUnit.MILLISECONDS) ?: continue
            queuedBytes.addAndGet(-p.data.size.toLong())
            val out = outStream
            if (!connected || out == null) continue
            try {
                StreamProtocol.write(out, p.type, p.timeUs, p.data)
                if (queue.isEmpty()) out.flush()
                if (p.type == StreamProtocol.FRAME || p.type == StreamProtocol.KEYFRAME) { sentFrames.incrementAndGet(); sentBytes.addAndGet(p.data.size.toLong()) }
            } catch (e: Exception) { lost("write: ${e.message}") }
        }
    }

    private fun readLoop(s: Socket, inp: DataInputStream) {
        try {
            while (running && socket === s) {
                val p = StreamProtocol.read(inp)
                when (p.type) {
                    StreamProtocol.PONG -> {
                        val now = StreamProtocol.nowUs()
                        val rtt = now - p.timeUs
                        val tvUs = JSONObject(p.data.decodeToString()).optLong("tvUs")
                        rttMs = rtt / 1000
                        // Clock offset from the lowest-latency ping (least queueing).
                        if (rtt < bestRtt || ++rttSamples > 20) {
                            bestRtt = rtt; rttSamples = 0
                            val offset = tvUs - (p.timeUs + rtt / 2)
                            send(StreamProtocol.CLOCK, now, JSONObject().put("offsetUs", offset).toString().toByteArray())
                        }
                    }
                    StreamProtocol.STATS -> tvStats = runCatching { JSONObject(p.data.decodeToString()) }.getOrNull()
                    StreamProtocol.NEED_KEY -> onNeedKey()
                    StreamProtocol.BYE -> { lost("TV closed the stream"); return }
                }
            }
        } catch (e: Exception) { if (socket === s) lost("read: ${e.message}") }
    }

    private fun pingLoop() {
        while (running) {
            Thread.sleep(1000)
            if (connected) send(StreamProtocol.PING, StreamProtocol.nowUs(), ByteArray(0))
            else {
                // Keep trying to get the TV back (it may have restarted or the Wi-Fi blipped).
                try { openSocket(); Log.i(TAG, "reconnected to the TV") } catch (e: Exception) { Thread.sleep(1000) }
            }
        }
    }

    @Synchronized private fun lost(why: String) {
        if (!connected) return
        connected = false
        Log.i(TAG, "TV link lost: $why")
        runCatching { socket?.close() }
        socket = null; outStream = null
        queue.clear(); queuedBytes.set(0)
        tvStats = null
        onState("reconnecting")
    }

    val isConnected get() = connected

    /** Stats since the last call: {sentFps, kbps, dropped, queuedKb, rttMs}. */
    fun takeStats(seconds: Double): JSONObject = JSONObject()
        .put("sentFps", Math.round(sentFrames.getAndSet(0) / seconds))
        .put("kbps", Math.round(sentBytes.getAndSet(0) * 8 / 1000 / seconds))
        .put("dropped", droppedFrames.getAndSet(0))
        .put("queuedKb", queuedBytes.get() / 1024)
        .put("rttMs", rttMs)

    fun close() {
        running = false
        runCatching { outStream?.let { StreamProtocol.write(it, StreamProtocol.BYE, 0, ByteArray(0)); it.flush() } }
        connected = false
        runCatching { socket?.close() }
    }

    companion object { private const val TAG = "GyroGolfStream" }
}
