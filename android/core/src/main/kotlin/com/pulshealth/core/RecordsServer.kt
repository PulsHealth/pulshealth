package com.pulshealth.core

import java.io.IOException
import java.io.InputStream
import java.net.HttpURLConnection
import java.net.URI
import javax.net.ssl.SSLException
import kotlin.random.Random
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.intOrNull

data class UploadAnswer(
    val added: Int = 0,
    val revised: Int = 0,
    val unchanged: Int = 0,
    val deleted: Int = 0,
    val rejected: List<RejectedRecord> = emptyList(),
    /** How much was sent, compressed. */
    val bytes: Long = 0,
)

/** A record the server could not store, while it stored the others. */
data class RejectedRecord(val id: String, val error: String)

interface RecordsServer {
    /** What the server takes. Throws [ServerException] unless that includes records. */
    suspend fun requireRecords(): Set<String>

    /** Returns only once the server has confirmed the upload. */
    suspend fun send(upload: Upload, reason: String): UploadAnswer

    /** The records of [type] that start from [from] and before [until] and that this phone was the last to send. */
    suspend fun recordIDs(type: String, from: Long, until: Long): Set<String>

    companion object {
        /** Of [requireRecords]: `aggregate` and `profile` lines. */
        const val AGGREGATES = "recordAggregates"
        const val PROFILE = "recordProfile"
    }
}

class ServerException(val problem: Problem, val detail: String? = null, cause: Throwable? = null) :
    Exception(listOfNotNull(problem.name, detail).joinToString(": "), cause) {

    enum class Problem {
        UNREACHABLE,
        /** The address answers, but its certificate or redirect can't be trusted. */
        NOT_TRUSTED,
        WRONG_TOKEN,
        WRONG_USER,
        /** It answers, but not as a server that takes data from Android. */
        NEEDS_UPDATE,
        /** It will not take this upload; sending it again changes nothing. */
        REFUSED,
        BUSY,
    }

    val onlyThisUpload get() = problem == Problem.REFUSED
}

/**
 * `POST /v1/records` with the retries of `docs/protocol/README.md` 8.1: up to
 * four more tries after 2, 4, 8 and 16 seconds, always with the same body, so
 * that the server recognises an upload it already has.
 */
class HttpRecordsServer(
    private val baseURL: String,
    private val token: String,
    private val userID: String,
    private val sender: Sender,
    private val retries: Int = 4,
    private val io: CoroutineDispatcher = Dispatchers.IO,
    private val pause: suspend (Long) -> Unit = { delay(it) },
) : RecordsServer {

    override suspend fun requireRecords(): Set<String> =
        features().also { if ("records" !in it) throw ServerException(ServerException.Problem.NEEDS_UPDATE) }

    /** Whether this phone may make invitations: only the server's owner is told of them. */
    suspend fun takesRequests(): Boolean = "invitations" in features()

    /** A new user of this server with a token of their own, for one person who is asked for data. */
    suspend fun invite(): PairingCode {
        val json = parse(withRetries { request("POST", "v1/invitations", ByteArray(0)) }) as? JsonObject
        val token = (json?.get("token") as? JsonPrimitive)?.contentOrNull
        val user = (json?.get("userID") as? JsonPrimitive)?.contentOrNull?.let(PairingCode::parseUser)
        if (token.isNullOrEmpty() || user == null) throw ServerException(ServerException.Problem.NEEDS_UPDATE)
        return PairingCode(baseURL, token, user)
    }

    private suspend fun features(): Set<String> {
        val answer = withRetries { request("GET", "v1/capabilities", null) }
        val features = (parse(answer) as? JsonObject)?.get("features") as? JsonArray
        return features.orEmpty().mapNotNullTo(HashSet()) { (it as? JsonPrimitive)?.contentOrNull }
    }

    override suspend fun send(upload: Upload, reason: String): UploadAnswer {
        val body = UploadEncoder.gzip(UploadEncoder.encode(upload, sender, reason))
        val json = parse(withRetries { request("POST", "v1/records", body, upload.uploadID) }) as? JsonObject
        fun count(name: String) = (json?.get(name) as? JsonPrimitive)?.intOrNull ?: 0
        return UploadAnswer(
            added = count("added"),
            revised = count("revised"),
            unchanged = count("unchanged"),
            deleted = count("deleted"),
            rejected = (json?.get("rejected") as? JsonArray).orEmpty().mapNotNull { item ->
                val fields = item as? JsonObject ?: return@mapNotNull null
                val id = (fields["id"] as? JsonPrimitive)?.contentOrNull ?: return@mapNotNull null
                RejectedRecord(id, (fields["error"] as? JsonPrimitive)?.contentOrNull.orEmpty())
            },
            bytes = body.size.toLong(),
        )
    }

    override suspend fun recordIDs(type: String, from: Long, until: Long): Set<String> {
        val query = "platform=health_connect&type=$type&deviceID=${sender.deviceID}&from=$from&to=$until"
        val json = parse(withRetries { request("GET", "v1/records/ids?$query", null) }) as? JsonObject
        val ids = json?.get("ids") as? JsonArray
            ?: throw ServerException(ServerException.Problem.NEEDS_UPDATE)
        return ids.mapNotNullTo(HashSet()) { ((it as? JsonArray)?.firstOrNull() as? JsonPrimitive)?.contentOrNull }
    }

    private fun parse(text: String) = runCatching { Json.parseToJsonElement(text) }.getOrNull()

    private class TryLater(val failure: ServerException, val afterMillis: Long?) : Exception()

    private suspend fun withRetries(attempt: () -> String): String {
        var wait = 2_000L
        repeat(retries) {
            try {
                return withContext(io) { attempt() }
            } catch (e: TryLater) {
                // The server names a time: keep to it, or leave it for the next run.
                if (e.afterMillis != null && e.afterMillis > MAX_WAIT) throw e.failure
                pause(e.afterMillis ?: (wait * Random.nextDouble(0.7, 1.3)).toLong())
                wait = minOf(wait * 2, 30_000)
            }
        }
        return try {
            withContext(io) { attempt() }
        } catch (e: TryLater) {
            throw e.failure
        }
    }

    private fun request(method: String, path: String, body: ByteArray?, uploadID: String? = null): String {
        val connection = URI("$baseURL/$path").toURL().openConnection() as HttpURLConnection
        try {
            connection.requestMethod = method
            connection.connectTimeout = TIMEOUT
            connection.readTimeout = TIMEOUT
            // The token belongs to this server and to nobody it points at.
            connection.instanceFollowRedirects = false
            connection.useCaches = false
            connection.setRequestProperty("Authorization", "Bearer $token")
            connection.setRequestProperty("X-User-ID", userID)
            connection.setRequestProperty("X-Puls-Protocol", "1")
            uploadID?.let { connection.setRequestProperty("X-Batch-ID", it) }
            if (body != null) {
                if (body.isNotEmpty()) {
                    connection.setRequestProperty("Content-Type", "application/x-ndjson")
                    connection.setRequestProperty("Content-Encoding", "gzip")
                }
                connection.doOutput = true
                connection.setFixedLengthStreamingMode(body.size)
                connection.outputStream.use { it.write(body) }
            }
            val status = connection.responseCode
            if (status in 200..299) return connection.inputStream.use { it.readLimited(MAX_ANSWER) }
            val message = connection.errorStream?.use { it.readLimited(MAX_ANSWER) }.orEmpty()
            throw refusal(status, message, connection.getHeaderField("Retry-After"))
        } catch (e: SSLException) {
            throw ServerException(ServerException.Problem.NOT_TRUSTED, cause = e)
        } catch (e: IOException) {
            throw TryLater(ServerException(ServerException.Problem.UNREACHABLE, cause = e), null)
        } finally {
            connection.disconnect()
        }
    }

    private fun refusal(status: Int, body: String, retryAfter: String?): Exception {
        val said = ((parse(body) as? JsonObject)?.get("error") as? JsonPrimitive)?.contentOrNull
        // What a server says may echo what it was sent.
        val detail = "$status ${said.orEmpty()}".trim().take(200).replace(token, "…")
        fun of(problem: ServerException.Problem) = ServerException(problem, detail)
        return when (status) {
            429, 503 -> TryLater(of(ServerException.Problem.BUSY), retryAfter?.trim()?.toLongOrNull()?.times(1000))
            408, in 500..599 -> TryLater(of(ServerException.Problem.BUSY), null)
            in 300..399 -> of(ServerException.Problem.NOT_TRUSTED)
            401 -> of(ServerException.Problem.WRONG_TOKEN)
            403 -> of(ServerException.Problem.WRONG_USER)
            404, 405 -> of(ServerException.Problem.NEEDS_UPDATE)
            else -> of(ServerException.Problem.REFUSED)
        }
    }

    private fun InputStream.readLimited(limit: Int): String {
        val bytes = ByteArray(limit)
        var size = 0
        while (size < limit) {
            val read = read(bytes, size, limit - size)
            if (read < 0) break
            size += read
        }
        return String(bytes, 0, size)
    }

    private companion object {
        const val TIMEOUT = 60_000
        const val MAX_WAIT = 60_000L
        const val MAX_ANSWER = 4 * 1024 * 1024
    }
}
