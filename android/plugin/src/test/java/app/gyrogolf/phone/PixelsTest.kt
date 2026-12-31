package app.gyrogolf.phone

import org.junit.Assert.assertEquals
import org.junit.Test

class PixelsTest {
    private fun yuvOf(r: Int, g: Int, b: Int): List<Int> {
        val rgba = ByteArray(16)
        for (i in 0 until 4) {
            rgba[i * 4] = r.toByte(); rgba[i * 4 + 1] = g.toByte(); rgba[i * 4 + 2] = b.toByte(); rgba[i * 4 + 3] = -1
        }
        val y = ByteArray(4); val u = ByteArray(1); val v = ByteArray(1)
        Pixels.toYuv(rgba, 2, 2, y, u, v)
        assertEquals(1, y.toSet().size)
        return listOf(y[0], u[0], v[0]).map { it.toInt() and 255 }
    }

    @Test fun knownColours() { // from the BT.709 standard
        assertEquals(listOf(16, 128, 128), yuvOf(0, 0, 0))
        assertEquals(listOf(235, 128, 128), yuvOf(255, 255, 255))
        assertEquals(listOf(63, 102, 240), yuvOf(255, 0, 0))
        assertEquals(listOf(173, 42, 26), yuvOf(0, 255, 0))
        assertEquals(listOf(32, 240, 118), yuvOf(0, 0, 255))
    }

    @Test fun everyPixelLandsInItsPlace() {
        val w = 6; val h = 4
        val rgba = ByteArray(w * h * 4) { if (it / 4 == 2 * w + 3) -1 else 0 }
        val y = ByteArray(w * h); val u = ByteArray(6); val v = ByteArray(6)
        Pixels.toYuv(rgba, w, h, y, u, v)
        assertEquals(listOf(2 * w + 3), y.indices.filter { y[it].toInt() != 16 })
    }

    @Test fun loudSoundIsCutOffNotWrappedRound() {
        assertEquals(32767.toShort(), Pixels.toShort(1.7f))
        assertEquals((-32767).toShort(), Pixels.toShort(-3f))
        assertEquals(0.toShort(), Pixels.toShort(0f))
    }
}
