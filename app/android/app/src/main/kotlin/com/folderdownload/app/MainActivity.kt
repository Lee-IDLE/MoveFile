package com.folderdownload.app

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val plugin = SafPlugin(this)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "fd/saf")
            .setMethodCallHandler(plugin)
    }
}
