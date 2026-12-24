package com.flashinfo.push

import android.app.Activity
import android.app.NotificationManager
import android.content.Context
import android.content.Intent
import android.os.Build
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.util.UUID

class RemotePush(private val host: Activity, messenger: BinaryMessenger) {
    private val prefs = host.getSharedPreferences("flashinfo_push", Context.MODE_PRIVATE)
    private val channel = MethodChannel(messenger, "flashinfo/remote_push")
    private val providers = PushProviders()

    private fun requestNotificationPermission() {
        if (Build.VERSION.SDK_INT < 33 || prefs.getBoolean("notificationPermissionRequested", false) ||
            host.isFinishing || host.isDestroyed || !host.hasWindowFocus()) return
        if (host.getSystemService(NotificationManager::class.java).areNotificationsEnabled()) return
        prefs.edit().putBoolean("notificationPermissionRequested", true).apply()
        host.requestPermissions(arrayOf(android.Manifest.permission.POST_NOTIFICATIONS), 48111)
    }
    private fun value(key: String): String = prefs.getString(key, null) ?: UUID.randomUUID().toString().also {
        prefs.edit().putString(key, it).apply()
    }

    init {
        open(host.intent)
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "settings" -> {
                    host.startActivity(Intent(android.provider.Settings.ACTION_APP_NOTIFICATION_SETTINGS).putExtra(android.provider.Settings.EXTRA_APP_PACKAGE, host.packageName))
                    result.success(null)
                }
                "state" -> {
                    val data = mutableMapOf<String, Any>(
                        "installation" to value("installation"), "secret" to value("secret"),
                        "generation" to (prefs.getString("generation", "0") ?: "0"),
                        "notice" to (prefs.getString("notice", "") ?: ""),
                        "allowed" to host.getSystemService(NotificationManager::class.java).areNotificationsEnabled()
                    )
                    val app = host.applicationContext
                    requestNotificationPermission()
                    if (data["allowed"] != true) {
                        data["allowed"] = false
                        result.success(data)
                        return@setMethodCallHandler
                    }
                    Thread {
                        try {
                            providers.registerDevice(app, call, data)
                        } catch (error: LinkageError) {
                            data["reason"] = error.javaClass.simpleName
                        } catch (error: Exception) {
                            data["reason"] = (error.cause ?: error).javaClass.simpleName
                        }
                        host.runOnUiThread { result.success(data) }
                    }.start()
                }
                "save" -> {
                    val edit = prefs.edit()
                    call.argument<String>("generation")?.let { edit.putString("generation", it) }
                    if (call.argument<String>("notice") == prefs.getString("notice", "")) edit.remove("notice")
                    edit.apply()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    // Vendor AARs are optional per distribution. Callback registration runs off the UI thread.
    fun detach() { channel.setMethodCallHandler(null) }

    fun open(intent: Intent?) {
        if (intent == null) return
        val id = intent.getStringExtra("notice") ?: return
        if (!id.matches(Regex("[a-f0-9-]{36}"))) return
        prefs.edit().putString("notice", id).apply()
        intent.removeExtra("notice")
        channel.invokeMethod("changed", null)
    }
}
