package com.pulshealth.core

/**
 * A QR code of a text (ISO/IEC 18004), as bytes. The app takes no outside
 * libraries, and Android has no encoder of its own.
 */
class QrCode private constructor(val size: Int, private val modules: BooleanArray) {
    /** Whether the square is dark. */
    operator fun get(x: Int, y: Int) = modules[y * size + x]

    companion object {
        /** Null when the text is too long for any code. */
        fun of(text: String): QrCode? {
            val bytes = text.toByteArray()
            // Short ones can also be read with a part covered; a long one needs its squares larger.
            for (level in listOf(MEDIUM, LOW)) {
                for (version in 1..if (level === MEDIUM) 15 else 40) {
                    val space = level.dataBytes(version)
                    if (bytes.size + (if (version < 10) 2 else 3) > space) continue
                    return Drawing(version, level, codewords(bytes, version, level)).best()
                }
            }
            return null
        }

        private fun codewords(bytes: ByteArray, version: Int, level: Level): ByteArray {
            val bits = StringBuilder()
            fun add(value: Int, count: Int) = bits.append(value.toString(2).padStart(count, '0'))
            add(0b0100, 4) // the text is bytes
            add(bytes.size, if (version < 10) 8 else 16)
            for (byte in bytes) add(byte.toInt() and 0xff, 8)
            val space = level.dataBytes(version) * 8
            bits.append("0".repeat(minOf(4, space - bits.length)))
            bits.append("0".repeat((8 - bits.length % 8) % 8))
            val data = ByteArray(space / 8) { index ->
                if (index * 8 < bits.length) bits.substring(index * 8, index * 8 + 8).toInt(2).toByte()
                else if ((index - bits.length / 8) % 2 == 0) 0xec.toByte() else 0x11
            }
            return withCorrection(data, version, level)
        }

        /** Cuts the data into blocks, each with its own correction, and takes one byte of each in turn. */
        private fun withCorrection(data: ByteArray, version: Int, level: Level): ByteArray {
            val count = level.blocks[version - 1]
            val each = level.correction[version - 1]
            val total = rawBytes(version)
            val short = count - total % count
            val length = total / count - each
            val divisor = divisor(each)
            var at = 0
            val blocks = List(count) { index ->
                val size = length + if (index < short) 0 else 1
                data.copyOfRange(at, at + size).also { at += size }
            }
            val corrections = blocks.map { remainder(it, divisor) }
            val out = ArrayList<Byte>(total)
            for (i in 0..length) blocks.forEach { if (i < it.size) out += it[i] }
            for (i in 0 until each) corrections.forEach { out += it[i] }
            return out.toByteArray()
        }

        /** Reed-Solomon over GF(2^8) modulo x^8 + x^4 + x^3 + x^2 + 1. */
        private fun times(a: Int, b: Int): Int {
            var product = 0
            for (bit in 7 downTo 0) {
                product = (product shl 1) xor ((product ushr 7) * 0x11d)
                product = product xor (((b ushr bit) and 1) * a)
            }
            return product
        }

        private fun divisor(degree: Int): IntArray {
            val result = IntArray(degree).also { it[degree - 1] = 1 }
            var root = 1
            repeat(degree) {
                for (i in result.indices) {
                    result[i] = times(result[i], root) xor if (i + 1 < degree) result[i + 1] else 0
                }
                root = times(root, 2)
            }
            return result
        }

        private fun remainder(data: ByteArray, divisor: IntArray): ByteArray {
            val result = IntArray(divisor.size)
            for (byte in data) {
                val factor = (byte.toInt() and 0xff) xor result[0]
                result.copyInto(result, 0, 1)
                result[result.lastIndex] = 0
                for (i in result.indices) result[i] = result[i] xor times(divisor[i], factor)
            }
            return ByteArray(result.size) { result[it].toByte() }
        }

        /** What fits between the fixed patterns, data and correction together. */
        private fun rawBytes(version: Int): Int {
            var bits = (16 * version + 128) * version + 64
            if (version >= 2) {
                val marks = version / 7 + 2
                bits -= (25 * marks - 10) * marks - 55
                if (version >= 7) bits -= 36
            }
            return bits / 8
        }

        private fun Level.dataBytes(version: Int) = rawBytes(version) - correction[version - 1] * blocks[version - 1]

        private val LOW = Level(
            0b01,
            intArrayOf(
                7, 10, 15, 20, 26, 18, 20, 24, 30, 18, 20, 24, 26, 30, 22, 24, 28, 30, 28, 28,
                28, 28, 30, 30, 26, 28, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30,
            ),
            intArrayOf(
                1, 1, 1, 1, 1, 2, 2, 2, 2, 4, 4, 4, 4, 4, 6, 6, 6, 6, 7, 8,
                8, 9, 9, 10, 12, 12, 12, 13, 14, 15, 16, 17, 18, 19, 19, 20, 21, 22, 24, 25,
            ),
        )
        private val MEDIUM = Level(
            0b00,
            intArrayOf(10, 16, 26, 18, 24, 16, 18, 22, 22, 26, 30, 22, 22, 24, 24),
            intArrayOf(1, 1, 1, 2, 2, 4, 4, 4, 5, 5, 5, 8, 9, 9, 10),
        )
    }

    /** How much of a code may be unreadable: the correction bytes of a block and the blocks, by version. */
    private class Level(val bits: Int, val correction: IntArray, val blocks: IntArray)

    private class Drawing(private val version: Int, private val level: Level, private val codewords: ByteArray) {
        private val size = version * 4 + 17
        private val modules = BooleanArray(size * size)
        private val fixed = BooleanArray(size * size)

        fun best(): QrCode {
            patterns()
            data()
            return (0..7).map(::masked).minBy { it.penalty() }
        }

        private fun set(x: Int, y: Int, dark: Boolean) {
            modules[y * size + x] = dark
            fixed[y * size + x] = true
        }

        private fun patterns() {
            for (i in 0 until size) {
                set(6, i, i % 2 == 0)
                set(i, 6, i % 2 == 0)
            }
            for ((cx, cy) in listOf(3 to 3, size - 4 to 3, 3 to size - 4)) {
                for (dy in -4..4) for (dx in -4..4) {
                    val ring = maxOf(kotlin.math.abs(dx), kotlin.math.abs(dy))
                    if (cx + dx in 0 until size && cy + dy in 0 until size) set(cx + dx, cy + dy, ring != 2 && ring != 4)
                }
            }
            val marks = marks()
            for (x in marks) for (y in marks) {
                val corner = (x == 6 && y == 6) || (x == 6 && y == marks.last()) || (x == marks.last() && y == 6)
                if (corner) continue
                for (dy in -2..2) for (dx in -2..2) {
                    set(x + dx, y + dy, maxOf(kotlin.math.abs(dx), kotlin.math.abs(dy)) != 1)
                }
            }
            format(0) { x, y, dark -> set(x, y, dark) }
            if (version >= 7) {
                var rest = version
                repeat(12) { rest = (rest shl 1) xor ((rest ushr 11) * 0x1f25) }
                val bits = (version shl 12) or rest
                for (i in 0..17) {
                    val dark = (bits ushr i) and 1 == 1
                    set(size - 11 + i % 3, i / 3, dark)
                    set(i / 3, size - 11 + i % 3, dark)
                }
            }
        }

        /** The centres of the small squares, on both axes. */
        private fun marks(): List<Int> {
            if (version == 1) return emptyList()
            val count = version / 7 + 2
            val step = (version * 8 + count * 3 + 5) / (count * 4 - 4) * 2
            return listOf(6) + (count - 2 downTo 0).map { size - 7 - it * step }
        }

        private fun format(mask: Int, set: (Int, Int, Boolean) -> Unit) {
            val data = (level.bits shl 3) or mask
            var rest = data
            repeat(10) { rest = (rest shl 1) xor ((rest ushr 9) * 0x537) }
            val bits = ((data shl 10) or rest) xor 0x5412
            fun dark(i: Int) = (bits ushr i) and 1 == 1
            for (i in 0..5) set(8, i, dark(i))
            set(8, 7, dark(6))
            set(8, 8, dark(7))
            set(7, 8, dark(8))
            for (i in 9..14) set(14 - i, 8, dark(i))
            for (i in 0..7) set(size - 1 - i, 8, dark(i))
            for (i in 8..14) set(8, size - 15 + i, dark(i))
            set(8, size - 8, true)
        }

        /** Two columns at a time from the right, up and down in turn. */
        private fun data() {
            var bit = 0
            var right = size - 1
            while (right >= 1) {
                if (right == 6) right = 5
                for (step in 0 until size) {
                    val up = (right + 1) and 2 == 0
                    val y = if (up) size - 1 - step else step
                    for (x in listOf(right, right - 1)) {
                        if (fixed[y * size + x] || bit >= codewords.size * 8) continue
                        modules[y * size + x] = (codewords[bit / 8].toInt() ushr (7 - bit % 8)) and 1 == 1
                        bit++
                    }
                }
                right -= 2
            }
        }

        private fun masked(mask: Int): QrCode {
            val result = modules.copyOf()
            for (y in 0 until size) for (x in 0 until size) {
                if (fixed[y * size + x]) continue
                val flip = when (mask) {
                    0 -> (x + y) % 2
                    1 -> y % 2
                    2 -> x % 3
                    3 -> (x + y) % 3
                    4 -> (x / 3 + y / 2) % 2
                    5 -> x * y % 2 + x * y % 3
                    6 -> (x * y % 2 + x * y % 3) % 2
                    else -> ((x + y) % 2 + x * y % 3) % 2
                } == 0
                if (flip) result[y * size + x] = !result[y * size + x]
            }
            format(mask) { x, y, dark -> result[y * size + x] = dark }
            return QrCode(size, result)
        }
    }

    /** How hard it is to read: long runs, blocks, and what looks like a corner. */
    private fun penalty(): Int {
        var penalty = 0
        fun line(at: (Int) -> Boolean) {
            var run = 0
            for (i in 0 until size) {
                run = if (i > 0 && at(i) == at(i - 1)) run + 1 else 1
                if (run == 5) penalty += 3 else if (run > 5) penalty++
            }
            for (i in 0..size - 7) {
                if (!CORNER.indices.all { at(i + it) == CORNER[it] }) continue
                fun light(range: IntRange) = range.all { it !in 0 until size || !at(it) }
                if (light(i - 4 until i)) penalty += 40
                if (light(i + 7..i + 10)) penalty += 40
            }
        }
        for (i in 0 until size) {
            line { this[it, i] }
            line { this[i, it] }
        }
        for (y in 0 until size - 1) for (x in 0 until size - 1) {
            val dark = this[x, y]
            if (dark == this[x + 1, y] && dark == this[x, y + 1] && dark == this[x + 1, y + 1]) penalty += 3
        }
        val dark = modules.count { it } * 20 - modules.size * 10
        return penalty + kotlin.math.abs(dark) / modules.size * 10
    }
}

private val CORNER = booleanArrayOf(true, false, true, true, true, false, true)
