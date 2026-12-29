package com.flashinfo.push

import android.content.Intent
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.PluginRegistry

class FlashinfoPushPlugin : FlutterPlugin, ActivityAware, PluginRegistry.NewIntentListener,
    PluginRegistry.RequestPermissionsResultListener {
    private lateinit var messenger: BinaryMessenger
    private var binding: ActivityPluginBinding? = null
    private var push: RemotePush? = null

    override fun onAttachedToEngine(engine: FlutterPlugin.FlutterPluginBinding) {
        messenger = engine.binaryMessenger
    }

    override fun onAttachedToActivity(activity: ActivityPluginBinding) {
        binding = activity
        push = RemotePush(activity.activity, messenger)
        activity.addOnNewIntentListener(this)
        activity.addRequestPermissionsResultListener(this)
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray): Boolean {
        if (requestCode != RemotePush.PERMISSION_REQUEST) return false
        push?.permissionChanged()
        return true
    }

    override fun onNewIntent(intent: Intent): Boolean {
        push?.open(intent)
        return false
    }

    override fun onDetachedFromActivity() {
        binding?.removeOnNewIntentListener(this)
        binding?.removeRequestPermissionsResultListener(this)
        binding = null
        push?.detach()
        push = null
    }

    override fun onDetachedFromEngine(engine: FlutterPlugin.FlutterPluginBinding) = onDetachedFromActivity()
    override fun onDetachedFromActivityForConfigChanges() = onDetachedFromActivity()
    override fun onReattachedToActivityForConfigChanges(activity: ActivityPluginBinding) = onAttachedToActivity(activity)
}
