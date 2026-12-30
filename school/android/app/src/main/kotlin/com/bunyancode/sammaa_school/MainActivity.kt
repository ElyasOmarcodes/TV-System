package com.bunyancode.sammaa_school

import android.app.ActivityManager
import android.content.Context
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // How strong this phone is: lib/ui/strength.dart decides by it.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "sammaa/device").setMethodCallHandler { call, result ->
            if (call.method == "strength") {
                val manager = getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager
                val memory = ActivityManager.MemoryInfo().also(manager::getMemoryInfo)
                result.success(mapOf("memory" to memory.totalMem, "weak" to manager.isLowRamDevice))
            } else {
                result.notImplemented()
            }
        }
    }
}
