package com.pulshealth.sync

import com.pulshealth.core.ChangesPage
import com.pulshealth.core.HealthRecord
import com.pulshealth.core.SourceRecord
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertSame
import org.junit.Test

class WholeChangesTest {
    private fun record(id: Int) = SourceRecord(HealthRecord("$id", "WeightRecord", id.toLong(), id.toLong()))

    /** Android 14: what apps wrote in one go is never split, and a page ends after the one that fills it. */
    private val written = (0 until 1_780).chunked(37)

    private fun step(token: String, size: Int): NamedChanges {
        var next = token.toInt()
        val named = mutableListOf<Int>()
        while (next < written.size && named.size < size) named += written[next++]
        return NamedChanges(named.map { "$it" }, listOf("gone$token"), "$next", next < written.size)
    }

    @Test
    fun `records that a page names and leaves out are read by themselves`() = runBlocking {
        val sent = mutableListOf<String>()
        var token = "0"
        var alone = 0
        do {
            val named = step(token, 1_000)
            val page = ChangesPage.Page(named.written.takeLast(1_000).map { record(it.toInt()) }, emptyList(), named.nextToken, named.hasMore)
                .whole(token, { step(it, 100) }) { id -> alone++; record(id.toInt()) }
            sent += page.records.map { it.record.id }
            token = page.nextToken
        } while (page.hasMore)
        assertEquals((0 until 1_780).map { "$it" }, sent)
        // The first page names 28 lots of 37, and the walk ends with the 30th.
        assertEquals(30 * 37 - 1_000, alone)
    }

    @Test
    fun `a record that is gone by now is left out, and its deletion kept`() = runBlocking {
        val page = ChangesPage.Page((0 until 1_000).map(::record), emptyList(), "28", true)
            .whole("0", { step(it, 100) }) { null }
        assertEquals(1_000, page.records.size)
        assertEquals("gone0", page.deletions.first())
    }

    @Test
    fun `any other page is taken as it is`() = runBlocking {
        val page = ChangesPage.Page(listOf(record(1)), listOf("2"), "3", hasMore = false)
        assertSame(page, page.whole("0", { error("asked") }) { error("read") })
    }
}
