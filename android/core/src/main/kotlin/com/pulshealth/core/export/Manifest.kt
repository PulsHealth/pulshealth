package com.pulshealth.core.export

import kotlinx.serialization.ExperimentalSerializationApi
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.add
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import kotlinx.serialization.json.putJsonObject

@OptIn(ExperimentalSerializationApi::class)
private val pretty = Json { prettyPrint = true; prettyPrintIndent = "  " }

/**
 * What the data files cannot say: the range, whether all of it could be read
 * and what is missing. The iPhone app's manifest, with `platform`; it has no
 * user, because an export knows no server.
 */
internal fun manifest(
    query: ExportQuery,
    options: ExportFiles,
    files: List<ExportedFile>,
    rows: Map<ExportDataset, Long>,
    batches: Int,
    outcome: ExportOutcome,
): String {
    val types = (query.selection.types + query.selection.aggregates.map { it.type }).sorted()
    val json = buildJsonObject {
        put("platform", "health_connect")
        put("format", options.format.wire)
        put("schemaVersion", 1)
        put("clientVersion", options.clientVersion)
        put("createdAt", query.now)
        put("startDate", query.start)
        put("endDate", query.end)
        put("timeZone", query.zone.id)
        put("complete", outcome.failures.isEmpty() && outcome.onlySince == null)
        put("types", buildJsonArray { query.selection.types.sorted().forEach { add(it) } })
        put(
            "aggregates",
            buildJsonArray {
                query.selection.aggregates.map {
                    val key = field(it.type, it.field)?.metric?.key ?: "${it.type}.${it.field}"
                    "$key|${it.function.wire}|1|${it.unit.wire}|$ALL_DEVICES"
                }.sorted().forEach { add(it) }
            },
        )
        put(
            "files",
            buildJsonArray {
                for (file in files) {
                    add(
                        buildJsonObject {
                            put("name", file.file.name)
                            put("bytes", file.file.length())
                            file.dataset?.let { put("dataset", it.wire) }
                            file.rows?.let { put("rows", it) }
                            file.type?.let { put("type", it) }
                        },
                    )
                }
            },
        )
        put("rows", JsonObject(rows.entries.associate { (dataset, count) -> dataset.wire to JsonPrimitive(count) }))
        put("batches", batches)
        putJsonObject("limitedHistory") { outcome.onlySince?.let { since -> types.forEach { put(it, since) } } }
        put("failures", issues(outcome.failures))
        put("warnings", issues(outcome.warnings))
        options.answer?.let { answer ->
            put("requestWarnings", issues(outcome.warnings))
            put("dataRequest", answer.request.answered(answer.types))
            put("submissionID", answer.submissionID)
        }
        if (options.format == ExportFormat.CSV) {
            putJsonObject("csvOptions") {
                put("layout", options.csv.layout.wire)
                put("dateFormat", options.csv.dates.wire)
                put("readableTypeNames", options.csv.readableNames)
                put("includeRecordIDs", options.csv.recordIDs)
                put("includeSourceDetails", options.csv.sourceDetails)
                put("includeMetadata", options.csv.metadata)
                options.csv.rowsPerFile?.let { put("rowsPerFile", it) }
            }
        }
    }
    return pretty.encodeToString(JsonObject.serializer(), json) + "\n"
}

private fun issues(issues: List<ExportIssue>) = buildJsonArray {
    for (issue in issues) {
        add(
            buildJsonObject {
                issue.type?.let { put("type", it) }
                put("message", issue.message)
            },
        )
    }
}
