package com.funnudge.trueburn

import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import android.os.Build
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
                                    .setData(Uri.fromParts("package", packageName, null))
                            )
                        } else {
                            startActivity(intent)
                        }
                        result.success(true)
                    }
                    // Feedback, rating and sharing. Launched and caught rather than checked
                    // with resolveActivity first: since Android 11 that answers null for
                    // apps not declared in <queries>, so it would refuse a mail app that
                    // is sitting right there.
                    "sendEmail" -> {
                        // mailto with everything in the URI: ACTION_SENDTO is the form
                        // only mail apps answer, and not all of them read the extras.
                        val uri = Uri.parse(
                            "mailto:" + Uri.encode(call.argument<String>("to"), "@") +
                                "?subject=" + Uri.encode(call.argument<String>("subject")) +
                                "&body=" + Uri.encode(call.argument<String>("body"))
                        )
                        result.success(launch(Intent(Intent.ACTION_SENDTO, uri)))
                    }
                    "openStore" -> {
                        // The Play app where it exists, the web page where it does not.
                        // On a test build this is also where testers leave private
                        // feedback.
                        val inPlay = Intent(
                            Intent.ACTION_VIEW, Uri.parse("market://details?id=$packageName")
                        ).setPackage("com.android.vending")
                        val onWeb = Intent(
                            Intent.ACTION_VIEW, Uri.parse(call.argument<String>("web"))
                        )
                        result.success(launch(inPlay) || launch(onWeb))
                    }
                    "shareText" -> {
                        val send = Intent(Intent.ACTION_SEND)
                            .setType("text/plain")
                            .putExtra(Intent.EXTRA_TEXT, call.argument<String>("text"))
                        result.success(launch(Intent.createChooser(send, null)))
                    }
                    "appInfo" -> {
                        val version = packageManager.getPackageInfo(packageName, 0).versionName
                        result.success(
                            mapOf(
                                "version" to (version ?: ""),
                                "device" to "${Build.MANUFACTURER} ${Build.MODEL}",
                                "os" to "Android ${Build.VERSION.RELEASE}",
                            )
                        )
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun launch(intent: Intent): Boolean = try {
        startActivity(intent)
        true
    } catch (e: ActivityNotFoundException) {
        false
    }
}
