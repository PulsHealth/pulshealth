package com.pulshealth.sync

import com.pulshealth.core.ChangesPage
import com.pulshealth.core.SourceRecord

/** What a few changes name, without the records themselves. */
internal class NamedChanges(
    val written: List<String>,
    val deleted: List<String>,
    val nextToken: String,
    val hasMore: Boolean,
)

/**
 * All records of a page of changes. The Health Connect that Android 14 came
 * with hands over at most 1,000 records of a page, also when the page names
 * more, and moves its bookmark past those it left out without a word. So a page
 * of exactly that many is walked again from [token] in small steps, and what
 * was left out is read by its ID.
 */
internal suspend fun ChangesPage.Page.whole(
    token: String,
    step: suspend (token: String) -> NamedChanges,
    read: suspend (id: String) -> SourceRecord?,
): ChangesPage.Page {
    if (records.size != RECORDS_AT_MOST) return this
    val known = records.associateBy { it.record.id }
    val written = LinkedHashSet<String>()
    val deleted = LinkedHashSet<String>()
    var next = token
    var hasMore: Boolean
    do {
        val few = step(next)
        written += few.written
        deleted += few.deleted
        next = few.nextToken
        hasMore = few.hasMore
    } while (hasMore && written.size < RECORDS_AT_MOST)
    // The bookmark is where the walk ended, so only what it named counts.
    // A record that is gone by now comes as a deletion later.
    return ChangesPage.Page(written.mapNotNull { known[it] ?: read(it) }, deleted.toList(), next, hasMore)
}

internal const val RECORDS_AT_MOST = 1_000
