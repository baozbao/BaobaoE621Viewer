package com.example.flutter_e621_viewer

import android.net.ConnectivityManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "flutter_e621_viewer/proxy")
            .setMethodCallHandler { call, result ->
                if (call.method != "getProxy") {
                    result.notImplemented()
                } else {
                    val proxy = getSystemService(ConnectivityManager::class.java)?.defaultProxy
                    result.success(proxy?.let {
                        mapOf("host" to it.host, "port" to it.port,
                            "exclusionList" to it.exclusionList.toList())
                    })
                }
            }
    }
}
