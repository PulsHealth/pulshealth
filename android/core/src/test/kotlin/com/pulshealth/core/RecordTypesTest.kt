package com.pulshealth.core

import java.io.File
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assume.assumeTrue
import org.junit.Test

class RecordTypesTest {
    @Test
    fun `names and units are the server's`() {
        val file = File(System.getProperty("puls.metrics"))
        // It arrives in main together with the server's side.
        assumeTrue("no metrics.json in this checkout", file.exists())
        val types = Json.parseToJsonElement(file.readText()).jsonObject.getValue("platforms").jsonObject
            .getValue("health_connect").jsonObject.getValue("types").jsonObject
        for (type in RecordType.entries) {
            val known = types.getValue(type.wire).jsonObject
            assertEquals(type.permission, known.getValue("permission").jsonPrimitive.content)
            assertEquals(
                type.fields,
                known.getValue("fields").jsonObject.mapValues { it.value.jsonObject.getValue("unit").jsonPrimitive.content },
            )
        }
    }
}
