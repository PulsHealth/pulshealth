package com.pulshealth.core

import java.io.ByteArrayOutputStream
import java.time.DateTimeException
import java.time.LocalDate
import java.time.ZoneId
import java.util.UUID

/** What a server needs to know a phone by. */
data class PairingCode(val serverURL: String, val token: String, val userID: String) {
    /** Never the token, which must not reach a log through a string. */
    override fun toString() = "PairingCode($serverURL, user $userID)"

    companion object {
        fun parseUser(text: String): String? =
            if (Regex("[0-9a-fA-F]{8}(-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}").matches(text)) {
                UUID.fromString(text).toString()
            } else {
                null
            }
    }
}

/**
 * The data a link asks for. Anyone can write a link, so this is only ever shown
 * until the person agrees.
 */
data class LinkRequest(
    val types: Set<RecordType>,
    /** Workout maps. They can show where someone lives, so a link has to ask for them. */
    val maps: Boolean,
    /** How many things it asks for that this app can't send. Counted, never printed. */
    val unavailable: Int,
    /** What its author calls themselves and wrote. Never shown without the server's address. */
    val name: String?,
    val message: String?,
)

/**
 * The links of `docs/setup-links.md`, with the same rules as the iPhone app
 * (`PairingPayload.swift`, `OneTimeLink.swift`), as `puls://…` or as the
 * pulshealth.com page that opens them.
 */
sealed interface Link {
    val code: PairingCode

    /** The code a server's setup prints. */
    data class Pair(override val code: PairingCode) : Link

    /** A pairing code that also asks for certain data. */
    data class Setup(override val code: PairingCode, val request: LinkRequest) : Link

    /** One copy of certain days, both included. It never connects a server. */
    data class Once(
        override val code: PairingCode,
        val request: LinkRequest,
        val firstDay: LocalDate?,
        val lastDay: LocalDate?,
    ) : Link {
        /** The asked days that are over, as milliseconds, the end excluded. Null when none is. */
        fun period(today: LocalDate, zone: ZoneId): LongRange? {
            val end = minOf(lastDay?.plusDays(1) ?: today, today)
            val start = firstDay ?: end.minusDays(DEFAULT_DAYS)
            if (start >= end) return null
            fun LocalDate.millis() = atStartOfDay(zone).toInstant().toEpochMilli()
            return start.millis() until end.millis()
        }
    }

    enum class Failure { NOT_A_LINK, INCOMPLETE, BAD_ADDRESS, NOT_ENCRYPTED, BAD_USER }

    sealed interface Result {
        data class Valid(val link: Link) : Result
        data class Invalid(val failure: Failure) : Result
    }

    companion object {
        const val DEFAULT_DAYS = 30L

        private val openers = setOf('<', '(', '[', '"', '\'', '`', '“', '‘', '«')
        private val closers = setOf('>', ')', ']', '"', '\'', '`', '”', '’', '»')

        /** [offered] is what this phone can read; anything else a link asks for is only counted. */
        fun parse(
            text: String,
            localHttp: Boolean = true,
            offered: Collection<RecordType> = RecordType.entries,
        ): Result {
            val link = find(text) ?: return Result.Invalid(Failure.NOT_A_LINK)
            val rest = link.substringAfter("://").substringBefore('#')
            val host = rest.substringBefore('?').trimEnd('/').lowercase()
            if (host != "pair" && host != "once") return Result.Invalid(Failure.NOT_A_LINK)

            // The first of each name counts; unknown names are ignored so that
            // links can grow.
            val values = mutableMapOf<String, String>()
            for (item in rest.substringAfter('?', "").split('&')) {
                val name = item.substringBefore('=').lowercase()
                if ('=' !in item || name in values) continue
                values[name] = percentDecode(item.substringAfter('=')) ?: return Result.Invalid(Failure.INCOMPLETE)
            }
            val code = when (val result = code(values, localHttp)) {
                is CodeResult.Valid -> result.code
                is CodeResult.Invalid -> return Result.Invalid(result.failure)
            }
            val request = request(values, offered, dayTotals = host == "pair")
            if (host == "pair") return Result.Valid(if (request == null) Pair(code) else Setup(code, request))

            // A date that can't be read must not quietly become another one.
            val first = values["from"]?.let { day(it) ?: return Result.Invalid(Failure.INCOMPLETE) }
            val last = values["to"]?.let { day(it) ?: return Result.Invalid(Failure.INCOMPLETE) }
            if (request == null || (first != null && last != null && first > last)) {
                return Result.Invalid(Failure.INCOMPLETE)
            }
            return Result.Valid(Once(code, request, first, last))
        }

        private sealed interface CodeResult {
            data class Valid(val code: PairingCode) : CodeResult
            data class Invalid(val failure: Failure) : CodeResult
        }

        private fun code(values: Map<String, String>, localHttp: Boolean): CodeResult {
            val url = values["url"]?.trim().orEmpty()
            val token = values["token"]?.trim().orEmpty()
            val user = values["user"]?.trim().orEmpty()
            if (url.isEmpty() || token.isEmpty() || user.isEmpty()) return CodeResult.Invalid(Failure.INCOMPLETE)
            // A line break would end the Authorization header early.
            if (token.any { it.code < 0x21 || it.code > 0x7e }) return CodeResult.Invalid(Failure.INCOMPLETE)
            val address = when (val result = ServerAddress.validate(url, localHttp)) {
                is ServerAddress.Result.Valid -> result.url
                is ServerAddress.Result.Invalid -> return CodeResult.Invalid(
                    if (result.reason == ServerAddress.Reason.NOT_ENCRYPTED) Failure.NOT_ENCRYPTED else Failure.BAD_ADDRESS,
                )
            }
            val userID = PairingCode.parseUser(user) ?: return CodeResult.Invalid(Failure.BAD_USER)
            return CodeResult.Valid(PairingCode(address, token, userID))
        }

        /** Null when the link names no data at all. [dayTotals]: they go along with the records of a type. */
        private fun request(values: Map<String, String>, offered: Collection<RecordType>, dayTotals: Boolean): LinkRequest? {
            fun entries(name: String) =
                values[name].orEmpty().split(',').map { it.trim() }.filter { it.isNotEmpty() }.toSet()
            val wanted = entries("types")
            val daily = entries("daily")
            val aggregates = entries("aggregates")
            if (wanted.isEmpty() && daily.isEmpty() && aggregates.isEmpty()) return null
            val found = wanted.associateWith { name -> offered.filter { it.holds(name) } }
            val types = offered.filterTo(LinkedHashSet()) { type -> found.values.any { type in it } }
            // A day's total comes only with the type's records. Those are never sent
            // because a link asked for the total alone: that is more than it says.
            val sentDaily = daily.count { name -> dayTotals && types.any { it.totalField != null && it.holds(name) } }
            return LinkRequest(
                types = types,
                maps = RecordType.WORKOUT in types && entries("workouts").any { it.lowercase() == "routes" },
                unavailable = found.count { it.value.isEmpty() } + (daily.size - sentDaily) + aggregates.size,
                name = oneLine(values["name"], 60),
                message = oneLine(values["message"], 300),
            )
        }

        /** Links name types as Apple Health does; one for Android alone can use Health Connect's names. */
        private fun RecordType.holds(name: String) = name == wire ||
            (this == RecordType.WORKOUT && name == "HKWorkoutTypeIdentifier") ||
            fields.any { name in it.metric.apple }

        private fun day(text: String): LocalDate? {
            if (!Regex("(19|20)[0-9]{2}-[0-9]{2}-[0-9]{2}").matches(text)) return null
            return try {
                LocalDate.parse(text)
            } catch (_: DateTimeException) {
                null
            }
        }

        /**
         * A link author's words on one line, without the characters that have no
         * shape of their own: one of those can turn the text around it, or make
         * two names look the same.
         */
        fun oneLine(text: String?, limit: Int): String? {
            val kept = StringBuilder()
            for (character in text.orEmpty().codePoints().toArray()) {
                when (Character.getType(character).toByte()) {
                    Character.FORMAT, Character.PRIVATE_USE, Character.SURROGATE, Character.UNASSIGNED -> Unit
                    Character.CONTROL, Character.SPACE_SEPARATOR, Character.LINE_SEPARATOR,
                    Character.PARAGRAPH_SEPARATOR,
                    -> kept.append(' ')
                    else -> kept.appendCodePoint(character)
                }
            }
            val line = kept.split(' ').filter { it.isNotEmpty() }.joinToString(" ")
            val length = minOf(line.codePointCount(0, line.length), limit)
            return line.substring(0, line.offsetByCodePoints(0, length)).trim().takeIf { it.isNotEmpty() }
        }

        /**
         * The `puls://…` in a pasted text, unless it is inside another address,
         * or what follows the `#` of the page on pulshealth.com.
         */
        private fun find(text: String): String? {
            val page = Regex("https://pulshealth\\.com/(setup|once)/?#(\\S+)", RegexOption.IGNORE_CASE)
                .matchEntire(text.trim())
            if (page != null) {
                val (name, items) = page.destructured
                return "puls://${if (name.lowercase() == "once") "once" else "pair"}?$items"
            }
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
                    if (code.length != 2 || !code.all { it in '0'..'9' || it.lowercaseChar() in 'a'..'f' }) return null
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
