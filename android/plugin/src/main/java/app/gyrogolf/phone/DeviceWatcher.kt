package app.gyrogolf.phone

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.os.BatteryManager
import android.os.PowerManager

/** thermal: 0 (cool) to 6 (shutting down), as in PowerManager. battery: percent. */
data class DeviceState(val thermal: Int, val battery: Int, val charging: Boolean, val powerSaver: Boolean)

/** Heat, battery and power saver, reported only when one of them changes. */
class DeviceWatcher(private val context: Context, private val onChange: (DeviceState) -> Unit) {
    var state = DeviceState(0, 100, false, false)
        private set

    private val power = context.getSystemService(PowerManager::class.java)
    private val heatListener = PowerManager.OnThermalStatusChangedListener { update(state.copy(thermal = it)) }

    private val receiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) = read(intent)
    }

    fun start() {
        val filter = IntentFilter(Intent.ACTION_BATTERY_CHANGED)
        filter.addAction(PowerManager.ACTION_POWER_SAVE_MODE_CHANGED)
        // Registering returns the current battery state at once.
        context.registerReceiver(receiver, filter)?.let { read(it) }
        power.addThermalStatusListener(context.mainExecutor, heatListener)
    }

    fun stop() {
        context.unregisterReceiver(receiver)
        power.removeThermalStatusListener(heatListener)
    }

    private fun read(intent: Intent) {
        var next = state.copy(powerSaver = power.isPowerSaveMode)
        if (intent.action == Intent.ACTION_BATTERY_CHANGED) {
            val level = intent.getIntExtra(BatteryManager.EXTRA_LEVEL, 100)
            val scale = intent.getIntExtra(BatteryManager.EXTRA_SCALE, 100).coerceAtLeast(1)
            val plugged = intent.getIntExtra(BatteryManager.EXTRA_PLUGGED, 0) != 0
            next = next.copy(battery = level * 100 / scale, charging = plugged)
        }
        update(next)
    }

    private fun update(next: DeviceState) {
        if (next == state) return
        state = next
        onChange(next)
    }
}
