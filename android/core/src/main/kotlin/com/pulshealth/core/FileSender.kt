package com.pulshealth.core

import java.io.File
import java.io.IOException
import java.net.HttpURLConnection
import java.net.URI
import java.security.MessageDigest
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.awaitCancellation
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.contentOrNull

/** Sends the file a request asked for to the address it names, once (`docs/requests.md`, "Receiver contract"). */
class FileSender(private val io: CoroutineDispatcher = Dispatchers.IO) {
    /** The address did not confirm the file, which may have arrived all the same. */
    class NotConfirmed(cause: Throwable? = null) : Exception(cause)

    /** The receipt. Trying again with the same [submissionID] is safe: a receiver keeps one file for it. */
    suspend fun send(file: File, address: String, requestID: String, submissionID: String): String = withContext(io) {
        val digest = MessageDigest.getInstance("SHA-256")
        file.inputStream().use { input ->
            val buffer = ByteArray(1 shl 16)
            while (true) digest.update(buffer, 0, input.read(buffer).takeIf { it > 0 } ?: break)
        }
        val hash = digest.digest().joinToString("") { "%02x".format(it) }
        val connection = URI(address).toURL().openConnection() as HttpURLConnection
        // Closing it is the only way to stop a call that is waiting.
        val stop = launch(start = CoroutineStart.UNDISPATCHED) { try { awaitCancellation() } finally { connection.disconnect() } }
        try {
            connection.requestMethod = "POST"
            connection.connectTimeout = TIMEOUT
            connection.readTimeout = TIMEOUT
            // The person agreed to this address and to nobody it points at.
            connection.instanceFollowRedirects = false
            connection.useCaches = false
            connection.setRequestProperty("Content-Type", "application/zip")
            connection.setRequestProperty("Accept", "application/json")
            connection.setRequestProperty("X-Puls-Request-ID", requestID)
            connection.setRequestProperty("Idempotency-Key", submissionID)
            connection.setRequestProperty("X-Puls-SHA256", hash)
            connection.doOutput = true
            connection.setFixedLengthStreamingMode(file.length())
            connection.outputStream.use { out -> file.inputStream().use { it.copyTo(out) } }
            if (connection.responseCode !in 200..201) throw NotConfirmed()
            val answer = connection.inputStream.use { it.readNBytes(LONGEST + 1) }
            receipt(answer, submissionID, hash) ?: throw NotConfirmed()
        } catch (e: IOException) {
            coroutineContext.ensureActive()
            throw NotConfirmed(e)
        } finally {
            stop.cancel()
        }
    }

    private fun receipt(answer: ByteArray, submissionID: String, hash: String): String? {
        if (answer.size > LONGEST) return null
        val json = runCatching { Json.parseToJsonElement(String(answer)) as JsonObject }.getOrNull() ?: return null
        fun text(key: String) = (json[key] as? JsonPrimitive)?.contentOrNull
        if (!text("submissionID").equals(submissionID, ignoreCase = true) || text("sha256") != hash) return null
        return text("receipt")?.takeIf { it.isNotEmpty() && it.toByteArray().size <= 200 && it.none { c -> c.code < 32 } }
    }

    private companion object {
        const val TIMEOUT = 60_000
        const val LONGEST = 16_384
    }
}
