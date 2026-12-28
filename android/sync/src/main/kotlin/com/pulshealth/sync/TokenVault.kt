package com.pulshealth.sync

import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import java.security.GeneralSecurityException
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/**
 * Encrypts a server's token with a key that never leaves this phone's Android
 * Keystore. If the key is gone the token is too, and the person connects again;
 * it is never kept readable instead.
 */
internal object TokenVault {
    private const val KEY = "server-token"
    private const val IV_BYTES = 12

    fun seal(token: String): ByteArray {
        val cipher = cipher()
        cipher.init(Cipher.ENCRYPT_MODE, key() ?: makeKey())
        return cipher.iv + cipher.doFinal(token.toByteArray())
    }

    fun open(sealed: ByteArray): String? = try {
        val cipher = cipher()
        cipher.init(Cipher.DECRYPT_MODE, key(), GCMParameterSpec(128, sealed, 0, IV_BYTES))
        String(cipher.doFinal(sealed, IV_BYTES, sealed.size - IV_BYTES))
    } catch (_: GeneralSecurityException) {
        null
    }

    private fun cipher() = Cipher.getInstance("AES/GCM/NoPadding")

    private fun key(): SecretKey? =
        KeyStore.getInstance("AndroidKeyStore").apply { load(null) }.getKey(KEY, null) as SecretKey?

    private fun makeKey(): SecretKey = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore").run {
        init(
            KeyGenParameterSpec.Builder(KEY, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .setKeySize(256)
                .build(),
        )
        generateKey()
    }
}
