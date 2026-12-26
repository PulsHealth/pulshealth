package com.pulshealth.core

import com.pulshealth.core.ServerException.Problem
import com.sun.net.httpserver.HttpExchange
import com.sun.net.httpserver.HttpServer
import java.net.InetSocketAddress
import java.util.zip.GZIPInputStream
import kotlinx.coroutines.runBlocking
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class HttpRecordsServerTest {
    private val answers = ArrayDeque<Triple<Int, String, Map<String, String>>>()
    private val bodies = mutableListOf<String>()
    private val requests = mutableListOf<HttpExchange>()
    private val waits = mutableListOf<Long>()
    private val web = HttpServer.create(InetSocketAddress("127.0.0.1", 0), 0).apply {
        createContext("/base/") { exchange ->
            requests += exchange
            if (exchange.requestMethod == "POST") {
                val body = exchange.requestBody.readBytes()
                bodies += if (body.isEmpty()) "" else GZIPInputStream(body.inputStream()).reader().readText()
            }
            val (status, body, headers) = answers.removeFirst()
            headers.forEach { (name, value) -> exchange.responseHeaders.add(name, value) }
            exchange.sendResponseHeaders(status, body.toByteArray().size.toLong().let { if (it == 0L) -1 else it })
            exchange.responseBody.use { it.write(body.toByteArray()) }
        }
        start()
    }
    private val server = HttpRecordsServer(
        "http://127.0.0.1:${web.address.port}/base", "secret", "user", Sender("d", "1", "UTC"), pause = { waits += it },
    )

    @After
    fun stop() = web.stop(0)

    private fun answer(status: Int, body: String = "", headers: Map<String, String> = emptyMap()) {
        answers += Triple(status, body, headers)
    }

    private fun send() = runBlocking { server.send(Upload(deletions = listOf("x")), "manual") }

    private fun problem(action: suspend () -> Unit): ServerException = runBlocking {
        try {
            action()
        } catch (e: ServerException) {
            return@runBlocking e
        }
        throw AssertionError("no failure")
    }

    @Test
    fun `sends headers and reads the answer`() {
        answer(200, """{"added":1,"revised":2,"unchanged":3,"deleted":4,"rejected":[{"id":"a","error":"odd"}],"later":{}}""")
        val answer = send()
        assertTrue(answer.bytes > 0)
        assertEquals(UploadAnswer(1, 2, 3, 4, listOf(RejectedRecord("a", "odd"))), answer.copy(bytes = 0))
        val headers = requests.single().requestHeaders
        assertEquals("/base/v1/records", requests.single().requestURI.path)
        assertEquals("Bearer secret", headers.getFirst("Authorization"))
        assertEquals("user", headers.getFirst("X-User-ID"))
    }

    @Test
    fun `lists what the server has`() {
        answer(200, """{"ids":[["a",12],["b",null]]}""")
        assertEquals(setOf("a", "b"), runBlocking { server.recordIDs("StepsRecord", 1, 2) })
        assertEquals("platform=health_connect&type=StepsRecord&deviceID=d&from=1&to=2", requests.single().requestURI.query)
    }

    @Test
    fun `tries again with the very same body`() {
        answer(500)
        answer(429, headers = mapOf("Retry-After" to "7"))
        answer(200)
        send()
        assertEquals(1, bodies.toSet().size)
        assertEquals(3, bodies.size)
        assertEquals(7_000L, waits[1])
    }

    @Test
    fun `gives up after five tries, or at once when told to wait long`() {
        repeat(5) { answer(503) }
        assertEquals(Problem.BUSY, problem { send() }.problem)
        assertEquals(5, bodies.size)
        answer(503, headers = mapOf("Retry-After" to "3600"))
        assertEquals(Problem.BUSY, problem { send() }.problem)
        assertEquals(6, bodies.size)
    }

    @Test
    fun `refusals are not repeated, and never show the token`() {
        for ((status, expected) in mapOf(
            400 to Problem.REFUSED, 401 to Problem.WRONG_TOKEN, 403 to Problem.WRONG_USER,
            404 to Problem.NEEDS_UPDATE, 413 to Problem.REFUSED, 302 to Problem.NOT_TRUSTED,
        )) {
            answer(status, """{"error":"bad secret"}""", mapOf("Location" to "/elsewhere"))
            val failure = problem { send() }
            assertEquals(expected, failure.problem)
            assertFalse(failure.message!!.contains("secret"))
        }
        assertEquals(6, requests.size)
    }

    @Test
    fun `needs a server that says it takes records`() {
        answer(200, """{"features":["batches","records"]}""")
        runBlocking { server.requireRecords() }
        for (body in listOf("""{"features":["batches"]}""", "<html>")) {
            answer(200, body)
            assertEquals(Problem.NEEDS_UPDATE, problem { server.requireRecords() }.problem)
        }
        web.stop(0)
        assertEquals(Problem.UNREACHABLE, problem { server.requireRecords() }.problem)
    }

    @Test
    fun `an invitation is a new person with a token of their own`() {
        answer(200, """{"features":["records","invitations"]}""")
        assertTrue(runBlocking { server.takesRequests() })
        answer(200, """{"features":["records"]}""")
        assertFalse(runBlocking { server.takesRequests() })
        answer(201, """{"userID":"5EA4D000-0000-4000-8000-000000000002","token":"theirs"}""")
        val code = runBlocking { server.invite() }
        assertEquals(PairingCode("http://127.0.0.1:${web.address.port}/base", "theirs", "5ea4d000-0000-4000-8000-000000000002"), code)
        assertEquals("POST /base/v1/invitations", requests.last().let { "${it.requestMethod} ${it.requestURI.path}" })
        answer(200, "{}")
        assertEquals(Problem.NEEDS_UPDATE, problem { server.invite() }.problem)
        answer(403)
        assertEquals(Problem.WRONG_USER, problem { server.invite() }.problem)
    }
}
