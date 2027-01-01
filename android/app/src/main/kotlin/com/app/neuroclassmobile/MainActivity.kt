package com.app.neuroclassmobile

import android.content.Intent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "neuroclass/classroom_share")
            .setMethodCallHandler { call, result ->
                if (call.method != "share") {
                    result.notImplemented()
                } else {
                    val link = call.arguments as? String
                    // Only a public NeuroClass invitation link may leave the app.
                    if (link == null || !Regex("^https://neuroclass\\.pages\\.dev/student/invite#join=[A-Z0-9]{6}$").matches(link)) {
                        result.error("invalid_invite", "Invalid classroom invitation", null)
                    } else {
                        try {
                            val intent = Intent(Intent.ACTION_SEND).apply {
                                type = "text/plain"
                                putExtra(Intent.EXTRA_TEXT, link)
                            }
                            startActivity(Intent.createChooser(intent, "Share classroom invitation"))
                            result.success(true)
                        } catch (_: Exception) {
                            result.success(false)
                        }
                    }
                }
            }
    }
}