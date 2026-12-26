package com.pulshealth.core

import java.security.MessageDigest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

/** Every expected code was read back by a scanner, and is the same square for square as another encoder's. */
class QrCodeTest {
    private fun draw(text: String) = QrCode.of(text)!!.let { code ->
        (0 until code.size).joinToString("\n") { y -> (0 until code.size).joinToString("") { x -> if (code[x, y]) "#" else "." } }
    }

    @Test
    fun `draws a short text`() = assertEquals(
        """
        #######..#....#######
        #.....#...#.#.#.....#
        #.###.#.###...#.###.#
        #.###.#.#####.#.###.#
        #.###.#.#.#.#.#.###.#
        #.....#.##..#.#.....#
        #######.#.#.#.#######
        ........##.#.........
        #.#####...#.#.#####..
        ###.##.#...#..#.#####
        .##...#.#.###....###.
        ...#.#.#..#.##..###..
        #.#.###..#.#.##.#....
        ........#.....####.##
        #######..#.##..#..##.
        #.....#.#####...###.#
        #.###.#.#.#####.##.##
        #.###.#.#.##.####.#..
        #.###.#.#.######.#...
        #.....#.....##.##.#..
        #######.#...######.#.
        """.trimIndent(),
        draw("puls://xx?puls"),
    )

    @Test
    fun `draws links of every length`() {
        val expected = mapOf(
            100 to "21ba6f0f739fcbfc1be600300dacc0f6a4302cb755a17e5b6656dc7d9d05882a",
            1000 to "061489645d45a53c20dee261e5d74e88ad570d67307647c0f62d35f1d01d3d41",
            2953 to "cae54eb818094bfc1375baf126fc056800e2e1d1c4b91b80b90ddb08cf91960c",
        )
        for ((length, hash) in expected) {
            val drawn = MessageDigest.getInstance("SHA-256").digest(draw("puls://xx?".repeat(300).take(length)).toByteArray())
            assertEquals(hash, drawn.joinToString("") { "%02x".format(it) })
        }
        assertNull(QrCode.of("a".repeat(2954)))
    }
}
