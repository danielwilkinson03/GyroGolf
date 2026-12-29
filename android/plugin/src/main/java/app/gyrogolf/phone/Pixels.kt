package app.gyrogolf.phone

/** Turns the game's pictures and sound into what the phone's encoders take. Plain arithmetic, so it is tested without a phone. */
object Pixels {
    /**
     * RGBA to the brightness (y) and colour (u, v) planes of HD video: BT.709, limited range. u and v
     * hold one value for each 2 by 2 block. Width and height must be even.
     */
    fun toYuv(rgba: ByteArray, width: Int, height: Int, y: ByteArray, u: ByteArray, v: ByteArray) {
        var at = 0
        var out = 0
        repeat(height * width) {
            val r = rgba[at].toInt() and 255
            val g = rgba[at + 1].toInt() and 255
            val b = rgba[at + 2].toInt() and 255
            // Weights times 65536.
            y[out++] = ((11966 * r + 40254 * g + 4064 * b + 32768 shr 16) + 16).toByte()
            at += 4
        }
        val stride = width * 4
        out = 0
        for (row in 0 until height step 2) {
            var a = row * stride
            for (column in 0 until width step 2) {
                val r = sum(rgba, a, stride)
                val g = sum(rgba, a + 1, stride)
                val b = sum(rgba, a + 2, stride)
                // The sums are four pixels each, hence 18 bits instead of 16.
                u[out] = ((-6596 * r - 22189 * g + 28785 * b + 131072 shr 18) + 128).toByte()
                v[out++] = ((28785 * r - 26145 * g - 2640 * b + 131072 shr 18) + 128).toByte()
                a += 8
            }
        }
    }

    private fun sum(p: ByteArray, at: Int, stride: Int) =
        (p[at].toInt() and 255) + (p[at + 4].toInt() and 255) + (p[at + stride].toInt() and 255) + (p[at + stride + 4].toInt() and 255)

    /** One sample from -1..1 to 16 bits; louder than that is cut off. */
    fun toShort(sample: Float): Short = (sample.coerceIn(-1f, 1f) * 32767f).toInt().toShort()
}
