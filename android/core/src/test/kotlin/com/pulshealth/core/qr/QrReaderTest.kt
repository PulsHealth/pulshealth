package com.pulshealth.core.qr

import java.math.BigInteger
import java.util.Random
import kotlin.math.cos
import kotlin.math.sin
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

/** Reads codes that another program made (segno, in `qr-codes.txt`), versions 1 to 40. */
class QrReaderTest {
    private val codes: Map<String, Modules> = javaClass.getResource("/qr-codes.txt")!!.readText().trim().split("\n\n").associate { code ->
        val rows = code.lines()
        val modules = Modules(rows.size - 1)
        rows.drop(1).forEachIndexed { y, row ->
            val bits = BigInteger(row, 16)
            for (x in 0 until modules.size) modules[x, y] = bits.testBit(x)
        }
        rows.first() to modules
    }

    /** The code on grey paper, turned, seen on a slant, in uneven light and with noise. */
    private fun picture(code: Modules, module: Double, turn: Double = 0.0, tilt: Double = 0.0, noise: Int = 0): GreyImage {
        val side = ((code.size + 8) * module * 1.6).toInt()
        val random = Random(7)
        val bytes = ByteArray(side * side)
        for (y in 0 until side) for (x in 0 until side) {
            // Four looks per point, which is what a lens does to an edge.
            var dark = 0
            for (part in 0 until 4) {
                val u = x + part % 2 * 0.5 - side / 2.0
                val v = y + part / 2 * 0.5 - side / 2.0
                val depth = 1 + tilt * v / side
                val a = (u * cos(turn) + v * sin(turn)) / depth / module + code.size / 2.0
                val b = (v * cos(turn) - u * sin(turn)) / depth / module + code.size / 2.0
                if (a >= 0 && b >= 0 && a < code.size && b < code.size && code[a.toInt(), b.toInt()]) dark++
            }
            val light = 0.55 + 0.45 * x / side
            val tone = (210 - dark * 42) * light + if (noise > 0) random.nextInt(2 * noise) - noise else 0
            bytes[y * side + x] = tone.toInt().coerceIn(0, 255).toByte()
        }
        return GreyImage(side, side, bytes)
    }

    @Test
    fun `every size is read as it was written`() {
        assertEquals(setOf(21, 45, 77, 177), codes.values.map { it.size }.toSet() intersect setOf(21, 45, 77, 177))
        for ((text, code) in codes) assertEquals(text, QrSymbol.text(code))
        for ((text, code) in codes) assertEquals(text, QrReader.read(picture(code, 4.0)))
    }

    @Test
    fun `turned, on a slant and in poor light`() {
        for ((text, code) in codes.filterValues { it.size in 30..100 }) {
            for (turn in listOf(0.2, 1.4, 3.3, 5.0)) {
                assertEquals("${code.size} turned $turn", text, QrReader.read(picture(code, 6.0, turn, tilt = 0.3, noise = 12)))
            }
        }
    }

    @Test
    fun `a stain is put right, and too large a one is never misread`() {
        val (text, code) = codes.entries.first { it.value.size == 77 }
        fun stained(side: Int) = Modules(code.size).also { copy ->
            for (y in 0 until code.size) for (x in 0 until code.size) copy[x, y] = code[x, y] || x in 30 until 30 + side && y in 40 until 40 + side
        }
        assertEquals(text, QrSymbol.text(stained(14)))
        assertNull(QrSymbol.text(stained(36)))
    }

    @Test
    fun `a picture without a code`() {
        val random = Random(1)
        assertNull(QrReader.read(GreyImage(640, 480, ByteArray(640 * 480) { random.nextInt(256).toByte() })))
        assertNull(QrReader.read(GreyImage(640, 480, ByteArray(640 * 480) { 90 })))
    }
}
