package com.pulshealth.app.explore

import androidx.compose.ui.graphics.PathEffect
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.gestures.detectHorizontalDragGestures
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.RoundRect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextMeasurer
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.drawText
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import java.time.LocalDateTime
import java.time.ZoneOffset
import java.time.format.DateTimeFormatter
import java.time.format.TextStyle as DateStyle
import java.util.Locale

/** One place along the time axis. */
data class ChartSlot(val start: LocalDateTime, val end: LocalDateTime)

/** A bar from [low] to [high]; a column of an amount starts at zero. */
data class BarPart(val low: Double, val high: Double, val color: Color)

private class Plot(val area: Rect, val low: Double, val high: Double, private val from: Long, private val to: Long) {
    fun y(value: Double) = area.bottom - ((value - low) / (high - low)).toFloat() * area.height
    fun x(time: LocalDateTime) =
        area.left + (seconds(time) - from).toFloat() / (to - from).coerceAtLeast(1) * area.width
}

private fun seconds(time: LocalDateTime) = time.toEpochSecond(ZoneOffset.UTC)

/** Columns or floating bars, one per slot; [bars] has a list of parts, from the bottom up, for each. */
@Composable
fun BarChart(
    slots: List<ChartSlot>,
    bars: List<List<BarPart>>,
    selected: Int?,
    onSelect: (Int?) -> Unit,
    description: String,
    label: (Double) -> String,
    modifier: Modifier = Modifier,
    fromZero: Boolean = true,
    height: Dp = 200.dp,
    average: Double? = null,
    /** The bars before the newest one step back, as its number stands large above. */
    newestFirst: Boolean = false,
) {
    val ink = MaterialTheme.colorScheme.onSurface
    val values = bars.flatten()
    val low = if (fromZero) 0.0 else values.minOfOrNull { it.low } ?: 0.0
    val high = values.maxOfOrNull { it.high } ?: 1.0
    TimeChart(slots, low, high, selected, onSelect, description, label, height, modifier) { plot ->
        slots.forEachIndexed { index, slot ->
            val parts = bars[index].filter { it.high > it.low || !fromZero }
            if (parts.isEmpty()) return@forEachIndexed
            val left = plot.x(slot.start)
            val space = plot.x(slot.end) - left
            val width = minOf(space * 0.72f, 24.dp.toPx()).coerceAtLeast(minOf(space, 1.5f))
            val x = left + (space - width) / 2
            val fade = if (selected == index || selected == null && (!newestFirst || index == slots.lastIndex)) 1f else if (selected == null) 0.62f else 0.35f
            parts.forEachIndexed { place, part ->
                val top = plot.y(part.high)
                // A sliver of the card between two parts tells them apart.
                val gap = if (place > 0) 1.5.dp.toPx().coerceAtMost((plot.y(part.low) - top) / 2) else 0f
                bar(
                    Rect(x, top, x + width, plot.y(part.low) - gap),
                    part.color.copy(alpha = fade),
                    roundTop = place == parts.lastIndex, roundBottom = !fromZero || parts.size == 1,
                )
            }
        }
        if (average != null && average > 0) drawLine(
            ink.copy(alpha = 0.6f), Offset(plot.area.left, plot.y(average)), Offset(plot.area.right, plot.y(average)), 1.5.dp.toPx(),
            StrokeCap.Round, PathEffect.dashPathEffect(floatArrayOf(4.dp.toPx(), 5.dp.toPx())),
        )
    }
}

private fun DrawScope.bar(area: Rect, color: Color, roundTop: Boolean, roundBottom: Boolean) {
    val rect = if (area.height < 1.dp.toPx()) area.copy(top = area.bottom - 1.dp.toPx()) else area
    val radius = minOf(if (roundBottom) rect.width / 2 else 6.dp.toPx(), rect.width / 2, rect.height / 2)
    val top = CornerRadius(if (roundTop) radius else 0f)
    val bottom = CornerRadius(if (roundBottom) radius else 0f)
    drawPath(Path().apply { addRoundRect(RoundRect(rect, top, top, bottom, bottom)) }, color)
}

/** A level over time: a line with a wash under it, on a scale that fits it. */
@Composable
fun LineChart(
    slots: List<ChartSlot>,
    values: List<Double?>,
    color: Color,
    selected: Int?,
    onSelect: (Int?) -> Unit,
    description: String,
    label: (Double) -> String,
    modifier: Modifier = Modifier,
    height: Dp = 200.dp,
) {
    val known = values.filterNotNull()
    val least = known.minOrNull() ?: 0.0
    val most = known.maxOrNull() ?: 1.0
    val room = if (most > least) (most - least) * 0.1 else maxOf(kotlin.math.abs(most) * 0.05, 0.5)
    // Never below zero for a type that is not.
    val low = if (least >= 0) maxOf(least - room, 0.0) else least - room
    val surface = MaterialTheme.colorScheme.surfaceContainer
    val rule = MaterialTheme.colorScheme.onSurfaceVariant.copy(alpha = 0.4f)
    TimeChart(slots, low, most + room, selected, onSelect, description, label, height, modifier) { plot ->
        val points = slots.indices.mapNotNull { index ->
            values[index]?.let { index to Offset((plot.x(slots[index].start) + plot.x(slots[index].end)) / 2, plot.y(it)) }
        }
        if (points.isEmpty()) return@TimeChart
        val line = smooth(points.map { it.second })
        val wash = Path().apply {
            addPath(line)
            lineTo(points.last().second.x, plot.area.bottom)
            lineTo(points.first().second.x, plot.area.bottom)
            close()
        }
        if (points.size > 1) {
            drawPath(
                wash,
                Brush.verticalGradient(
                    listOf(color.copy(alpha = 0.30f), color.copy(alpha = 0.02f)), plot.area.top, plot.area.bottom,
                ),
            )
            drawPath(line, color, style = Stroke(3.dp.toPx(), cap = StrokeCap.Round, join = StrokeJoin.Round))
        }
        // Across gaps only dots say which days were measured, and one value draws no line.
        if (points.size == 1 || points.size <= 60 && points.size * 2 <= slots.size || slots.size <= 7) {
            for ((_, point) in points) dot(point, color, surface, 4.dp.toPx())
        }
        if (selected == null) dot(points.last().second, color, surface, 6.dp.toPx())
        val chosen = points.find { it.first == selected }?.second ?: return@TimeChart
        drawLine(rule, Offset(chosen.x, plot.area.top), Offset(chosen.x, plot.area.bottom), 1.dp.toPx())
        dot(chosen, color, surface, 5.dp.toPx())
    }
}

private fun DrawScope.dot(at: Offset, color: Color, ring: Color, radius: Float) {
    drawCircle(ring, radius + 2.dp.toPx(), at)
    drawCircle(color, radius, at)
}

/** A curve through the points that never swings past them (Fritsch and Carlson). */
private fun smooth(points: List<Offset>): Path = Path().apply {
    moveTo(points[0].x, points[0].y)
    if (points.size < 3) {
        points.drop(1).forEach { lineTo(it.x, it.y) }
        return@apply
    }
    val slopes = points.zipWithNext { a, b -> (b.y - a.y) / (b.x - a.x) }
    val tangents = FloatArray(points.size) { index ->
        when (index) {
            0 -> slopes.first()
            points.lastIndex -> slopes.last()
            else -> {
                val before = slopes[index - 1]
                val after = slopes[index]
                if (before * after <= 0) 0f else 2 * before * after / (before + after)
            }
        }
    }
    for (index in slopes.indices) {
        val a = points[index]
        val b = points[index + 1]
        val third = (b.x - a.x) / 3
        cubicTo(a.x + third, a.y + tangents[index] * third, b.x - third, b.y - tangents[index + 1] * third, b.x, b.y)
    }
}

/** The grid, the labels and the touch shared by every chart over time. */
@Composable
private fun TimeChart(
    slots: List<ChartSlot>,
    low: Double,
    high: Double,
    selected: Int?,
    onSelect: (Int?) -> Unit,
    description: String,
    label: (Double) -> String,
    height: Dp,
    modifier: Modifier,
    draw: DrawScope.(Plot) -> Unit,
) {
    val measurer = rememberTextMeasurer()
    val style = MaterialTheme.typography.labelSmall.copy(color = MaterialTheme.colorScheme.onSurfaceVariant)
    val grid = MaterialTheme.colorScheme.outlineVariant
    val ticks = niceTicks(low, if (high > low) high else low + 1)
    val labels = ticks.map(label)
    val side = labels.maxOf { measurer.measure(it, style).size.width }
    val text = measurer.measure("0", style).size.height
    val choose by rememberUpdatedState(onSelect)
    val chosen by rememberUpdatedState(selected)
    if (slots.isEmpty()) return

    Canvas(
        modifier.fillMaxWidth().height(height)
            .semantics { contentDescription = description }
            .pointerInput(slots, side) {
                val width = size.width - side - 8.dp.toPx()
                fun slot(x: Float) = slotAt(slots, x / width)
                detectTapGestures { place -> slot(place.x).let { choose(if (it == chosen) null else it) } }
            }
            .pointerInput(slots, side) {
                val width = size.width - side - 8.dp.toPx()
                detectHorizontalDragGestures { change, _ ->
                    change.consume()
                    choose(slotAt(slots, change.position.x / width))
                }
            },
    ) {
        val area = Rect(0f, text / 2f, size.width - side - 8.dp.toPx(), size.height - text - 6.dp.toPx())
        val plot = Plot(area, ticks.first(), ticks.last(), seconds(slots.first().start), seconds(slots.last().end))
        ticks.forEachIndexed { index, tick ->
            val y = plot.y(tick)
            drawLine(grid, Offset(area.left, y), Offset(area.right, y), 1.dp.toPx())
            drawText(measurer, labels[index], Offset(area.right + 8.dp.toPx(), y - text / 2f), style)
        }
        timeLabels(measurer, slots, plot, area.bottom + 6.dp.toPx(), style)
        draw(plot)
    }
}

private fun slotAt(slots: List<ChartSlot>, share: Float): Int {
    val from = seconds(slots.first().start)
    val time = from + ((seconds(slots.last().end) - from) * share.coerceIn(0f, 1f)).toLong()
    return slots.indexOfLast { seconds(it.start) <= time }.coerceAtLeast(0)
}

/** Days of the week for a week, a date every seven days for a month, each month's letter for a year. */
private fun DrawScope.timeLabels(
    measurer: TextMeasurer, slots: List<ChartSlot>, plot: Plot, top: Float, style: TextStyle,
) {
    val locale = Locale.getDefault()
    val first = slots.first().start.toLocalDate()
    val last = slots.last().end.toLocalDate()
    val days = daysBetween(first, last)
    val marks: List<Pair<LocalDateTime, String>> = when {
        days <= 8 -> List(days.toInt()) {
            val day = first.plusDays(it.toLong())
            day.atTime(12, 0) to day.dayOfWeek.getDisplayName(DateStyle.SHORT, locale)
        }
        days <= 70 -> List(((days - 1) / 7).toInt() + 1) {
            val day = last.minusDays(1 + 7L * it)
            day.atTime(12, 0) to day.format(shortDate(locale))
        }
        else -> generateSequence(first.withDayOfMonth(1)) { it.plusMonths(1) }.takeWhile { it < last }.map {
            it.withDayOfMonth(15).atStartOfDay() to
                if (it.monthValue == 1) it.year.toString() else it.month.getDisplayName(DateStyle.NARROW, locale)
        }.toList()
    }
    for ((time, text) in marks) {
        val center = plot.x(time)
        val laid = measurer.measure(text, style)
        // A label may reach under the numbers on the right, but not off the card.
        val x = (center - laid.size.width / 2f).coerceAtMost(size.width - laid.size.width)
        if (x >= -1f && center <= plot.area.right + 1f) drawText(laid, topLeft = Offset(x.coerceAtLeast(0f), top))
    }
}

fun shortDate(locale: Locale = Locale.getDefault()): DateTimeFormatter =
    DateTimeFormatter.ofPattern(android.text.format.DateFormat.getBestDateTimePattern(locale, "MMMd"), locale)

/** How the readings spread over the values, without a count axis: the shape is the message. */
@Composable
fun RangeChart(
    range: ValueRange,
    color: Color,
    selected: Int?,
    onSelect: (Int?) -> Unit,
    description: String,
    modifier: Modifier = Modifier,
) {
    val measurer = rememberTextMeasurer()
    val style = MaterialTheme.typography.labelSmall.copy(color = MaterialTheme.colorScheme.onSurfaceVariant)
    val grid = MaterialTheme.colorScheme.outlineVariant
    val choose by rememberUpdatedState(onSelect)
    val chosen by rememberUpdatedState(selected)
    val count = range.counts.size
    val to = range.from + range.step * count
    Canvas(
        modifier.fillMaxWidth().height(140.dp)
            .semantics { contentDescription = description }
            .pointerInput(count) {
                fun bin(x: Float) = (x / size.width * count).toInt().coerceIn(0, count - 1)
                detectTapGestures { place -> bin(place.x).let { choose(if (it == chosen) null else it) } }
            }
            .pointerInput(count) {
                detectHorizontalDragGestures { change, _ ->
                    change.consume()
                    choose((change.position.x / size.width * count).toInt().coerceIn(0, count - 1))
                }
            },
    ) {
        val text = measurer.measure("0", style).size.height
        val bottom = size.height - text - 6.dp.toPx()
        val most = range.counts.max().coerceAtLeast(1)
        val space = size.width / count
        val width = minOf(space - 2.dp.toPx(), 24.dp.toPx()).coerceAtLeast(1f)
        drawLine(grid, Offset(0f, bottom), Offset(size.width, bottom), 1.dp.toPx())
        range.counts.forEachIndexed { index, own ->
            if (own == 0) return@forEachIndexed
            val x = space * index + (space - width) / 2
            bar(
                Rect(Offset(x, bottom - bottom * own / most), Size(width, bottom * own / most)),
                color.copy(alpha = if (selected == null || selected == index) 1f else 0.35f),
                roundTop = true, roundBottom = false,
            )
        }
        for (tick in niceTicks(range.from, to, 4)) {
            val laid = measurer.measure(number(tick), style)
            val x = ((tick - range.from) / (to - range.from)).toFloat() * size.width - laid.size.width / 2f
            if (x >= 0 && x + laid.size.width <= size.width) drawText(laid, topLeft = Offset(x, bottom + 6.dp.toPx()))
        }
    }
}
