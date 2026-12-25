package com.pulshealth.core

import com.pulshealth.core.FileRequest.Failure
import com.pulshealth.core.export.AggregateFunction
import com.pulshealth.core.export.AggregateSeries
import com.pulshealth.core.export.AggregateUnit
import com.pulshealth.core.export.ExportFormat
import com.sun.net.httpserver.HttpServer
import java.io.File
import java.net.InetSocketAddress
import java.nio.file.Files
import java.security.MessageDigest
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.util.Base64
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Requests made on this phone, read by this app and held against what the iPhone app accepts. */
class RequestsTest {
    private val code = PairingCode("https://host.example:8080/puls", "a+b/c=", "5ea4d000-0000-4000-8000-000000000001")
    private val now = Instant.parse("2026-12-25T10:00:00Z")
    private val zone = ZoneId.of("America/New_York")
    private val first = LocalDate.of(2026, 11, 25)
    private val last = LocalDate.of(2026, 12, 24)

    /** What the iPhone app knows, by Apple's names. */
    private val catalog = Json.parseToJsonElement(File(System.getProperty("puls.catalog")).readText())
        .jsonObject.getValue("types").jsonArray.associate { it.jsonObject.getValue("identifier").jsonPrimitive.content to it.jsonObject }

    private fun link(types: Set<RecordType>, values: List<Asked> = emptyList(), routes: Boolean = false, name: String = "", message: String = "") =
        RequestLink(code, types, values, routes, name, message)

    private fun LinkRequest?.orFail() = this ?: throw AssertionError("asks for nothing")
    private fun request(text: String) = when (val link = (Link.parse(text) as Link.Result.Valid).link) {
        is Link.Setup -> link.request.also { assertEquals(code, link.code) }
        is Link.Once -> link.request.also { assertEquals(first to last, link.firstDay to link.lastDay) }
        is Link.Pair -> null
    }.orFail()

    @Test
    fun `every type comes back out of its own link`() {
        for (type in RecordType.entries) {
            for (text in listOf(link(setOf(type)).setup(), link(setOf(type)).once(first, last))) {
                assertEquals(LinkRequest(setOf(type), maps = false, unavailable = 0, null, null), request(text))
            }
        }
        val all = RecordType.entries.toSet()
        assertEquals(all, request(link(all).setup()).types)
    }

    @Test
    fun `a link says who asks, and for maps only when told to`() {
        val types = setOf(RecordType.STEPS, RecordType.WORKOUT)
        val text = link(types, routes = true, name = " Zoë & Sam ", message = "100% #1?\nok").setup()
        assertEquals(LinkRequest(types, maps = true, unavailable = 0, "Zoë & Sam", "100% #1? ok"), request(text))
        assertTrue(text, text.startsWith("https://pulshealth.com/setup/#url=https%3A%2F%2Fhost.example%3A8080%2Fpuls&token=a%2Bb%2Fc%3D&user="))
        assertTrue("&daily=HKQuantityTypeIdentifierStepCount&workouts=enhanced,routes&" in text)
        assertTrue("routes" !in link(types).setup())
        assertTrue("routes" !in link(setOf(RecordType.STEPS), routes = true).setup())
        val hourly = Asked.values(RecordType.HEART_RATE, AggregateFunction.MAX, AggregateUnit.HOUR)
        assertTrue("&aggregates=HKQuantityTypeIdentifierHeartRate:max:hour" in link(types, hourly).setup())
    }

    private fun file(asked: List<Asked>, to: String? = null, name: String = "", message: String = "") =
        FileRequest.link(asked, first, last, ExportFormat.JSONL, to, name, message, now)

    private fun parse(text: String?, offered: Collection<RecordType> = RecordType.entries) = FileRequest.parse(text!!, offered, now, zone)

    private fun json(link: String) = Json.parseToJsonElement(String(Base64.getUrlDecoder().decode(link.substringAfter("data=")))).jsonObject

    private fun link(json: JsonObject) = "puls://request?data=" + Base64.getUrlEncoder().withoutPadding().encodeToString(json.toString().toByteArray())

    /** The combinations the pages offer. */
    private fun values(type: RecordType) = buildList {
        val measured = type.fields.filter { it.metric.unit != null }
        if (measured.isEmpty()) return@buildList
        val functions = if (measured.first().metric.daily == DailyRule.SUM) listOf(AggregateFunction.SUM) else AggregateFunction.entries - AggregateFunction.SUM
        for (function in functions) for (unit in AggregateUnit.entries) add(function to unit)
    }

    @Test
    fun `an iPhone accepts every request for a file`() {
        for (type in RecordType.entries) {
            val all = listOf(Asked.records(type)) + values(type).map { (function, unit) -> Asked.values(type, function, unit) }
            for (asked in all) {
                val json = json(file(asked)!!)
                val simple = asked.all { it.unit == AggregateUnit.DAY }
                assertEquals(JsonPrimitive(if (simple || json.getValue("metrics").jsonArray.isEmpty()) 1 else 2), json["version"])
                for (metric in json.getValue("metrics").jsonArray) {
                    val known = catalog.getValue(metric.jsonObject.getValue("type").jsonPrimitive.content)
                    assertTrue("$type", known.getValue("minimumIOS").jsonPrimitive.content.toDouble() <= 17.0)
                    val function = metric.jsonObject["function"] ?: continue
                    assertTrue("$metric", function in known.getValue("allowedAggregateFunctions").jsonArray)
                }
            }
        }
    }

    @Test
    fun `a request for a file comes back as it was made`() {
        for (type in RecordType.entries) {
            val request = parse(file(Asked.records(type)))
            assertEquals(setOf(type), request.types.keys)
            assertEquals(0, request.unavailable)
            assertEquals(setOf(type.wire), request.selection(setOf(type)).types)
            for ((function, unit) in values(type)) {
                val series = parse(file(Asked.values(type, function, unit))).selection(setOf(type)).aggregates
                assertTrue("$type $function", series.isNotEmpty())
                assertTrue(series.all { it.type == type.wire && it.function == function && it.unit == unit })
            }
        }
        val request = parse(file(Asked.records(RecordType.STEPS), "https://a.example/take", "Sam", "Hi 👋"))
        assertEquals(listOf("Sam", "Hi 👋", null, "https://a.example/take"), listOf(request.requester, request.purpose, request.contact, request.destination))
        assertEquals(listOf(first, last, ExportFormat.JSONL), listOf(request.firstDay, request.lastDay, request.format))
        assertEquals(Instant.parse("2026-11-25T05:00:00Z").toEpochMilli() until Instant.parse("2026-12-25T05:00:00Z").toEpochMilli(), request.period(zone))
        assertNull(parse(file(Asked.records(RecordType.STEPS))).requester)
        assertEquals(80, json(file(Asked.records(RecordType.STEPS), name = "é".repeat(60))!!).getValue("requester").jsonPrimitive.content.toByteArray().size)
    }

    @Test
    fun `too much for one request is no link`() {
        val asked = RecordType.entries.flatMap(Asked::records)
        assertNull(file(asked))
        assertNull(file(emptyList()))
    }

    private val whole = json(file(Asked.records(RecordType.BLOOD_PRESSURE) + Asked.records(RecordType.STEPS) + Asked.records(RecordType.BONE_MASS), "https://a.example/take")!!)

    private fun failure(text: String, offered: Collection<RecordType> = RecordType.entries) = try {
        parse(text, offered)
        null
    } catch (e: FileRequest.Invalid) {
        e.failure
    }

    @Test
    fun `refuses what is wrong with its own reason`() {
        assertNull(failure(link(whole)))
        assertEquals(Failure.NOT_A_LINK, failure("https://a.example"))
        assertEquals(Failure.DAMAGED, failure("puls://request?data=%%%"))
        assertEquals(Failure.DAMAGED, failure("puls://request?data=" + Base64.getUrlEncoder().encodeToString("[1]".toByteArray())))
        assertEquals(Failure.NOTHING_HERE, failure(link(whole), listOf(RecordType.SPEED)))
        fun with(key: String, value: Any) = failure(link(JsonObject(whole + (key to if (value is Number) JsonPrimitive(value) else JsonPrimitive("$value")))))
        assertEquals(Failure.NEEDS_UPDATE, with("version", 3))
        assertEquals(Failure.EXPIRED, with("expiresAt", now.toEpochMilli()))
        for ((key, value) in listOf(
            "expiresAt" to now.toEpochMilli() + 400L * 86_400_000, "endDay" to "2026-12-26", "endDay" to "2026-02-30", "startDay" to "2026-12-25",
            "title" to "", "requester" to "a\nb", "purpose" to "x".repeat(301), "id" to "1-2-3-4-5", "format" to "xml", "metrics" to "",
        )) assertEquals("$key=$value", if (key == "metrics") null else Failure.DAMAGED, with(key, value))
        for (url in listOf("http://a.example", "https://me:pw@a.example", "https://a.example?x=1", "https://a.example#x", "https://", "x")) {
            assertEquals(url, Failure.DAMAGED, failure(link(JsonObject(whole + ("destination" to JsonObject(mapOf("url" to JsonPrimitive(url))))))))
        }
        for (key in whole.keys - setOf("destination", "android", "metrics")) {
            assertNotNull(key, failure(link(JsonObject(whole - key))))
            assertNotNull(key, failure(link(JsonObject(whole + (key to JsonNull)))))
        }
    }

    @Test
    fun `counts what this phone does not have`() {
        val metrics = """[{"type":"HKQuantityTypeIdentifierHeartRate","function":"max","interval":"hour"},
            {"type":"HKQuantityTypeIdentifierHeartRate","function":"sum"}, {"type":"HKQuantityTypeIdentifierHeartRate","function":"max","devices":"watch"},
            {"type":"HKQuantityTypeIdentifierHeartRate","function":"new"}, {"type":"HKNothing"}, {"type":"HKQuantityTypeIdentifierStepCount","function":"sum"}]"""
        val request = parse(link(JsonObject(whole - "android" + ("metrics" to Json.parseToJsonElement(metrics)))))
        assertEquals(setOf(RecordType.HEART_RATE, RecordType.STEPS), request.types.keys)
        assertEquals(4, request.unavailable)
        val selection = request.selection(setOf(RecordType.HEART_RATE))
        assertEquals(emptySet<String>(), selection.types)
        assertEquals(setOf(AggregateSeries("HeartRateRecord", "beatsPerMinute", AggregateFunction.MAX, AggregateUnit.HOUR)), selection.aggregates)
    }

    @Test
    fun `the file names only what was left on`() {
        val answered = parse(link(whole)).answered(setOf(RecordType.BLOOD_PRESSURE))
        assertEquals(2, answered.getValue("metrics").jsonArray.size)
        assertEquals(0, answered.getValue("android").jsonArray.size)
        assertEquals(whole["id"], answered["id"])
    }

    private fun send(answer: (String) -> Pair<Int, String>): Result<String> {
        val file = Files.createTempFile("request", ".zip").toFile().apply { writeText("a file") }
        val hash = MessageDigest.getInstance("SHA-256").digest("a file".toByteArray()).joinToString("") { "%02x".format(it) }
        val web = HttpServer.create(InetSocketAddress("127.0.0.1", 0), 0)
        web.createContext("/take") { exchange ->
            assertEquals("a file", exchange.requestBody.reader().readText())
            val headers = exchange.requestHeaders
            assertEquals(listOf("application/zip", "request", "submission", hash), listOf("Content-Type", "X-Puls-Request-ID", "Idempotency-Key", "X-Puls-SHA256").map(headers::getFirst))
            val (status, body) = answer(hash)
            if (status == 302) exchange.responseHeaders.add("Location", "/take")
            exchange.sendResponseHeaders(status, body.length.toLong())
            exchange.responseBody.use { it.write(body.toByteArray()) }
        }
        web.start()
        try {
            return runBlocking { runCatching { FileSender().send(file, "http://127.0.0.1:${web.address.port}/take", "request", "submission") } }
        } finally {
            web.stop(0)
            file.delete()
        }
    }

    @Test
    fun `a file has arrived only with a receipt for it`() {
        fun receipt(hash: String, text: String = "R-1", id: String = "submission") = """{"submissionID":"$id","sha256":"$hash","receipt":"$text"}"""
        assertEquals("R-1", send { 201 to receipt(it) }.getOrThrow())
        val wrong: List<(String) -> Pair<Int, String>> = listOf(
            { 202 to receipt(it) }, { 302 to receipt(it) }, { 500 to "" }, { 200 to "ok" }, { 200 to receipt("0") }, { 200 to receipt(it, "") },
            { 200 to receipt(it, id = "other") }, { 200 to receipt(it, "x".repeat(201)) }, { 200 to receipt(it) + " ".repeat(17_000) },
        )
        for ((index, answer) in wrong.withIndex()) assertTrue("$index", send(answer).exceptionOrNull() is FileSender.NotConfirmed)
    }
}
