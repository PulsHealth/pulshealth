package com.pulshealth.core

import java.io.ByteArrayOutputStream
import java.util.UUID

/**
 * `puls://pair?url=…&token=…&user=…`, the code a server's setup prints, with
 * the same rules as the iPhone app (`PairingPayload.swift`).
 *
 * A setup link, which also names the data to send, is refused for now: it needs
 * a screen that shows the person what it asks for before anything is applied.
 */
data class PairingCode(val serverURL: String, val token: String, val userID: String) {
    /** Never the token, which must not reach a log through a string. */
    override fun toString() = "PairingCode($serverURL, user $userID)"

    enum class Failure { NOT_A_PAIRING_CODE, INCOMPLETE, BAD_ADDRESS, NOT_ENCRYPTED, BAD_USER, ONE_TIME_LINK, SETUP_LINK }

    sealed interface Result {
        data class Valid(val code: PairingCode) : Result
        data class Invalid(val failure: Failure) : Result
    }

    companion object {
        private val openers = setOf('<', '(', '[', '"', '\'', '`', '“', '‘', '«')
        private val closers = setOf('>', ')', ']', '"', '\'', '`', '”', '’', '»')

        fun parse(text: String, localHttp: Boolean = true): Result {
            val link = find(text) ?: return Result.Invalid(Failure.NOT_A_PAIRING_CODE)
            val rest = link.substring(link.indexOf("://") + 3).substringBefore('#')
            val host = rest.substringBefore('?').trimEnd('/').lowercase()
            if (host == "once") return Result.Invalid(Failure.ONE_TIME_LINK)
            if (host != "pair") return Result.Invalid(Failure.NOT_A_PAIRING_CODE)

            // The first of each name counts; unknown names are ignored so that
            // codes can grow.
            val values = mutableMapOf<String, String>()
            for (item in rest.substringAfter('?', "").split('&')) {
                val name = item.substringBefore('=').lowercase()
                if ('=' !in item || name in values) continue
                values[name] = percentDecode(item.substringAfter('='))
                    ?: return Result.Invalid(Failure.NOT_A_PAIRING_CODE)
            }
            if (listOf("types", "daily", "aggregates").any { !values[it].isNullOrBlank() }) {
                return Result.Invalid(Failure.SETUP_LINK)
            }
            val url = values["url"]?.trim().orEmpty()
            val token = values["token"]?.trim().orEmpty()
            val user = values["user"]?.trim().orEmpty()
            if (url.isEmpty() || token.isEmpty() || user.isEmpty()) return Result.Invalid(Failure.INCOMPLETE)
            // A line break would end the Authorization header early.
            if (token.any { it.code < 0x21 || it.code > 0x7e }) return Result.Invalid(Failure.INCOMPLETE)
            val address = when (val result = ServerAddress.validate(url, localHttp)) {
                is ServerAddress.Result.Valid -> result
                is ServerAddress.Result.Invalid -> return Result.Invalid(
                    if (result.reason == ServerAddress.Reason.NOT_ENCRYPTED) Failure.NOT_ENCRYPTED else Failure.BAD_ADDRESS,
                )
            }
            val userID = parseUser(user) ?: return Result.Invalid(Failure.BAD_USER)
            return Result.Valid(PairingCode(address.url, token, userID))
        }

        fun parseUser(text: String): String? =
            if (Regex("[0-9a-fA-F]{8}(-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}").matches(text)) {
                UUID.fromString(text).toString()
            } else {
                null
            }

        /** The `puls://…` in a pasted text, unless it is inside another address. */
        private fun find(text: String): String? {
            var from = 0
            while (true) {
                val at = text.indexOf("puls://", from, ignoreCase = true)
                if (at < 0) return null
                if (at == 0 || text[at - 1].isWhitespace() || text[at - 1] in openers) {
                    return text.substring(at).takeWhile { !it.isWhitespace() && it !in closers }
                }
                from = at + 1
            }
        }

        /** Unlike a web form's decoder, leaves a plus sign alone: tokens may hold one. */
        private fun percentDecode(text: String): String? {
            val bytes = ByteArrayOutputStream()
            var i = 0
            while (i < text.length) {
                if (text[i] == '%') {
                    val code = text.substring(i + 1, minOf(i + 3, text.length))
                    if (code.length != 2 || !code.all { it.isDigit() || it.lowercaseChar() in 'a'..'f' }) return null
                    bytes.write(code.toInt(16))
                    i += 3
                } else {
                    val end = text.indexOf('%', i).let { if (it < 0) text.length else it }
                    bytes.write(text.substring(i, end).toByteArray())
                    i = end
                }
            }
            return bytes.toString("UTF-8")
        }
    }
}
