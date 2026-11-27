package app.gyrogolf.phone

import app.gyrogolf.common.StreamProtocol
import org.json.JSONObject
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.DataInputStream
import java.io.DataOutputStream
import java.net.ServerSocket
import java.util.concurrent.atomic.AtomicInteger
import java.util.concurrent.atomic.AtomicLong

/**
 * Build 8 regression: a TV whose Wi-Fi carries far less than the encoder produces must not make the
 * phone queue video without bound (it reached 254 MB and crashed with OutOfMemoryError).
 */
class StreamSenderTest {
    @Test
    fun slowTvKeepsQueueBoundedAndAsksForKeyFrames() {
        val server = ServerSocket(0)
        val received = AtomicLong(0)
        Thread {
            server.accept().use { s ->
                s.receiveBufferSize = 32 * 1024
                val inp = DataInputStream(s.getInputStream())
                val out = DataOutputStream(s.getOutputStream())
                StreamProtocol.readHello(inp)
                StreamProtocol.writeHello(out, JSONObject().put("name", "slow TV").put("w", 1920).put("h", 1080).toString())
                val buf = ByteArray(8 * 1024)
                try {
                    while (true) { // ~1 Mbit/s: a hopeless link
                        val n = inp.read(buf); if (n < 0) break
                        received.addAndGet(n.toLong()); Thread.sleep(60)
                    }
                } catch (_: Exception) {}
            }
        }.start()

        val keyRequests = AtomicInteger(0)
        val sender = StreamSender("127.0.0.1", server.localPort, JSONObject().put("name", "test"),
            onTvHello = {}, onNeedKey = { keyRequests.incrementAndGet() }, onState = {})
        sender.connectFirst()
        sender.sendVideo(StreamProtocol.CONFIG, 0, ByteArray(40))
        var maxQueued = 0L
        val frame = ByteArray(60_000) // 60 KB frames at 30 fps ≈ 14 Mbit/s
        for (i in 0 until 120) {
            sender.sendVideo(if (i % 30 == 0) StreamProtocol.KEYFRAME else StreamProtocol.FRAME, i * 33_333L, frame)
            maxQueued = maxOf(maxQueued, sender.takeStats(1.0).getLong("queuedKb") * 1024)
            Thread.sleep(33)
        }
        sender.close()
        server.close()
        println("max queued ${maxQueued / 1024} KB, received ${received.get() / 1024} KB, key requests ${keyRequests.get()}")
        assertTrue("queue stayed bounded (${maxQueued / 1024} KB)", maxQueued <= StreamSender.MAX_QUEUED_BYTES + 2 * frame.size)
        assertTrue("asked the encoder for key frames", keyRequests.get() >= 2)
    }
}
