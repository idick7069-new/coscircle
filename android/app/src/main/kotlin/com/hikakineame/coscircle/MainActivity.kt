package com.hikakineame.coscircle

import android.hardware.SensorManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val compass by lazy {
        AndroidCompass(this, getSystemService(SENSOR_SERVICE) as SensorManager) {
            @Suppress("DEPRECATION")
            windowManager.defaultDisplay.rotation
        }
    }
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "coscircle/heading-capability").setMethodCallHandler { call, result ->
            if (call.method == "available") result.success(compass.available) else result.notImplemented()
        }
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, "coscircle/heading").setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, events: EventChannel.EventSink) = compass.listen(events)
            override fun onCancel(arguments: Any?) = compass.cancel()
        })
    }
    override fun onResume() { super.onResume(); compass.resume() }
    override fun onPause() { compass.pause(); super.onPause() }
    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        compass.cancel()
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, "coscircle/heading").setStreamHandler(null)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "coscircle/heading-capability").setMethodCallHandler(null)
        super.cleanUpFlutterEngine(flutterEngine)
    }
}
