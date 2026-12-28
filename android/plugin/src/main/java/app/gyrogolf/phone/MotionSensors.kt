package app.gyrogolf.phone

import android.content.Context
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.os.Handler
import android.os.HandlerThread
import android.os.Process

/** Reads the gyroscope and accelerometer on a thread of its own, so drawing can't hold them up. */
class MotionSensors(context: Context) : SensorEventListener {
    val queue = MotionQueue()

    private val manager = context.getSystemService(SensorManager::class.java)
    private val gyroscope: Sensor? = manager.getDefaultSensor(Sensor.TYPE_GYROSCOPE)
    private val accelerometer: Sensor? = manager.getDefaultSensor(Sensor.TYPE_ACCELEROMETER)
    private var thread: HandlerThread? = null

    val available get() = gyroscope != null

    @Synchronized
    fun start() {
        if (thread != null || gyroscope == null) return
        val t = HandlerThread("motion", Process.THREAD_PRIORITY_URGENT_DISPLAY)
        t.start()
        thread = t
        val handler = Handler(t.looper)
        accelerometer?.let { manager.registerListener(this, it, PERIOD_US, handler) }
        manager.registerListener(this, gyroscope, PERIOD_US, handler)
    }

    @Synchronized
    fun stop() {
        manager.unregisterListener(this)
        thread?.quitSafely()
        thread = null
    }

    override fun onSensorChanged(event: SensorEvent) {
        val v = event.values
        if (event.sensor.type == Sensor.TYPE_GYROSCOPE) {
            queue.addGyro(event.timestamp, v[0], v[1], v[2])
        } else {
            queue.addAcceleration(v[0], v[1], v[2])
        }
    }

    override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) {}

    companion object {
        /** 200 a second: the fastest Android allows without a further permission. */
        const val PERIOD_US = 5_000
    }
}
