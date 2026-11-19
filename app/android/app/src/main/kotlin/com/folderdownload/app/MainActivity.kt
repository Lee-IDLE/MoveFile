package com.folderdownload.app

import android.os.Bundle
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

// FlutterFragmentActivity는 ComponentActivity다. SafPlugin이 registerForActivityResult를 쓰므로 필요하다.
class MainActivity : FlutterFragmentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // §16.2: path_provider의 applicationSupportDirectory와 같은 filesDir/logs.
        CrashRecorder.install(File(applicationContext.filesDir, "logs"))
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val plugin = SafPlugin(this)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "fd/saf")
            .setMethodCallHandler(plugin)

        // §16.2: debug 빌드에서만 등록한다.
        if (BuildConfig.DEBUG) {
            MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "fd/debug")
                .setMethodCallHandler { call, result ->
                    if (call.method == "crash") {
                        result.success(null)
                        Handler(Looper.getMainLooper()).post {
                            throw RuntimeException("FD test native crash")
                        }
                    } else {
                        result.notImplemented()
                    }
                }
        }
    }
}
