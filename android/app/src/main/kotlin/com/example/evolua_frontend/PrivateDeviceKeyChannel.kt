package com.example.evolua_frontend

import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

internal class PrivateDeviceKeyChannel(messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "evolua/private_device_key_v1")
    private val worker = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())
    @Volatile private var detached = false

    init {
        channel.setMethodCallHandler { call, result ->
            if (call.method !in setOf("provision", "seal", "open")) {
                result.notImplemented()
            } else if (detached) {
                result.error("DEVICE_KEY_UNAVAILABLE", null, null)
            } else {
                val profile = call.argument<String>("profile")
                val bytes = call.argument<ByteArray>("bytes")
                worker.execute {
                    try {
                        check(!detached)
                        val id = requireNotNull(profile)
                        val value: Any? = when (call.method) {
                            "provision" -> { PrivateDeviceKey.provision(id); null }
                            "seal" -> PrivateDeviceKey.seal(id, requireNotNull(bytes))
                            else -> PrivateDeviceKey.open(id, requireNotNull(bytes))
                        }
                        main.post {
                            if (!detached) result.success(value)
                            else (value as? ByteArray)?.fill(0)
                        }
                    } catch (_: Exception) {
                        main.post { if (!detached) result.error("DEVICE_KEY_FAILED", null, null) }
                    } finally {
                        bytes?.fill(0)
                    }
                }
            }
        }
    }

    fun detach() {
        detached = true
        channel.setMethodCallHandler(null)
        worker.shutdown()
    }
}
