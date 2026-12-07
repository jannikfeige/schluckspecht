package de.schluckspecht.heading_sensor

import android.content.Context
import android.hardware.GeomagneticField
import android.hardware.display.DisplayManager
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.os.SystemClock
import android.view.Display
import android.view.Surface
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import kotlin.math.atan2

/**
 * Liefert die Richtung, in die das Handy zeigt, in Grad ab Nord.
 *
 * Bevorzugt den fusionierten Rotation-Vector-Sensor (Gyro + Magnetometer +
 * Beschleunigung). Ohne ihn wird aus Beschleunigungssensor und Magnetometer
 * gerechnet. Ist der Standort bekannt, wird die Missweisung herausgerechnet,
 * damit sich die Richtung auf geografisch Nord bezieht – wie die Peilung zum Ziel.
 */
class HeadingSensorPlugin :
    FlutterPlugin,
    EventChannel.StreamHandler,
    MethodChannel.MethodCallHandler,
    SensorEventListener {

    private var eventChannel: EventChannel? = null
    private var methodChannel: MethodChannel? = null
    private var sensorManager: SensorManager? = null
    private var display: Display? = null
    private var rotationSensor: Sensor? = null
    private var accelerometer: Sensor? = null
    private var magnetometer: Sensor? = null
    private var sink: EventChannel.EventSink? = null
    private var listening = false

    private val rotationMatrix = FloatArray(9)
    private var gravity: FloatArray? = null
    private var geomagnetic: FloatArray? = null
    private var declination: Float? = null
    private var magneticAccuracyStatus = -1
    private var rotationVectorAccuracyDeg = -1.0
    private var lastEmitAt = 0L

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        val manager =
            binding.applicationContext.getSystemService(Context.SENSOR_SERVICE) as? SensorManager
        sensorManager = manager
        display = (binding.applicationContext.getSystemService(Context.DISPLAY_SERVICE) as? DisplayManager)
            ?.getDisplay(Display.DEFAULT_DISPLAY)
        rotationSensor = manager?.getDefaultSensor(Sensor.TYPE_ROTATION_VECTOR)
        accelerometer = manager?.getDefaultSensor(Sensor.TYPE_ACCELEROMETER)
        magnetometer = manager?.getDefaultSensor(Sensor.TYPE_MAGNETIC_FIELD)

        eventChannel = EventChannel(binding.binaryMessenger, EVENTS_CHANNEL).also {
            it.setStreamHandler(this)
        }
        methodChannel = MethodChannel(binding.binaryMessenger, METHODS_CHANNEL).also {
            it.setMethodCallHandler(this)
        }
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        stopSensors()
        sink = null
        eventChannel?.setStreamHandler(null)
        methodChannel?.setMethodCallHandler(null)
        eventChannel = null
        methodChannel = null
        sensorManager = null
        display = null
    }

    // region EventChannel.StreamHandler

    override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
        if (!isAvailable()) {
            events.error("UNAVAILABLE", "Dieses Gerät hat keinen Kompass.", null)
            return
        }
        sink = events
        startSensors()
    }

    override fun onCancel(arguments: Any?) {
        stopSensors()
        sink = null
    }

    // endregion

    // region MethodChannel.MethodCallHandler

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "isAvailable" -> result.success(isAvailable())
            "updateLocation" -> {
                val latitude = call.argument<Number>("latitude")?.toDouble()
                val longitude = call.argument<Number>("longitude")?.toDouble()
                val altitude = call.argument<Number>("altitude")?.toDouble() ?: 0.0
                if (latitude == null || longitude == null) {
                    result.error("ARGS", "latitude und longitude fehlen", null)
                    return
                }
                val field = GeomagneticField(
                    latitude.toFloat(),
                    longitude.toFloat(),
                    altitude.toFloat(),
                    System.currentTimeMillis(),
                )
                declination = field.declination
                result.success(field.declination.toDouble())
            }
            else -> result.notImplemented()
        }
    }

    // endregion

    private fun isAvailable(): Boolean =
        rotationSensor != null || (accelerometer != null && magnetometer != null)

    private fun startSensors() {
        val manager = sensorManager ?: return
        if (listening) return
        listening = true
        val rotation = rotationSensor
        if (rotation != null) {
            manager.registerListener(this, rotation, SensorManager.SENSOR_DELAY_GAME)
        } else {
            accelerometer?.let {
                manager.registerListener(this, it, SensorManager.SENSOR_DELAY_GAME)
            }
        }
        // Das Magnetometer liefert immer den Kalibrierungsstatus mit.
        magnetometer?.let { manager.registerListener(this, it, SensorManager.SENSOR_DELAY_GAME) }
    }

    private fun stopSensors() {
        if (!listening) return
        listening = false
        sensorManager?.unregisterListener(this)
        gravity = null
        geomagnetic = null
    }

    // region SensorEventListener

    override fun onAccuracyChanged(sensor: Sensor, accuracy: Int) {
        if (sensor.type == Sensor.TYPE_MAGNETIC_FIELD) {
            magneticAccuracyStatus = accuracy
        }
    }

    override fun onSensorChanged(event: SensorEvent) {
        when (event.sensor.type) {
            Sensor.TYPE_ROTATION_VECTOR -> {
                // Einige alte Samsung-Geräte werfen bei mehr als 4 Werten.
                val values = if (event.values.size > 4) event.values.copyOf(4) else event.values
                SensorManager.getRotationMatrixFromVector(rotationMatrix, values)
                // values[4] = geschätzte Richtungsgenauigkeit in Radiant (-1 = unbekannt).
                rotationVectorAccuracyDeg =
                    if (event.values.size > 4 && event.values[4] >= 0f) {
                        Math.toDegrees(event.values[4].toDouble())
                    } else {
                        -1.0
                    }
                emitHeading()
            }
            Sensor.TYPE_ACCELEROMETER -> {
                gravity = lowPass(event.values, gravity)
                updateFromRawSensors()
            }
            Sensor.TYPE_MAGNETIC_FIELD -> {
                magneticAccuracyStatus = event.accuracy
                if (rotationSensor == null) {
                    geomagnetic = lowPass(event.values, geomagnetic)
                    updateFromRawSensors()
                }
            }
        }
    }

    // endregion

    private fun updateFromRawSensors() {
        val g = gravity ?: return
        val m = geomagnetic ?: return
        if (SensorManager.getRotationMatrix(rotationMatrix, null, g, m)) {
            emitHeading()
        }
    }

    private fun emitHeading() {
        val events = sink ?: return
        val now = SystemClock.elapsedRealtime()
        if (now - lastEmitAt < MIN_EMIT_INTERVAL_MS) return

        // rotationMatrix (zeilenweise) bildet Gerätekoordinaten auf Welt (Ost, Nord, oben) ab;
        // Spalte i ist die Geräteachse i in Weltkoordinaten.
        val r = rotationMatrix
        // Welche Geräteachse ist auf dem Bildschirm „oben“? (wie remapCoordinateSystem)
        val (axis, sign) = when (display?.rotation) {
            Surface.ROTATION_90 -> 0 to -1f
            Surface.ROTATION_180 -> 1 to -1f
            Surface.ROTATION_270 -> 0 to 1f
            else -> 1 to 1f
        }
        val upEast = sign * r[axis]
        val upNorth = sign * r[3 + axis]
        val upUp = sign * r[6 + axis]
        // Handy gedanklich auf kürzestem Weg waagerecht legen und dann ablesen, wohin die
        // Bildschirm-Oberkante zeigt. Flach: Oberkante; aufrecht: Kamera-Rückseite;
        // seitliches Kippen verfälscht nichts.
        val lift = 1f + r[8] // 0 = Bildschirm zeigt genau nach unten
        val east: Float
        val north: Float
        if (lift > 0.1f) {
            val k = upUp / lift
            east = upEast - k * r[2]
            north = upNorth - k * r[5]
        } else {
            east = upEast
            north = upNorth
        }
        if (east * east + north * north < 1e-4f) return

        var heading = Math.toDegrees(atan2(east.toDouble(), north.toDouble()))
        val decl = declination
        if (decl != null) heading += decl
        heading = ((heading % 360.0) + 360.0) % 360.0

        lastEmitAt = now
        events.success(
            mapOf<String, Any>(
                "heading" to heading,
                "accuracy" to accuracyDegrees(),
                "trueNorth" to (decl != null),
            ),
        )
    }

    private fun accuracyDegrees(): Double {
        if (rotationVectorAccuracyDeg >= 0) return rotationVectorAccuracyDeg
        return when (magneticAccuracyStatus) {
            SensorManager.SENSOR_STATUS_ACCURACY_HIGH -> 10.0
            SensorManager.SENSOR_STATUS_ACCURACY_MEDIUM -> 20.0
            SensorManager.SENSOR_STATUS_ACCURACY_LOW -> 40.0
            SensorManager.SENSOR_STATUS_UNRELIABLE -> 90.0
            else -> -1.0
        }
    }

    private fun lowPass(input: FloatArray, previous: FloatArray?): FloatArray {
        if (previous == null) return input.copyOf(3)
        for (i in 0 until 3) {
            previous[i] += LOW_PASS_ALPHA * (input[i] - previous[i])
        }
        return previous
    }

    private companion object {
        const val EVENTS_CHANNEL = "de.schluckspecht/heading/events"
        const val METHODS_CHANNEL = "de.schluckspecht/heading/methods"
        const val MIN_EMIT_INTERVAL_MS = 30L
        const val LOW_PASS_ALPHA = 0.25f
    }
}
