package com.example.evolua_frontend

import android.content.Context
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors
import java.io.File
import java.io.FileOutputStream

internal class PrivateDeviceKeyChannel(context: Context, messenger: BinaryMessenger) {
    private val root = context.noBackupFilesDir
    private val channel = MethodChannel(messenger, "evolua/private_device_key_v1")
    private val worker = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())
    @Volatile private var detached = false

    init {
        channel.setMethodCallHandler { call, result ->
            if (call.method !in setOf("provision", "seal", "open", "persist", "read")) {
                result.notImplemented()
            } else if (detached) {
                result.error("DEVICE_KEY_UNAVAILABLE", null, null)
            } else {
                worker.execute {
                    var bytes: ByteArray? = null
                    try {
                        val profile = call.argument<String>("profile")
                        bytes = call.argument<ByteArray>("bytes")
                        check(!detached)
                        val id = requireNotNull(profile)
                        val value: Any? = when (call.method) {
                            "provision" -> { PrivateDeviceKey.provision(id); null }
                            "seal" -> PrivateDeviceKey.seal(id, requireNotNull(bytes))
                            "open" -> PrivateDeviceKey.open(id, requireNotNull(bytes))
                            "persist" -> { persist(id, requireNotNull(bytes)); null }
                            else -> read(id)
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

    private fun directory(profile: String): File {
        require(profile.matches(Regex("[A-Za-z0-9_-]{1,128}")))
        val dir = File(root, "evp-envelope-v1-" + profile)
        check(dir.canonicalFile.parentFile == root.canonicalFile)
        return dir
    }

    // Exclusive creation: an incomplete write is retained and fails closed.
    private fun persist(profile: String, wrapped: ByteArray) {
        require(wrapped.size in 30..541 && wrapped[0] == 1.toByte())
        PrivateDeviceKey.open(profile, wrapped).fill(0)
        val dir = directory(profile)
        check(dir.mkdir())
        val file = File(dir, "envelope.bin")
        check(file.createNewFile())
        FileOutputStream(file).use { stream ->
            stream.write(wrapped)
            stream.fd.sync()
        }
    }

    private fun read(profile: String): ByteArray {
        val dir = directory(profile)
        val file = File(dir, "envelope.bin")
        check(file.canonicalFile.parentFile == dir.canonicalFile)
        check(file.isFile && file.length() in 30L..541L)
        return file.inputStream().use { stream ->
            val bytes = ByteArray(file.length().toInt())
            java.io.DataInputStream(stream).readFully(bytes)
            check(stream.read() == -1)
            bytes
        }
    }

    fun detach() {
        detached = true
        channel.setMethodCallHandler(null)
        worker.shutdown()
    }
}
