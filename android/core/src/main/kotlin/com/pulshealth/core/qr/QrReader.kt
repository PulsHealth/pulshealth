package com.pulshealth.core.qr

import kotlin.math.abs
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow
import kotlin.math.roundToInt

/** A grey picture, as a camera gives it: a byte for each point, [stride] bytes from one row to the next. */
class GreyImage(val width: Int, val height: Int, private val bytes: ByteArray, private val stride: Int = width) {
    operator fun get(x: Int, y: Int) = bytes[y * stride + x].toInt() and 0xFF
}

/**
 * Finds a QR code in a picture and reads it. Written here because Android itself
 * can't, and the app uses no library that isn't Android's or Kotlin's.
 */
object QrReader {
    fun read(image: GreyImage): String? {
        if (image.width < 40 || image.height < 40) return null
        val picture = Picture(image)
        val finders = finders(picture)
        for (corners in corners(finders)) read(picture, corners)?.let { return it }
        return null
    }

    // Dark and light

    /** Each point is dark or light compared with its surroundings, so a shadow does no harm. */
    private class Picture(image: GreyImage) {
        val width = image.width
        val height = image.height
        private val dark = BooleanArray(width * height)

        init {
            val columns = (width + BLOCK - 1) / BLOCK
            val rows = (height + BLOCK - 1) / BLOCK
            val levels = Array(rows) { IntArray(columns) }
            for (row in 0 until rows) for (column in 0 until columns) {
                var sum = 0
                var count = 0
                var low = 255
                var high = 0
                for (y in row * BLOCK until min(height, row * BLOCK + BLOCK)) {
                    for (x in column * BLOCK until min(width, column * BLOCK + BLOCK)) {
                        val value = image[x, y]
                        sum += value
                        count++
                        low = min(low, value)
                        high = max(high, value)
                    }
                }
                levels[row][column] = if (high - low > CONTRAST) {
                    sum / count
                } else if (row > 0 && column > 0) {
                    // One tone only: dark if darker than what is around, or else paper.
                    val around = (levels[row - 1][column] + levels[row][column - 1] * 2 + levels[row - 1][column - 1]) / 4
                    if (low < around) around else low / 2
                } else {
                    low / 2
                }
            }
            for (row in 0 until rows) for (column in 0 until columns) {
                var sum = 0
                var count = 0
                for (r in max(0, row - 2)..min(rows - 1, row + 2)) for (c in max(0, column - 2)..min(columns - 1, column + 2)) {
                    sum += levels[r][c]
                    count++
                }
                val threshold = sum / count
                for (y in row * BLOCK until min(height, row * BLOCK + BLOCK)) {
                    for (x in column * BLOCK until min(width, column * BLOCK + BLOCK)) dark[y * width + x] = image[x, y] <= threshold
                }
            }
        }

        operator fun get(x: Int, y: Int) = dark[y * width + x]
        fun has(x: Int, y: Int) = x in 0 until width && y in 0 until height
        fun at(x: Double, y: Double): Boolean? {
            val column = x.toInt()
            val row = y.toInt()
            return if (x >= 0 && y >= 0 && has(column, row)) get(column, row) else null
        }
    }

    // The three finders

    private class Point(val x: Double, val y: Double) {
        fun to(other: Point) = hypot(x - other.x, y - other.y)
    }

    private class Finder(var x: Double, var y: Double, var module: Double, var count: Int = 1) {
        val point get() = Point(x, y)
    }

    /** Dark, light, dark, light, dark as 1, 1, 3, 1, 1: true along any line through the middle of a finder. */
    private fun isFinder(runs: IntArray): Boolean {
        val total = runs.sum()
        if (total < 7 || runs.any { it == 0 }) return false
        val module = total / 7.0
        val slack = module / 1.8
        return abs(runs[0] - module) < slack && abs(runs[1] - module) < slack && abs(runs[2] - 3 * module) < 3 * slack &&
            abs(runs[3] - module) < slack && abs(runs[4] - module) < slack
    }

    private fun finders(picture: Picture): List<Finder> {
        val found = mutableListOf<Finder>()
        val runs = IntArray(5)
        for (y in 0 until picture.height step 2) {
            runs.fill(0)
            var state = 0 // even is dark
            for (x in 0..picture.width) {
                val dark = x < picture.width && picture[x, y]
                if (dark == (state % 2 == 0) && x < picture.width) {
                    runs[state]++
                    continue
                }
                if (state == 0 && runs[0] == 0) continue
                if (state < 4) {
                    runs[++state] = 1
                    continue
                }
                if (isFinder(runs)) confirm(picture, x - runs[4] - runs[3] - runs[2] / 2.0, y, runs.sum())?.let { add(found, it) }
                // The last three runs may be the first of another.
                runs[0] = runs[2]
                runs[1] = runs[3]
                runs[2] = runs[4]
                runs[3] = 1
                runs[4] = 0
                state = 3
            }
        }
        return found
    }

    private fun add(found: MutableList<Finder>, new: Finder) {
        val same = found.find { it.point.to(new.point) < 3 * it.module && new.module in it.module / 1.6..it.module * 1.6 }
        if (same == null) {
            found += new
            return
        }
        val count = same.count + 1
        same.x += (new.x - same.x) / count
        same.y += (new.y - same.y) / count
        same.module += (new.module - same.module) / count
        same.count = count
    }

    /** The same pattern has to show from top to bottom, and across again through the middle of that. */
    private fun confirm(picture: Picture, x: Double, y: Int, width: Int): Finder? {
        val down = across(picture, x.toInt(), y, 0, 1, width) ?: return null
        val middle = y + down.first
        val along = across(picture, x.toInt(), middle.toInt(), 1, 0, width) ?: return null
        val diagonal = across(picture, (x.toInt() + along.first).toInt(), middle.toInt(), 1, 1, width)
            ?: across(picture, (x.toInt() + along.first).toInt(), middle.toInt(), 1, -1, width)
        if (diagonal == null) return null
        return Finder(x.toInt() + along.first, middle, (down.second + along.second) / 14.0)
    }

    /** How far the middle is from ([x], [y]) in this direction, and how long the whole pattern. */
    private fun across(picture: Picture, x: Int, y: Int, dx: Int, dy: Int, width: Int): Pair<Double, Int>? {
        if (!picture.has(x, y) || !picture[x, y]) return null
        val runs = IntArray(5)
        fun walk(sign: Int, order: IntArray): Int {
            var steps = if (sign > 0) 0 else 1
            for (index in order) {
                val dark = index % 2 == 0
                while (picture.has(x + sign * steps * dx, y + sign * steps * dy) && picture[x + sign * steps * dx, y + sign * steps * dy] == dark) {
                    runs[index]++
                    steps++
                    if (runs[index] > width) return -1
                }
            }
            return steps
        }
        if (walk(-1, intArrayOf(2, 1, 0)) < 0) return null
        val before = runs[2]
        if (walk(1, intArrayOf(2, 3, 4)) < 0) return null
        if (!isFinder(runs)) return null
        val total = runs.sum()
        if (total > width * 2.5 || total * 2.5 < width) return null
        return runs[2] / 2.0 - before to total
    }

    private class Corners(val topLeft: Finder, val topRight: Finder, val bottomLeft: Finder)

    /** Which three belong together: best the ones that look most like the corners of a square. */
    private fun corners(finders: List<Finder>): List<Corners> {
        // The rows of data can look like finders too, but over fewer lines for their size.
        val best = (finders.sortedByDescending { it.count }.take(10) +
            finders.filter { it.count > 2 }.sortedByDescending { it.count / it.module }.take(8)).distinct()
        val scored = mutableListOf<Pair<Double, Corners>>()
        for (a in best.indices) for (b in a + 1 until best.size) for (c in b + 1 until best.size) {
            val three = listOf(best[a], best[b], best[c])
            val modules = three.map { it.module }
            if (modules.max() > modules.min() * 2.2) continue
            // The longest side lies opposite the upper left corner.
            val corner = three.indices.maxBy { three[(it + 1) % 3].point.to(three[(it + 2) % 3].point) }
            val topLeft = three[corner]
            var right = three[(corner + 1) % 3]
            var down = three[(corner + 2) % 3]
            val turn = (right.x - topLeft.x) * (down.y - topLeft.y) - (right.y - topLeft.y) * (down.x - topLeft.x)
            if (turn < 0) right = down.also { down = right }
            val one = topLeft.point.to(right.point)
            val two = topLeft.point.to(down.point)
            val long = right.point.to(down.point)
            if (min(one, two) < 10 * modules.average()) continue
            val score = abs(long / hypot(one, two) - 1) + abs(one - two) / max(one, two) + (modules.max() / modules.min() - 1) / 2
            if (score < 1.5) scored += score to Corners(topLeft, right, down)
        }
        return scored.sortedBy { it.first }.take(8).map { it.second }
    }

    // The squares

    private fun read(picture: Picture, corners: Corners): String? {
        val right = corners.topRight.point
        val down = corners.bottomLeft.point
        val origin = corners.topLeft.point
        val across = origin.to(right) / ((corners.topLeft.module + corners.topRight.module) / 2)
        val along = origin.to(down) / ((corners.topLeft.module + corners.bottomLeft.module) / 2)
        // The measured size of a square is a little off on a slant, so the sizes next to it are tried as well.
        val measured = ((across + along) / 2 + 7 - 17) / 4
        val nearest = measured.roundToInt()
        val versions = listOf(nearest, nearest + 1, nearest - 1, nearest + 2, nearest - 2).filter { it in 1..40 }
        // From version 7 on the code says its own.
        val said = versions.firstOrNull()?.let { saidVersion(picture, corners, it) }
        for (version in (listOfNotNull(said) + versions).distinct()) {
            val size = version * 4 + 17
            val flat = Grid.from(size, origin, right, down, farCorner(corners), 3.5)
            val marks = if (version > 1) marks(picture, flat, corners, version) else emptyList()
            for (grid in marks + flat) sample(picture, grid, size)?.let(QrSymbol::text)?.let { return it }
        }
        return null
    }

    /**
     * Where a fourth finder would be. What is further away looks smaller, so the
     * sizes of the three say how the code is tilted.
     */
    private fun farCorner(corners: Corners): Point {
        fun depth(finder: Finder) = (corners.topLeft.module / finder.module).pow(2 / 3.0)
        val (origin, right, down) = listOf(corners.topLeft, corners.topRight, corners.bottomLeft)
        val a = depth(right)
        val b = depth(down)
        val w = a + b - 1
        return Point((right.x * a + down.x * b - origin.x) / w, (right.y * a + down.y * b - origin.y) / w)
    }

    private fun saidVersion(picture: Picture, corners: Corners, near: Int): Int? {
        if (near < 5) return null
        val module = corners.topRight.module
        val origin = corners.topLeft.point
        val right = corners.topRight.point
        val down = corners.bottomLeft.point
        fun unit(from: Point, to: Point) = from.to(to).let { Point((to.x - from.x) / it * module, (to.y - from.y) / it * module) }
        val x = unit(origin, right)
        val y = unit(origin, down)
        // Three by six squares, left of the upper right finder, whose middle is 3.5 from both edges.
        fun bits(at: Point, u: Point, v: Point): Int {
            var bits = 0
            for (i in 17 downTo 0) {
                val a = i % 3 - 7.0
                val b = i / 3 - 3.0
                bits = bits shl 1 or if (picture.at(at.x + u.x * a + v.x * b, at.y + u.y * a + v.y * b) == true) 1 else 0
            }
            return bits
        }
        val read = listOf(bits(right, x, y), bits(down, y, x))
        return (7..40).map { version -> version to read.minOf { Integer.bitCount(it xor versionCode(version)) } }
            .minBy { it.second }.takeIf { it.second <= 3 }?.first
    }

    private fun versionCode(version: Int): Int {
        var rest = version
        repeat(12) { rest = rest shl 1 xor (rest ushr 11) * 0x1F25 }
        return version shl 12 or rest
    }

    /** The grid bent to the lower right alignment mark, or without one to where the edges point. */
    private fun marks(picture: Picture, flat: Grid, corners: Corners, version: Int): List<Grid> {
        val size = version * 4 + 17
        val expected = flat.point(size - 6.5, size - 6.5)
        val module = (corners.topRight.module + corners.bottomLeft.module) / 2
        val found = mutableListOf<Pair<Double, Point>>()
        val reach = max(4.0, size / 7.0) * module
        val step = max(1.0, module / 3)
        var dy = -reach
        while (dy <= reach) {
            var dx = -reach
            while (dx <= reach) {
                val score = markScore(picture, flat, expected.x + dx, expected.y + dy, size)
                if (score >= 21) found += (score - hypot(dx, dy) / reach) to Point(expected.x + dx, expected.y + dy)
                dx += step
            }
            dy += step
        }
        // The middle of all places that fit equally well.
        val grids = mutableListOf<Grid>()
        val left = found.sortedByDescending { it.first }.toMutableList()
        while (left.isNotEmpty() && grids.size < 4) {
            val best = left.first().second
            val near = left.filter { it.second.to(best) < module * 1.5 }
            val top = near.filter { it.first > near.first().first - 1.5 }.map { it.second }
            val middle = Point(top.map { it.x }.average(), top.map { it.y }.average())
            grids += Grid.from(size, corners.topLeft.point, corners.topRight.point, corners.bottomLeft.point, middle, 6.5)
            left.removeAll(near)
        }
        return grids
    }

    /** How many of the 25 squares of an alignment mark are right if its middle is here. */
    private fun markScore(picture: Picture, flat: Grid, x: Double, y: Double, size: Int): Int {
        val middle = flat.point(size - 6.5, size - 6.5)
        var right = 0
        for (row in -2..2) for (column in -2..2) {
            val at = flat.point(size - 6.5 + column, size - 6.5 + row)
            val dark = picture.at(at.x - middle.x + x, at.y - middle.y + y) ?: return 0
            if (dark == (max(abs(row), abs(column)) != 1)) right++
        }
        return right
    }

    private fun sample(picture: Picture, grid: Grid, size: Int): Modules? {
        val modules = Modules(size)
        for (y in 0 until size) for (x in 0 until size) {
            val middle = grid.point(x + 0.5, y + 0.5)
            modules[x, y] = picture.at(middle.x, middle.y) ?: return null
        }
        return modules
    }

    /** Where a square of the code lies in the picture, seen from any angle. */
    private class Grid(private val m: DoubleArray) {
        fun point(x: Double, y: Double): Point {
            val w = m[6] * x + m[7] * y + 1
            return Point((m[0] * x + m[1] * y + m[2]) / w, (m[3] * x + m[4] * y + m[5]) / w)
        }

        companion object {
            /** By the middles of the finders and one more point, which is [inset] squares from the lower right. */
            fun from(size: Int, topLeft: Point, topRight: Point, bottomLeft: Point, fourth: Point, inset: Double): Grid {
                val near = 3.5
                val far = size - 3.5
                val pairs = listOf(
                    Point(near, near) to topLeft, Point(far, near) to topRight,
                    Point(near, far) to bottomLeft, Point(size - inset, size - inset) to fourth,
                )
                val rows = Array(8) { DoubleArray(9) }
                pairs.forEachIndexed { i, (code, seen) ->
                    rows[2 * i] = doubleArrayOf(code.x, code.y, 1.0, 0.0, 0.0, 0.0, -code.x * seen.x, -code.y * seen.x, seen.x)
                    rows[2 * i + 1] = doubleArrayOf(0.0, 0.0, 0.0, code.x, code.y, 1.0, -code.x * seen.y, -code.y * seen.y, seen.y)
                }
                return Grid(solve(rows))
            }

            private fun solve(rows: Array<DoubleArray>): DoubleArray {
                for (i in rows.indices) {
                    val pivot = (i until rows.size).maxBy { abs(rows[it][i]) }
                    rows[i] = rows[pivot].also { rows[pivot] = rows[i] }
                    for (other in rows.indices) {
                        if (other == i) continue
                        val factor = rows[other][i] / rows[i][i]
                        for (column in i..rows.size) rows[other][column] -= factor * rows[i][column]
                    }
                }
                return DoubleArray(rows.size) { rows[it][rows.size] / rows[it][it] }
            }
        }
    }

    private const val BLOCK = 8
    private const val CONTRAST = 24
}
