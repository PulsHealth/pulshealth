package com.pulshealth.core.member

import com.pulshealth.core.JsonServer
import com.pulshealth.core.Link
import com.pulshealth.core.ServerException
import kotlinx.serialization.DeserializationStrategy
import kotlinx.serialization.SerializationException
import kotlinx.serialization.builtins.ListSerializer
import kotlinx.serialization.builtins.serializer
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.contentOrNull

/** What the PulsHealth server says no to. */
class MemberRefusal(
    val status: Int,
    /** For the app. */
    val code: String,
    /** For the person. */
    message: String,
    /** Where the business's server is now, although its plan has ended. */
    val connection: Connection? = null,
) : Exception(message)

/** The phone's side of `docs/business.md`, "For the iPhone app". [token] is the member's, and goes to PulsHealth only. */
interface MemberClient {
    suspend fun invitation(code: String): Invitation
    suspend fun join(code: String, request: JoinRequest): Joined
    suspend fun connection(token: String): Connection
    suspend fun checkIn(token: String, checkIn: CheckIn): Connection
    suspend fun select(token: String, selection: List<String>): Connection
    suspend fun change(token: String, change: Change): Connection

    class Joined(val token: String, val connection: Connection)

    enum class Change { PAUSE, RESUME, LEAVE }
}

@kotlinx.serialization.Serializable
data class JoinRequest(
    val installId: String,
    val consentVersion: String,
    val adult: Boolean,
    val name: String?,
    val email: String?,
    val code: String?,
    val selection: List<String>,
    val unavailable: List<String>?,
)

class HttpMemberClient(host: String) : MemberClient {
    private val server = JsonServer(InvitationLink(host, "").address)
    private val json get() = Invitation.json

    override suspend fun invitation(code: String) = ask("GET", "v1/join/$code", reads = Invitation.serializer())

    override suspend fun join(code: String, request: JoinRequest): MemberClient.Joined {
        val answer = answer("POST", "v1/join/$code", null, json.encodeToString(JoinRequest.serializer(), request))
        val token = (answer["memberToken"] as? JsonPrimitive)?.contentOrNull ?: throw notUnderstood()
        return MemberClient.Joined(token, read(answer, Connection.serializer()))
    }

    override suspend fun connection(token: String) = ask("GET", "v1/connection", token, reads = Connection.serializer())

    override suspend fun checkIn(token: String, checkIn: CheckIn) =
        ask("POST", "v1/connection", token, json.encodeToString(CheckIn.serializer(), checkIn), Connection.serializer())

    override suspend fun select(token: String, selection: List<String>) = ask(
        "POST", "v1/connection/selection", token,
        """{"selection":${json.encodeToString(ListSerializer(String.serializer()), selection)}}""", Connection.serializer(),
    )

    override suspend fun change(token: String, change: MemberClient.Change) =
        ask("POST", "v1/connection/${change.name.lowercase()}", token, "{}", Connection.serializer())

    private suspend fun <T> ask(
        method: String,
        path: String,
        token: String? = null,
        body: String? = null,
        reads: DeserializationStrategy<T>,
    ): T = read(answer(method, path, token, body), reads)

    private suspend fun answer(method: String, path: String, token: String?, body: String?): JsonObject {
        val answer = server.ask(method, path, token, body)
        if (answer.ok) return answer.json
        fun text(name: String) = (answer.json[name] as? JsonPrimitive)?.contentOrNull
        val connection = (answer.json["connection"] as? JsonObject)?.let { runCatching { read(it, Connection.serializer()) }.getOrNull() }
        throw MemberRefusal(answer.status, text("error").orEmpty(), Link.oneLine(text("message"), 300).orEmpty(), connection)
    }

    private fun <T> read(answer: JsonObject, reads: DeserializationStrategy<T>): T = try {
        json.decodeFromJsonElement(reads, answer)
    } catch (e: SerializationException) {
        throw notUnderstood(e)
    }

    private fun notUnderstood(cause: Exception? = null) = ServerException(ServerException.Problem.NEEDS_UPDATE, cause = cause)
}
