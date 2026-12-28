package com.pulshealth.core.member

import com.pulshealth.core.OneCopy
import java.nio.ByteBuffer
import java.security.MessageDigest
import java.util.UUID
import javax.crypto.Cipher
import javax.crypto.spec.SecretKeySpec

/**
 * The record IDs one business sees. A server keeps an ID once across all its
 * people, and two businesses must not find the same person by comparing theirs,
 * so each gets its own. They stay the same however often a record is sent.
 *
 * Android's IDs are enciphered rather than hashed, because the app also has to
 * read them back, when it looks for what was deleted while nobody watched.
 */
internal class MemberIDs(phoneID: String, user: String) {
    /** Which phone it is, for this business only. */
    val device = OneCopy.deviceID(phoneID, user)

    // One block for one ID, so there is nothing for a mode to chain.
    private val key = SecretKeySpec(
        MessageDigest.getInstance("SHA-256").digest("records\n$phoneID\n$user".toByteArray()).copyOf(16), "AES",
    )
    private val seal = cipher(Cipher.ENCRYPT_MODE)
    private val open = cipher(Cipher.DECRYPT_MODE)

    private fun cipher(mode: Int) = Cipher.getInstance("AES/ECB/NoPadding").apply { init(mode, key) }

    fun theirs(id: String) = seal.turn(id)

    fun ours(id: String) = open.turn(id)

    @Synchronized
    private fun Cipher.turn(id: String): String {
        val uuid = UUID.fromString(id)
        val block = ByteBuffer.allocate(16).putLong(uuid.mostSignificantBits).putLong(uuid.leastSignificantBits).array()
        return ByteBuffer.wrap(doFinal(block)).let { UUID(it.long, it.long) }.toString()
    }
}
