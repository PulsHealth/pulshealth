package com.pulshealth.core

import com.pulshealth.core.export.AggregateUnit
import com.pulshealth.core.sharing.Enrollment
import com.pulshealth.core.sharing.SharedLink
import com.pulshealth.core.sharing.SharedMetric
import com.pulshealth.core.sharing.SharedRequest
import com.pulshealth.core.sharing.SharingAccount
import java.security.MessageDigest
import java.security.SecureRandom
import java.util.Base64
import kotlinx.serialization.DeserializationStrategy
import kotlinx.serialization.SerializationException
import kotlinx.serialization.builtins.ListSerializer
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.put
import kotlinx.serialization.json.putJsonArray
import kotlinx.serialization.json.putJsonObject

/**
 * One try at signing in to a PulsHealth account in the browser. The page hands
 * back a code that is of use only to whoever has the [verifier], so another app
 * that caught it could do nothing with it.
 */
class SignIn(val state: String, val verifier: String) {
    constructor() : this(random().joinToString("") { "%02x".format(it) }, url(random()))

    fun page(site: String) = "$site/connect/account?state=$state&challenge=" +
        url(MessageDigest.getInstance("SHA-256").digest(verifier.toByteArray()))

    /** The code in `puls://account?state=…&code=…`, or null when it answers something else. */
    fun code(callback: String): String? {
        if (!callback.startsWith("$CALLBACK?") || '#' in callback) return null
        val items = callback.substringAfter('?').split('&').groupBy({ it.substringBefore('=') }, { it.substringAfter('=', "") })
        if (items["state"]?.singleOrNull() != state) return null
        return items["code"]?.singleOrNull()?.takeIf { Regex("[A-Za-z0-9_-]{43}").matches(it) }
    }

    companion object {
        const val CALLBACK = "puls://account"
        private fun random() = ByteArray(32).also(SecureRandom()::nextBytes)
        private fun url(bytes: ByteArray) = Base64.getUrlEncoder().withoutPadding().encodeToString(bytes)
    }
}

/** What a signed-in person can do on the PulsHealth server. Its session is not a sync token, and sends no data. */
class Account(val site: String) {
    private val server = JsonServer(site)

    /** The session is over, or was never there: sign in again. */
    class SignedOut : Exception()

    /** The server's own reason, or null when it gave none. */
    class Refused(val reason: String?) : Exception(reason)

    /** Trades the code from the browser for a session. */
    suspend fun session(signIn: SignIn, code: String): String {
        val body = buildJsonObject { put("code", code); put("verifier", signIn.verifier) }
        val answer = server.ask("POST", "api/native/profile", body = body.toString())
        if (!answer.ok) throw Refused(answer.error)
        return (answer.json["token"] as? JsonPrimitive)?.contentOrNull ?: throw Refused(null)
    }

    /**
     * Makes a request that the PulsHealth server collects, from [startAt] until
     * the person who answers stops, and returns its link. The app keeps nothing
     * of it: what arrives is on the website.
     */
    suspend fun request(session: String, asked: List<Asked>, name: String, message: String, startAt: Long): String {
        val organizer = Link.oneLine(name, Link.NAME_LIMIT)
        val purpose = Link.oneLine(message, Link.MESSAGE_LIMIT)
        val body = buildJsonObject {
            put("action", "create")
            put("listed", false)
            putJsonObject("definition") {
                put("title", organizer?.let { "Request from $it" } ?: "Request for health data")
                put("organizer", organizer ?: "No name given")
                put("kind", "general")
                put("purpose", purpose ?: "Not given")
                put("contact", "Not given")
                // The iPhone app's words: what people agree to doesn't depend on the phone that asked.
                put("consentText", listOfNotNull(purpose?.let { "What it’s for: $it" }, CONSENT).joinToString("\n"))
                put("mode", "ongoing")
                // The dates decide; the service wants the two day counts all the same.
                put("historyDays", 30)
                put("durationDays", 90)
                put("retentionDays", NO_RETENTION)
                put("startAt", startAt)
                put("endAt", NO_END)
                putJsonArray("metrics") {
                    for (item in asked) add(
                        buildJsonObject {
                            put("type", item.type)
                            put("function", item.function?.wire ?: "raw")
                            put("required", true)
                            if (item.function != null && item.unit != AggregateUnit.DAY) put("interval", item.unit.wire)
                        },
                    )
                }
            }
        }
        val json = command(session, body)
        val id = ((json["result"] as? JsonObject)?.get("id") as? JsonPrimitive)?.contentOrNull?.let(PairingCode::parseUser)
        val invite = (json["invite"] as? JsonPrimitive)?.contentOrNull
        if (id == null || invite == null) throw Refused(null)
        return "$site/collect/$id#$invite"
    }

    /** What a request asks for, without telling who wants to know. Null when it is closed, or the link was replaced. */
    suspend fun open(link: SharedLink): SharedRequest? {
        val headers = link.invite?.let { mapOf("X-Collection-Invite" to it) }.orEmpty()
        val answer = server.ask("GET", "api/sharing?id=${link.id}", headers = headers)
        if (!answer.ok) throw Refused(answer.error)
        return read(ListSerializer(SharedRequest.serializer()), answer.json["result"]).firstOrNull()
    }

    /** Everything this account said yes to, from any phone. */
    suspend fun enrollments(session: String): List<Enrollment> {
        val result = command(session, buildJsonObject { put("action", "list") })["result"] as? JsonObject
        return read(ListSerializer(Enrollment.serializer()), result?.get("enrollments"))
    }

    /** Says yes to [metrics] of [request], under the very dates that were shown. */
    suspend fun join(session: String, link: SharedLink, request: SharedRequest, metrics: List<SharedMetric>): SharingAccount.Granted =
        granted(
            command(
                session,
                buildJsonObject {
                    put("action", "join")
                    put("id", request.id)
                    put("invite", link.invite)
                    put("accepted", true)
                    put("version", request.version)
                    put("metrics", json.encodeToJsonElement(ListSerializer(SharedMetric.serializer()), metrics))
                    request.startAt?.let { put("startAt", it) }
                    request.endAt?.let { put("endAt", it) }
                },
            ),
        )

    /** `pause`, `resume`, `stop`, `finish`, or `credential` for a phone that takes over. */
    suspend fun change(session: String, id: String, action: String): SharingAccount.Granted =
        granted(command(session, buildJsonObject { put("action", action); put("id", id) }))

    /** Also stops it. Whoever asked confirms that it is deleted. */
    suspend fun requestDeletion(session: String, id: String): Enrollment = granted(
        command(session, buildJsonObject { put("action", "request-deletion"); put("id", id); put("withdraw", true) }),
    ).enrollment

    private fun granted(answer: JsonObject) = SharingAccount.Granted(
        read(Enrollment.serializer(), answer["result"]), (answer["token"] as? JsonPrimitive)?.contentOrNull,
    )

    private fun <T> read(reads: DeserializationStrategy<T>, from: JsonElement?): T = try {
        json.decodeFromJsonElement(reads, from ?: JsonNull)
    } catch (e: SerializationException) {
        throw ServerException(ServerException.Problem.NEEDS_UPDATE, cause = e)
    }

    private suspend fun command(session: String, body: JsonObject): JsonObject {
        val answer = server.ask("POST", "api/native/collections", session, body.toString())
        if (answer.status == 401) throw SignedOut()
        if (!answer.ok) throw Refused(answer.error)
        return answer.json
    }

    suspend fun signOut(session: String) {
        server.ask("DELETE", "api/native/profile", session)
    }

    companion object {
        private val json = Json { ignoreUnknownKeys = true; explicitNulls = false }

        /** The last moment the service knows, which every app shows as no end. */
        const val NO_END = 253_402_300_799_999
        const val NO_RETENTION = 36_500

        /** How many types one request can have. */
        const val MOST = 30

        private const val CONSENT = "No time is set for how long PulsHealth keeps your data. " +
            "You can stop at any time, and ask in the app for what you sent to be deleted."

        fun takes(asked: Asked) = !asked.onlyAndroid && asked.type != "HKWorkoutTypeIdentifier"
    }
}
