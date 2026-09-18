package com.funnudge.trueburn

import android.content.Intent
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    // Opening the app's own notification settings needs an Activity and a platform
    // Intent, and no plugin already in this project exposes one. Without it the only
    // honest thing the app can say when notifications are refused is "go to Settings and
    // find us", which on a screen whose whole promise is broken is not good enough —
    // the notice would name a problem and then leave the user to solve it.
    private val channel = "trueburn/settings"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channel)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "openNotificationSettings" -> {
                        // Deep-links straight to this app's notification page. Falls back
                        // to the app detail page, which every Android build has, rather
                        // than throwing at a user who is already stuck.
                        val intent = Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                            .putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
                        if (intent.resolveActivity(packageManager) == null) {
                            startActivity(
                                Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS)
                                    .setData(android.net.Uri.fromParts("package", packageName, null))
                            )
                        } else {
                            startActivity(intent)
                        }
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }
    }
}
