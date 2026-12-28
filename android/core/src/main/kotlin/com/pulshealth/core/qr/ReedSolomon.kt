package com.pulshealth.core.qr

/** The error correction of a QR code, over the 256 values of a byte (0x11D). */
internal object ReedSolomon {
    private val exp = IntArray(510)
    private val log = IntArray(256)

    init {
        var x = 1
        for (i in 0 until 255) {
            exp[i] = x
            exp[i + 255] = x
            log[x] = i
            x = x shl 1
            if (x > 255) x = x xor 0x11D
        }
    }

    private fun times(a: Int, b: Int) = if (a == 0 || b == 0) 0 else exp[log[a] + log[b]]
    private fun over(a: Int, b: Int) = if (a == 0) 0 else exp[log[a] + 255 - log[b]]

    /** [polynomial] at [x], its lowest power first. */
    private fun value(polynomial: IntArray, x: Int) = polynomial.foldRight(0) { c, sum -> times(sum, x) xor c }

    /** Puts right up to half as many bytes as there are for [correction]. False when more are wrong. */
    fun correct(block: IntArray, correction: Int): Boolean {
        val syndromes = syndromes(block, correction)
        if (syndromes.all { it == 0 }) return true

        // Berlekamp-Massey: the shortest polynomial whose zeros are the wrong places.
        var locator = IntArray(correction + 1).also { it[0] = 1 }
        var before = locator.copyOf()
        var errors = 0
        var shift = 1
        var lastDiscrepancy = 1
        for (n in 0 until correction) {
            var discrepancy = syndromes[n]
            for (i in 1..errors) discrepancy = discrepancy xor times(locator[i], syndromes[n - i])
            if (discrepancy == 0) {
                shift++
                continue
            }
            val factor = over(discrepancy, lastDiscrepancy)
            val next = locator.copyOf()
            for (i in shift..correction) next[i] = next[i] xor times(factor, before[i - shift])
            if (2 * errors <= n) {
                errors = n + 1 - errors
                before = locator
                lastDiscrepancy = discrepancy
                shift = 1
            } else {
                shift++
            }
            locator = next
        }
        if (errors > correction / 2) return false

        // Forney: by how much each is wrong.
        val evaluator = IntArray(correction) { i -> (0..i).fold(0) { sum, j -> sum xor times(syndromes[j], locator[i - j]) } }
        val slope = IntArray(correction) { i -> if (i % 2 == 0) locator[i + 1] else 0 }
        var found = 0
        for (i in block.indices) {
            val power = block.size - 1 - i
            val inverse = exp[(255 - power) % 255]
            if (value(locator, inverse) != 0) continue
            found++
            block[i] = block[i] xor times(exp[power], over(value(evaluator, inverse), value(slope, inverse).takeIf { it != 0 } ?: return false))
        }
        return found == errors && syndromes(block, correction).all { it == 0 }
    }

    private fun syndromes(block: IntArray, correction: Int) = IntArray(correction) { i ->
        block.fold(0) { sum, byte -> times(sum, exp[i]) xor byte }
    }
}
