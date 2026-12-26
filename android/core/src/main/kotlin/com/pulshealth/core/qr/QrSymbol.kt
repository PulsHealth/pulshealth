package com.pulshealth.core.qr

import java.io.ByteArrayOutputStream

/** The squares of a QR code, true where dark. */
class Modules(val size: Int) {
    private val dark = BooleanArray(size * size)
    operator fun get(x: Int, y: Int) = dark[y * size + x]
    operator fun set(x: Int, y: Int, value: Boolean) { dark[y * size + x] = value }
}

/** From the squares to the text (ISO/IEC 18004). Null when they are no code, or too much of it is wrong. */
object QrSymbol {
    fun text(modules: Modules): String? = bytes(modules)?.let { segments(it, (modules.size - 17) / 4) }

    private fun bytes(modules: Modules): ByteArray? {
        val size = modules.size
        if (size !in 21..177 || size % 4 != 1) return null
        val version = (size - 17) / 4
        val format = format(modules) ?: return null
        val level = Level.entries.first { it.bits == format shr 3 }
        val mask = format and 7

        // The data, from the lower right in columns of two, up and down in turn.
        val reserved = reserved(version)
        val blocks = level.blocks[version - 1]
        val correction = level.correction[version - 1]
        val total = (0 until size * size).count { !reserved[it % size, it / size] } / 8
        val codewords = IntArray(total)
        var bit = 0
        var right = size - 1
        while (right > 0) {
            if (right == 6) right-- // the upright timing line
            val upward = ((right + 1) and 2) == 0
            for (step in 0 until size) {
                val y = if (upward) size - 1 - step else step
                for (x in right downTo right - 1) {
                    if (reserved[x, y]) continue
                    if (bit < total * 8 && modules[x, y] != masked(mask, x, y)) {
                        codewords[bit / 8] = codewords[bit / 8] or (0x80 shr bit % 8)
                    }
                    bit++
                }
            }
            right -= 2
        }

        // They are spread over blocks, the last of which may hold one byte more.
        val shortBlocks = blocks - total % blocks
        val shortData = total / blocks - correction
        val parts = Array(blocks) { IntArray(shortData + correction + if (it < shortBlocks) 0 else 1) }
        var next = 0
        for (i in 0..shortData) for (b in 0 until blocks) {
            if (i < shortData || b >= shortBlocks) parts[b][i] = codewords[next++]
        }
        for (i in 0 until correction) for (part in parts) part[part.size - correction + i] = codewords[next++]
        val out = ByteArrayOutputStream()
        for (part in parts) {
            if (!ReedSolomon.correct(part, correction)) return null
            for (i in 0 until part.size - correction) out.write(part[i])
        }
        return out.toByteArray()
    }

    /** Correction level and mask, which stand there twice, each good for three wrong squares. */
    private fun format(modules: Modules): Int? {
        val size = modules.size
        var first = 0
        var second = 0
        for (i in 0 until 15) {
            // Bit 14 first.
            val a = when {
                i < 6 -> modules[i, 8]
                i < 8 -> modules[i + 1, 8]
                i == 8 -> modules[8, 7]
                else -> modules[8, 14 - i]
            }
            val b = if (i < 7) modules[8, size - 1 - i] else modules[size - 15 + i, 8]
            first = first shl 1 or if (a) 1 else 0
            second = second shl 1 or if (b) 1 else 0
        }
        val best = (0 until 32).minBy { minOf(distance(first, formatCode(it)), distance(second, formatCode(it))) }
        return best.takeIf { minOf(distance(first, formatCode(it)), distance(second, formatCode(it))) <= 3 }
    }

    private fun formatCode(data: Int): Int {
        var rest = data
        repeat(10) { rest = rest shl 1 xor (rest ushr 9) * 0x537 }
        return (data shl 10 or rest) xor 0x5412
    }

    private fun distance(a: Int, b: Int) = Integer.bitCount(a xor b)

    /** Everything that isn't data: the finders, the timing lines, the alignment marks and what says format and version. */
    private fun reserved(version: Int): Modules {
        val size = version * 4 + 17
        val reserved = Modules(size)
        fun fill(x: Int, y: Int, width: Int, height: Int) {
            for (dy in 0 until height) for (dx in 0 until width) reserved[x + dx, y + dy] = true
        }
        fill(0, 0, 9, 9)
        fill(size - 8, 0, 8, 9)
        fill(0, size - 8, 9, 8)
        fill(6, 0, 1, size)
        fill(0, 6, size, 1)
        val marks = alignment(version)
        for (x in marks) for (y in marks) {
            val finder = x == 6 && y == 6 || x == 6 && y == marks.last() || x == marks.last() && y == 6
            if (!finder) fill(x - 2, y - 2, 5, 5)
        }
        if (version >= 7) {
            fill(size - 11, 0, 3, 6)
            fill(0, size - 11, 6, 3)
        }
        return reserved
    }

    /** The middles of the alignment marks, in both directions. */
    internal fun alignment(version: Int): List<Int> {
        if (version == 1) return emptyList()
        val count = version / 7 + 2
        val step = if (version == 32) 26 else (version * 4 + count * 2 + 1) / (count * 2 - 2) * 2
        return listOf(6) + (count - 2 downTo 0).map { version * 4 + 10 - it * step }
    }

    private fun masked(mask: Int, x: Int, y: Int) = when (mask) {
        0 -> (x + y) % 2
        1 -> y % 2
        2 -> x % 3
        3 -> (x + y) % 3
        4 -> (x / 3 + y / 2) % 2
        5 -> x * y % 2 + x * y % 3
        6 -> (x * y % 2 + x * y % 3) % 2
        else -> ((x + y) % 2 + x * y % 3) % 2
    } == 0

    /** Numbers, capitals and bytes, which is all that a link needs. */
    private fun segments(bytes: ByteArray, version: Int): String? {
        val length = if (version < 10) 0 else if (version < 27) 1 else 2
        var at = 0
        fun left() = bytes.size * 8 - at
        fun read(count: Int): Int {
            var value = 0
            repeat(count) {
                value = value shl 1 or (bytes[at / 8].toInt() shr (7 - at % 8) and 1)
                at++
            }
            return value
        }
        val out = ByteArrayOutputStream()
        while (left() >= 4) {
            val mode = read(4)
            if (mode == 0) break
            val lengthBits = when (mode) {
                1 -> 10 + 2 * length
                2 -> 9 + 2 * length
                4 -> if (length == 0) 8 else 16
                7 -> { // names the alphabet; a link has only plain letters
                    if (left() < 8 || read(8) >= 128) return null
                    continue
                }
                else -> return null
            }
            if (left() < lengthBits) return null
            var count = read(lengthBits)
            when (mode) {
                1 -> while (count > 0) {
                    val digits = minOf(count, 3)
                    val bits = digits * 3 + 1
                    if (left() < bits) return null
                    out.write(read(bits).toString().padStart(digits, '0').toByteArray())
                    count -= digits
                }
                2 -> while (count > 0) {
                    val bits = if (count > 1) 11 else 6
                    if (left() < bits) return null
                    val value = read(bits)
                    if (count > 1) out.write(LETTERS.getOrNull(value / 45)?.code ?: return null)
                    out.write(LETTERS[value % 45].code)
                    count -= 2
                }
                else -> {
                    if (left() < count * 8) return null
                    repeat(count) { out.write(read(8)) }
                }
            }
        }
        return out.toString(Charsets.UTF_8.name())
    }

    private const val LETTERS = "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ $%*+-./:"
}
