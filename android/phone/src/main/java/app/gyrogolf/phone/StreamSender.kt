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
import java.util.concurrent.LinkedBlockingDeque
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
    /** Other packets from the TV (course library). */
    private val onPacket: (StreamProtocol.Packet) -> Unit = {},
) {
    // Bounded by design: at most MAX_QUEUED_BYTES of video waits here. Control packets jump the queue.
    private val queue = LinkedBlockingDeque<StreamProtocol.Packet>()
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
        // Small kernel buffer: when the Wi-Fi can't keep up we find out (and drop) within ~0.1 s, instead
        // of seconds of video piling up in the socket (build 8: 13–50 s round trips).
        s.sendBufferSize = 128 * 1024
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
        send(StreamProtocol.COURSE_LIST_REQ, 0, ByteArray(0)) // share the TV's course library
        onState("streaming")
        return tv
    }

    @Volatile private var outStream: DataOutputStream? = null

    /** Encoded video from the encoder thread. Never blocks and never queues more than a few frames. */
    fun sendVideo(type: Int, ptsUs: Long, data: ByteArray) {
        if (type == StreamProtocol.CONFIG) { config = data; send(type, ptsUs, data); return }
        if (!connected) return
        if (type == StreamProtocol.KEYFRAME) {
            // A key frame makes everything still waiting useless: replace it.
            if (queuedBytes.get() > MAX_QUEUED_BYTES / 2) dropQueuedVideo()
            dropping = false
        } else if (dropping || queuedBytes.get() + data.size > MAX_QUEUED_BYTES) {
            // The link is behind: skip frames until the next key frame (which we ask for now).
            if (!dropping) { dropping = true; congestion.incrementAndGet(); onNeedKey() }
            droppedFrames.incrementAndGet()
            return
        }
        send(type, ptsUs, data)
    }

    private fun dropQueuedVideo() {
        val it = queue.iterator()
        while (it.hasNext()) {
            val p = it.next()
            if (p.type == StreamProtocol.FRAME || p.type == StreamProtocol.KEYFRAME) {
                it.remove(); queuedBytes.addAndGet(-p.data.size.toLong()); droppedFrames.incrementAndGet()
            }
        }
    }

    private fun send(type: Int, t: Long, data: ByteArray) {
        queuedBytes.addAndGet(data.size.toLong())
        val p = StreamProtocol.Packet(type, t, data)
        // Pings and clock sync go first so round-trip times measure the network, not our queue.
        if (type == StreamProtocol.PING || type == StreamProtocol.CLOCK || type == StreamProtocol.CONFIG || type >= StreamProtocol.COURSE_LIST_REQ) queue.offerFirst(p) else queue.offer(p)
    }

    /** A small request to the TV (course library). */
    fun request(type: Int, data: ByteArray = ByteArray(0)) { if (connected) send(type, 0, data) }

    /** Times the link fell behind since the last call (drives the adaptive bitrate). */
    private val congestion = AtomicLong(0)
    fun takeCongestion() = congestion.getAndSet(0)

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
                    else -> onPacket(p)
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
        .put("congestion", congestion.get())
        .put("rttMs", rttMs)

    fun close() {
        running = false
        runCatching { outStream?.let { StreamProtocol.write(it, StreamProtocol.BYE, 0, ByteArray(0)); it.flush() } }
        connected = false
        runCatching { socket?.close() }
    }

    companion object {
        private const val TAG = "GyroGolfStream"
        /** ~4 frames at 8 Mbps / 30 fps. */
        const val MAX_QUEUED_BYTES = 160_000L
    }
}
