package app.gyrogolf.phone

import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith

/** Android's real sensor service, on an emulator or phone. */
@RunWith(AndroidJUnit4::class)
class MotionSensorsTest {
    @Test
    fun samplesStayCompleteWhileTheGameStutters() {
        val sensors = MotionSensors(InstrumentationRegistry.getInstrumentation().targetContext)
        assertTrue("no gyroscope", sensors.available)
        sensors.start()
        val times = ArrayList<Double>()
        repeat(20) { frame ->
            Thread.sleep(if (frame % 4 == 3) 500 else 16)
            val rows = sensors.queue.take()
            for (r in rows.indices step MotionQueue.STRIDE) times.add(rows[r])
        }
        sensors.stop()
        val gaps = times.zipWithNext { a, b -> b - a }
        println("${times.size} samples, gaps ${gaps.min()} to ${gaps.max()} ms")
        assertTrue("only ${times.size} samples", times.size > 100)
        assertTrue("out of order", gaps.all { it > 0 })
        // The emulator's sensor isn't exactly regular, but a lost batch would leave a gap of many samples.
        val usual = gaps.sorted()[gaps.size / 2]
        assertTrue("gap of ${gaps.max()} ms, usually $usual", gaps.max() < usual * 10)
    }

    @Test
    fun canStartAgainAfterStopping() {
        val sensors = MotionSensors(InstrumentationRegistry.getInstrumentation().targetContext)
        repeat(3) {
            sensors.queue.clear()
            sensors.start()
            Thread.sleep(300)
            sensors.stop()
            assertTrue(sensors.queue.take().isNotEmpty())
        }
    }
}
