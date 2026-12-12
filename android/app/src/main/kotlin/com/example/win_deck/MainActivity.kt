package com.example.win_deck

import android.content.Context
import android.os.Build
import android.os.Bundle
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val storageChannel = "win_deck/storage"

    override fun onCreate(savedInstanceState: Bundle?) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            // Flutter draws the animated logo; don't fade the Android launch
            // window over the first frames of its entrance.
            splashScreen.setOnExitAnimationListener { view -> view.remove() }
        }
        super.onCreate(savedInstanceState)
        // Keep the display awake for as long as this activity is visible so
        // the dashboard never hits the phone's screen timeout.
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        val preferences = getSharedPreferences("win_deck", Context.MODE_PRIVATE)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, storageChannel)
            .setMethodCallHandler { call, result ->
                val key = call.argument<String>("key")
                if (key == null) {
                    result.error("missing_key", "A storage key is required.", null)
                    return@setMethodCallHandler
                }

                when (call.method) {
                    "getString" -> result.success(preferences.getString(key, null))
                    "setString" -> {
                        val value = call.argument<String>("value")
                        if (value == null) {
                            result.error("missing_value", "A value is required.", null)
                        } else {
                            preferences.edit().putString(key, value).apply()
                            result.success(null)
                        }
                    }
                    "remove" -> {
                        preferences.edit().remove(key).apply()
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
             }
    }
}
