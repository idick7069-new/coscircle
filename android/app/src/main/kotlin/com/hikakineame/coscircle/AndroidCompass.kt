package com.hikakineame.coscircle

import android.content.Context
import android.os.Handler
import android.os.Looper
import com.google.android.gms.location.DeviceOrientationListener
import com.google.android.gms.location.DeviceOrientationRequest
import com.google.android.gms.location.LocationServices
import java.util.concurrent.Executor
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.os.SystemClock
import android.view.Surface
import io.flutter.plugin.common.EventChannel
import kotlin.math.sqrt

internal class AndroidCompass(
    context: Context,
    private val sensors: SensorManager,
    private val displayRotation: () -> Int,
) : SensorEventListener {
    private val fused = LocationServices.getFusedOrientationProviderClient(context)
    private val handler = Handler(Looper.getMainLooper())
    private val executor = Executor { runnable -> handler.post(runnable) }
    private var fusedListener: DeviceOrientationListener? = null
    private var sink: EventChannel.EventSink? = null
    private val primaryTypes = mutableSetOf<Int>()
    private val sources = CompassSources()
    private val projections = mutableMapOf<Int, CompassProjection>()
    private var lastEmission = 0L
    private var lastIssue: String? = null
    private var gravity: FloatArray? = null
    private var magnetic: FloatArray? = null
    private var gravityAt = 0L
    private var magneticAt = 0L
    private var magneticAccuracy = SensorManager.SENSOR_STATUS_UNRELIABLE
    private val rotationTypes = listOf(Sensor.TYPE_ROTATION_VECTOR, Sensor.TYPE_GEOMAGNETIC_ROTATION_VECTOR)

    val available: Boolean
        get() = rotationTypes.any { sensors.getDefaultSensor(it) != null } ||
            (sensors.getDefaultSensor(Sensor.TYPE_ACCELEROMETER) != null && sensors.getDefaultSensor(Sensor.TYPE_MAGNETIC_FIELD) != null)

    fun listen(events: EventChannel.EventSink) { sink = events; start() }
    fun cancel() { sensors.unregisterListener(this); sink = null; reset() }
    fun resume() { if (sink != null) start() }
    fun pause() { sensors.unregisterListener(this); reset(); unavailable("paused") }

    private fun reset() {
        val listener = fusedListener
        fusedListener = null
        if (listener != null) {
            fused.removeOrientationUpdates(listener).addOnFailureListener { /* Native sources remain available. */ }
        }
        primaryTypes.clear(); sources.reset(); projections.clear(); gravity = null; magnetic = null; gravityAt = 0; magneticAt = 0
        magneticAccuracy = SensorManager.SENSOR_STATUS_UNRELIABLE
        lastEmission = 0; lastIssue = null
    }

    private fun start() {
        sensors.unregisterListener(this); reset()
        startFused()
        for (type in rotationTypes) {
            val sensor = sensors.getDefaultSensor(type) ?: continue
            if (sensors.registerListener(this, sensor, SensorManager.SENSOR_DELAY_UI)) {
                primaryTypes.add(type)
            }
        }
        if(primaryTypes.isNotEmpty()) { unavailable("initializing");return }
        val accelerometer = sensors.getDefaultSensor(Sensor.TYPE_ACCELEROMETER)
        val magnetometer = sensors.getDefaultSensor(Sensor.TYPE_MAGNETIC_FIELD)
        if (accelerometer != null && magnetometer != null &&
            sensors.registerListener(this, accelerometer, SensorManager.SENSOR_DELAY_UI) &&
            sensors.registerListener(this, magnetometer, SensorManager.SENSOR_DELAY_UI)) {
            unavailable("initializing")
        } else {
            sensors.unregisterListener(this); unavailable("unsupported")
        }
    }

    private fun startFused() {
        lateinit var listener: DeviceOrientationListener
        listener = DeviceOrientationListener { orientation ->
            if (sink != null && fusedListener === listener) {
                emit(sources.update(fusedCompassSample(
                    orientation.headingDegrees.toDouble(),
                    orientation.headingErrorDegrees.toDouble(),
                    orientation.elapsedRealtimeNs,
                ), SystemClock.elapsedRealtimeNanos()))
            }
        }
        fusedListener = listener
        // A map needs a readable cone, not high-rate AR sensor updates.
        val request = DeviceOrientationRequest.Builder(100_000L).build()
        fused.requestOrientationUpdates(request, executor, listener)
            .addOnSuccessListener {
                // Stop a registration that completed after pause/cancel/restart.
                if (fusedListener !== listener) {
                    fused.removeOrientationUpdates(listener).addOnFailureListener { }
                }
            }
            .addOnFailureListener {
                if (fusedListener === listener) {
                    fusedListener = null
                    emit(sources.invalidate("google_fused", SystemClock.elapsedRealtimeNanos()))
                }
            }
    }

    override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) {
        if (sensor?.type == Sensor.TYPE_MAGNETIC_FIELD) magneticAccuracy = accuracy
        if ((sensor?.type in primaryTypes || sensor?.type == Sensor.TYPE_MAGNETIC_FIELD) && accuracy < SensorManager.SENSOR_STATUS_ACCURACY_MEDIUM) {
            val key=if(primaryTypes.isEmpty())"magnetic_field" else provider(sensor!!.type)
            emit(sources.invalidate(key,SystemClock.elapsedRealtimeNanos()))
        }
    }

    override fun onSensorChanged(event: SensorEvent) {
        if (sink == null) return
        if(event.sensor.type !in primaryTypes && !(primaryTypes.isEmpty() && event.sensor.type in listOf(Sensor.TYPE_ACCELEROMETER,Sensor.TYPE_MAGNETIC_FIELD)))return
        val age = SystemClock.elapsedRealtimeNanos() - event.timestamp
        if (age < 0 || age > 2_000_000_000L) { reject(event,"stale"); return }
        val matrix = FloatArray(9)
        var angularError: Double? = null
        val status: Int
        if (event.sensor.type in primaryTypes) {
            if (event.values.size < 3 || event.values.take(minOf(4, event.values.size)).any { !it.isFinite() }) {
                reject(event,"invalid"); return
            }
            val rawError = if (event.values.size >= 5) event.values[4].toDouble() else -1.0
            angularError = if (rawError == -1.0) null else Math.toDegrees(rawError)
            // Use each sample's actual status; some devices don't send an initial
            // onAccuracyChanged callback after a new registration.
            status = event.accuracy
            SensorManager.getRotationMatrixFromVector(matrix, event.values)
        } else if (primaryTypes.isEmpty()) {
            if (event.values.size < 3 || event.values.take(3).any { !it.isFinite() }) { reject(event,"invalid"); return }
            when (event.sensor.type) {
                Sensor.TYPE_ACCELEROMETER -> {
                    gravity = smooth(gravity, event.values); gravityAt = event.timestamp
                }
                Sensor.TYPE_MAGNETIC_FIELD -> {
                    magnetic = smooth(magnetic, event.values); magneticAt = event.timestamp
                    magneticAccuracy = event.accuracy
                }
                else -> return
            }
            val g = gravity ?: return
            val m = magnetic ?: return
            val now = SystemClock.elapsedRealtimeNanos()
            if (now - gravityAt > 1_000_000_000L || now - magneticAt > 1_000_000_000L) { unavailable("stale"); return }
            if (magnitude(g) !in 7.0..12.0 || magnitude(m) !in 15.0..100.0 || !SensorManager.getRotationMatrix(matrix, null, g, m)) {
                unavailable("interference"); return
            }
            status = magneticAccuracy
        } else return

        val axes = when (displayRotation()) {
            Surface.ROTATION_90 -> Pair(SensorManager.AXIS_Y, SensorManager.AXIS_MINUS_X)
            Surface.ROTATION_180 -> Pair(SensorManager.AXIS_MINUS_X, SensorManager.AXIS_MINUS_Y)
            Surface.ROTATION_270 -> Pair(SensorManager.AXIS_MINUS_Y, SensorManager.AXIS_X)
            else -> Pair(SensorManager.AXIS_X, SensorManager.AXIS_Y)
        }
        val adjusted = FloatArray(9)
        if (!SensorManager.remapCoordinateSystem(matrix, axes.first, axes.second, adjusted)) { reject(event,"invalid"); return }
        val key=if(primaryTypes.isEmpty())"magnetic_field" else provider(event.sensor.type)
        val reading = projections.getOrPut(if(primaryTypes.isEmpty())-1 else event.sensor.type){CompassProjection()}.read(adjusted, status, angularError)
        val reason = if(reading == null) when {
                status !in 2..3 || (angularError == null && status != SensorManager.SENSOR_STATUS_ACCURACY_HIGH) -> "calibrating"
                angularError != null && (!angularError.isFinite() || angularError < 0 || angularError > MAX_COMPASS_ERROR_DEGREES) -> "interference"
                else -> "invalid_rotation"
            } else ""
        val timestamp=if(primaryTypes.isEmpty())minOf(gravityAt,magneticAt) else event.timestamp
        emit(sources.update(CompassSample(key,timestamp,reading,angularError,status,reason),SystemClock.elapsedRealtimeNanos()))
    }

    private fun reject(event:SensorEvent,reason:String) {
        val key=if(primaryTypes.isEmpty())"magnetic_field" else provider(event.sensor.type)
        emit(sources.update(CompassSample(key,event.timestamp,null,null,0,reason),SystemClock.elapsedRealtimeNanos()))
    }
    private fun provider(type:Int)=if(type==Sensor.TYPE_GEOMAGNETIC_ROTATION_VECTOR)"geomagnetic_rotation_vector" else "rotation_vector"
    private fun emit(selection: CompassSelection) {
        val sample=selection.sample
        if(sample==null){unavailable(selection.issue,selection.error);return}
        val reading=sample.reading ?: return
        val now=SystemClock.elapsedRealtime()
        if(now-lastEmission<150)return
        lastEmission=now;lastIssue=null
        sink?.success(mapOf("reliable" to true,"degrees" to reading.degrees,"accuracy" to reading.accuracy,
            "confidence" to if(sample.confidence==3)"high" else "medium","provider" to sample.provider,
            "source" to if (sample.provider == "google_fused") "fused" else "magnetic","reference" to reading.reference,
            "ageMillis" to (SystemClock.elapsedRealtimeNanos()-sample.atNanos)/1_000_000L,"quality" to sources.quality()))
    }

    private fun unavailable(reason: String, accuracy: Double? = null) {
        val now = SystemClock.elapsedRealtime()
        if (lastIssue == reason && now - lastEmission < 500) return
        lastIssue = reason; lastEmission = now
        sink?.success(mapOf("reliable" to false, "reason" to reason, "accuracy" to accuracy?.takeIf { it.isFinite() && it >= 0 },"quality" to sources.quality()))
    }
    private fun smooth(previous: FloatArray?, values: FloatArray): FloatArray =
        FloatArray(3) { i -> previous?.let { it[i] + 0.2f * (values[i] - it[i]) } ?: values[i] }
    private fun magnitude(values: FloatArray): Double = sqrt(values.sumOf { it.toDouble() * it })
}
