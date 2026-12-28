package app.gyrogolf.phone

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Test
import kotlin.concurrent.thread

class MotionQueueTest {
    /** A sensor that never waits against a game that keeps stuttering, up to a third of a second. */
    @Test
    fun nothingIsLostOrReorderedWhileTheGameStutters() {
        val queue = MotionQueue()
        val total = 1_000_000
        val sensor = thread {
            for (i in 0 until total) {
                queue.addGyro(i * 5_000_000L, i.toFloat(), 0f, 0f)
                if (i % 1000 == 0) Thread.sleep(1)
            }
        }
        var next = 0
        var frame = 0
        while (next < total) {
            val rows = queue.take()
            assertEquals(0, rows.size % MotionQueue.STRIDE)
            for (r in rows.indices step MotionQueue.STRIDE) {
                assertEquals(next * 5.0, rows[r], 0.0)
                assertEquals(next.toDouble(), rows[r + 1], 0.0)
                next++
            }
            Thread.sleep(if (frame++ % 10 == 9) 333 else 16)
        }
        sensor.join()
        assertEquals(0, queue.take().size)
    }

    @Test
    fun eachRowCarriesTheNewestAcceleration() {
        val queue = MotionQueue()
        queue.addGyro(1_000_000, 1f, 2f, 3f)
        queue.addAcceleration(4f, 5f, 6f)
        queue.addGyro(6_000_000, 7f, 8f, 9f)
        assertArrayEquals(
            doubleArrayOf(1.0, 1.0, 2.0, 3.0, 0.0, 0.0, 0.0, 6.0, 7.0, 8.0, 9.0, 4.0, 5.0, 6.0),
            queue.take(), 0.0,
        )
    }

    @Test
    fun timeStaysExactAfterWeeksWithoutARestart() {
        val queue = MotionQueue()
        val month = 30L * 24 * 3600 * 1_000_000_000
        queue.addGyro(month, 0f, 0f, 0f)
        queue.addGyro(month + 5_000_000, 0f, 0f, 0f)
        val rows = queue.take()
        assertEquals(5.0, rows[MotionQueue.STRIDE] - rows[0], 1e-6)
    }
}
