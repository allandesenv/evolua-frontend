package com.example.evolua_frontend

import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/** Internal device wrapping primitive. No authentication or persistence policy. */
internal object PrivateDeviceKey {
    private val lock = Any()
    private fun alias(profile: String): String {
        require(profile.matches(Regex("[A-Za-z0-9_-]{1,128}")))
        return "evolua-private-wrap-v1-" + profile
    }
    private fun store() = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
    private fun aad(profile: String) = ("evolua-device-envelope-v1:" + profile).toByteArray(Charsets.UTF_8)

    fun provision(profile: String) = synchronized(lock) {
        val name = alias(profile)
        check(!store().containsAlias(name))
        val generator = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore")
        generator.init(KeyGenParameterSpec.Builder(name,
            KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
            .setKeySize(256)
            .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
            .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
            .setRandomizedEncryptionRequired(true)
            .setUserAuthenticationRequired(false)
            .build())
        check(generator.generateKey().encoded == null)
    }

    private fun existing(profile: String): SecretKey =
        checkNotNull(store().getKey(alias(profile), null) as? SecretKey)

    fun seal(profile: String, envelope: ByteArray): ByteArray = synchronized(lock) {
        require(envelope.size in 1..512)
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.ENCRYPT_MODE, existing(profile))
        cipher.updateAAD(aad(profile))
        check(cipher.iv.size == 12)
        byteArrayOf(1) + cipher.iv + cipher.doFinal(envelope)
    }

    fun open(profile: String, wrapped: ByteArray): ByteArray = synchronized(lock) {
        require(wrapped.size in 30..541 && wrapped[0] == 1.toByte())
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.DECRYPT_MODE, existing(profile),
            GCMParameterSpec(128, wrapped.copyOfRange(1, 13)))
        cipher.updateAAD(aad(profile))
        cipher.doFinal(wrapped.copyOfRange(13, wrapped.size))
    }
}
