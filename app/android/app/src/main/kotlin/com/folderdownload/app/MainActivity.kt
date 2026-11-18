package com.folderdownload.app

import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

// FlutterFragmentActivity는 ComponentActivity다. SafPlugin이 registerForActivityResult를 쓰므로 필요하다.
class MainActivity : FlutterFragmentActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val plugin = SafPlugin(this)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "fd/saf")
            .setMethodCallHandler(plugin)
    }
}
