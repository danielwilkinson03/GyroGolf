package app.gyrogolf.phone

/**
 * Holds motion rows between the sensor thread and the game, however long the game takes to ask.
 * One row per gyroscope sample: t_ms, gyro x y z (rad/s), newest acceleration x y z (m/s²).
 */
class MotionQueue {
    private var rows = DoubleArray(STRIDE * 512)
    private var used = 0
    private val acceleration = DoubleArray(3)

    @Synchronized
    fun addAcceleration(x: Float, y: Float, z: Float) {
        acceleration[0] = x.toDouble()
        acceleration[1] = y.toDouble()
        acceleration[2] = z.toDouble()
    }

    @Synchronized
    fun addGyro(timestampNs: Long, x: Float, y: Float, z: Float) {
        if (used == rows.size) rows = rows.copyOf(rows.size * 2)
        rows[used] = timestampNs / 1e6
        rows[used + 1] = x.toDouble()
        rows[used + 2] = y.toDouble()
        rows[used + 3] = z.toDouble()
        acceleration.copyInto(rows, used + 4)
        used += STRIDE
    }

    /** Everything since the last call, in order. */
    @Synchronized
    fun take(): DoubleArray = rows.copyOf(used).also { used = 0 }

    @Synchronized
    fun clear() {
        used = 0
        acceleration.fill(0.0)
    }

    companion object {
        const val STRIDE = 7
    }
}
