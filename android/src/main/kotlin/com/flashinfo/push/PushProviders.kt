package com.flashinfo.push

import android.content.Context
import android.os.Build
import android.util.Log
import io.flutter.plugin.common.MethodCall
import java.lang.reflect.Proxy
import java.util.concurrent.ArrayBlockingQueue
import java.util.concurrent.TimeUnit

internal class PushProviders {
    @Volatile private var vivoActivated = false

    fun registerDevice(app: Context, call: MethodCall, data: MutableMap<String, Any>) {
        val brand = Build.MANUFACTURER.trim().lowercase()
        val vendor = when (brand) {
            "oppo", "realme", "oneplus" -> "oppo"
            "xiaomi", "redmi", "poco" -> "xiaomi"
            "vivo", "iqoo" -> "vivo"
            "meizu", "honor" -> brand
            else -> ""
        }
        if (vendor in listOf("xiaomi", "honor", "oppo")) {
            data["vendor"] = vendor
            val required = when (vendor) {
                "xiaomi" -> listOf("xiaomi", "xiaomiKey")
                "oppo" -> listOf("oppo", "oppoSecret")
                else -> listOf("honor")
            }
            if (required.any { call.argument<String>(it).isNullOrBlank() }) {
                data["reason"] = "missing_config"
                return
            }
            data["token"] = register(app, vendor, call.arguments as Map<*, *>, data)
        } else if (vendor.isNotEmpty() && !call.argument<String>(vendor).isNullOrEmpty()) {
            data["vendor"] = vendor
            data["token"] = register(app, vendor, call.arguments as Map<*, *>, data)
        } else if (vendor == "vivo") {
            data["reason"] = "VIVO_APP_ID missing"
        } else if (brand == "huawei") {
            val id = call.argument<String>("huawei") ?: ""
            if (id.isNotEmpty()) {
                val cls = Class.forName("com.huawei.hms.aaid.HmsInstanceId")
                val sdk = cls.getMethod("getInstance", Context::class.java).invoke(null, app)
                val token = cls.getMethod("getToken", String::class.java, String::class.java).invoke(sdk, id, "HCM")
                data["vendor"] = "huawei"
                data["token"] = token as String
            }
        }
    }

    private fun register(app: Context, vendor: String, options: Map<*, *>, data: MutableMap<String, Any>): String {
        val queue = ArrayBlockingQueue<String>(1)
        val activation = ArrayBlockingQueue<Int>(1)
        fun callback(type: Class<*>, success: String, index: Int): Any =
            Proxy.newProxyInstance(type.classLoader, arrayOf(type)) { proxy, method, args ->
                when (method.name) {
                    "hashCode" -> System.identityHashCode(proxy)
                    "equals" -> proxy === args?.firstOrNull()
                    "toString" -> "PushRegistration"
                    else -> {
                        if (vendor == "vivo" && method.name == "onStateChanged") {
                            activation.offer(args?.firstOrNull() as? Int ?: -1)
                        }
                        if (vendor == "vivo" && method.name == "onFail") queue.offer("")
                        val failure = (vendor == "honor" && method.name == "onFailure") ||
                            (vendor == "oppo" && method.name == "onRegister" && args?.firstOrNull() != 0)
                        if (failure) {
                            val code = args?.firstOrNull() as? Number ?: -1
                            Log.w("RemotePush", "stage=callback vendor=$vendor result=failed code=$code")
                            queue.offer("")
                        } else if (method.name == success && method.name != "onStateChanged") {
                            queue.offer((args?.getOrNull(index) as? String).orEmpty())
                        }
                        null
                    }
                }
            }
        val ctx = Context::class.java
        val str = String::class.java
        when (vendor) {
            "xiaomi" -> {
                val cls = Class.forName("com.xiaomi.mipush.sdk.MiPushClient")
                cls.getMethod("registerPush", ctx, str, str).invoke(null, app, options["xiaomi"], options["xiaomiKey"])
                // First registration is asynchronous. The receiver requests a refresh once it completes.
                return (cls.getMethod("getRegId", ctx).invoke(null, app) as? String).orEmpty()
            }
            "honor" -> {
                val cls = Class.forName("com.hihonor.push.sdk.HonorPushClient")
                val client = cls.getMethod("getInstance").invoke(null)
                cls.getMethod("init", ctx, Boolean::class.javaPrimitiveType).invoke(client, app, false)
                val method = cls.methods.first { it.name == "getPushToken" && it.parameterCount == 1 }
                method.invoke(client, callback(method.parameterTypes[0], "onSuccess", 0))
            }
            "oppo" -> {
                val cls = Class.forName("com.heytap.msp.push.HeytapPushManager")
                cls.getMethod("init", ctx, Boolean::class.javaPrimitiveType).invoke(null, app, false)
                if (cls.getMethod("isSupportPush", ctx).invoke(null, app) != true) {
                    data["reason"] = "unsupported"
                    return ""
                }
                (cls.getMethod("getRegisterID").invoke(null) as? String)?.takeIf { it.isNotBlank() }?.let { return it }
                val method = cls.methods.first { it.name == "register" && it.parameterCount == 4 }
                method.invoke(null, app, options["oppo"], options["oppoSecret"], callback(method.parameterTypes[3], "onRegister", 1))
            }
            "vivo" -> {
                val cls = Class.forName("com.vivo.push.PushClient")
                val client = cls.getMethod("getInstance", ctx).invoke(null, app)
                val initialize = cls.methods.firstOrNull { it.name == "initialize" && it.parameterCount == 1 }
                if (initialize != null) {
                    val builder = Class.forName("com.vivo.push.PushConfig\$Builder").getConstructor().newInstance()
                    builder.javaClass.getMethod("agreePrivacyStatement", Boolean::class.javaPrimitiveType).invoke(builder, true)
                    initialize.invoke(client, builder.javaClass.getMethod("build").invoke(builder))
                } else {
                    cls.getMethod("initialize").invoke(client)
                }
                if (!vivoActivated) {
                    val enable = cls.methods.first { it.name == "turnOnPush" && it.parameterCount == 1 }
                    enable.invoke(client, callback(enable.parameterTypes[0], "onStateChanged", 0))
                    val status = activation.poll(8, TimeUnit.SECONDS)
                    if (status != 0) {
                        android.util.Log.w("RemotePush", "vivo turnOnPush status=${status ?: "timeout"}")
                        return ""
                    }
                    vivoActivated = true
                }
                val get = cls.methods.first { it.name == "getRegId" }
                if (get.parameterCount == 0) return get.invoke(client) as? String ?: ""
                get.invoke(client, callback(get.parameterTypes[0], "onSuccess", 0))
            }
            "meizu" -> {
                val cls = Class.forName("com.meizu.cloud.pushsdk.PushManager")
                cls.getMethod("register", ctx, str, str).invoke(null, app, options["meizu"], options["meizuKey"])
                return cls.getMethod("getPushId", ctx).invoke(null, app) as? String ?: ""
            }
        }
        val token = queue.poll(6, TimeUnit.SECONDS)
        if (vendor == "honor" || vendor == "oppo") {
            if (token.isNullOrBlank()) data["reason"] = if (token == null) "timeout" else "callback_failed"
        }
        return token.orEmpty()
    }

}
