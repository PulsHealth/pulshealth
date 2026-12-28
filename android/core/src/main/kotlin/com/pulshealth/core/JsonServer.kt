package com.pulshealth.core

import java.io.IOException
import java.net.HttpURLConnection
import java.net.URI
import javax.net.ssl.SSLException
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.contentOrNull

/** Questions and answers in JSON with one server. Nothing it says is followed to another one. */
internal class JsonServer(private val baseURL: String, private val io: CoroutineDispatcher = Dispatchers.IO) {
    class Answer(val status: Int, val json: JsonObject) {
        val ok get() = status in 200..299

        /** What the server says went wrong. It is another computer's text: one line, and not long. */
        val error get() = Link.oneLine((json["error"] as? JsonPrimitive)?.contentOrNull, 300)
    }

    /** Throws [ServerException] when there is no answer at all. */
    suspend fun ask(
        method: String,
        path: String,
        token: String? = null,
        body: String? = null,
        headers: Map<String, String> = emptyMap(),
    ): Answer = withContext(io) {
        val connection = URI("$baseURL/$path").toURL().openConnection() as HttpURLConnection
        try {
            connection.requestMethod = method
            connection.connectTimeout = TIMEOUT
            connection.readTimeout = TIMEOUT
            connection.instanceFollowRedirects = false
            connection.useCaches = false
            connection.setRequestProperty("Accept", "application/json")
            token?.let { connection.setRequestProperty("Authorization", "Bearer $it") }
            headers.forEach(connection::setRequestProperty)
            if (body != null) {
                val bytes = body.toByteArray()
                connection.setRequestProperty("Content-Type", "application/json")
                connection.doOutput = true
                connection.setFixedLengthStreamingMode(bytes.size)
                connection.outputStream.use { it.write(bytes) }
            }
            val status = connection.responseCode
            if (status in 300..399) throw ServerException(ServerException.Problem.NOT_TRUSTED)
            val stream = if (status in 200..299) connection.inputStream else connection.errorStream
            val text = stream?.use { it.readNBytes(LONGEST + 1) } ?: ByteArray(0)
            val json = if (text.size > LONGEST) null else runCatching { Json.parseToJsonElement(String(text)) as? JsonObject }.getOrNull()
            Answer(status, json ?: JsonObject(emptyMap()))
        } catch (e: SSLException) {
            throw ServerException(ServerException.Problem.NOT_TRUSTED, cause = e)
        } catch (e: IOException) {
            throw ServerException(ServerException.Problem.UNREACHABLE, cause = e)
        } finally {
            connection.disconnect()
        }
    }

    private companion object {
        const val TIMEOUT = 30_000
        const val LONGEST = 2 * 1024 * 1024
    }
}
