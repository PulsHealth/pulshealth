package com.pulshealth.app.explore

import androidx.compose.ui.unit.dp
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.draw.clip
import androidx.compose.ui.Modifier
import androidx.compose.material3.Text
import androidx.compose.material3.MaterialTheme
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.background
import androidx.compose.foundation.Canvas
import com.pulshealth.app.ui.tones
import com.pulshealth.app.ui.Tinted
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.res.stringResource
import com.pulshealth.app.R
import com.pulshealth.sync.Bucket
import com.pulshealth.sync.BucketSize
import com.pulshealth.sync.HealthConnectReader
import com.pulshealth.sync.SleepNight
import com.pulshealth.sync.SleepStage
import java.time.Duration
import java.time.ZoneId

private val SleepStage.label
    get() = when (this) {
        SleepStage.DEEP -> R.string.explore_stage_deep
        SleepStage.LIGHT -> R.string.explore_stage_light
        SleepStage.REM -> R.string.explore_stage_rem
        SleepStage.ASLEEP -> R.string.explore_stage_asleep
        SleepStage.AWAKE -> R.string.explore_stage_awake
    }

// Checked for colour blindness, in this order; light green is told apart by its name.
@Composable
private fun SleepStage.color(): Color {
    val dark = isSystemInDarkTheme()
    return when (this) {
        SleepStage.DEEP -> if (dark) Color(0xFF7450EC) else Color(0xFF4A3AA7)
        // An app without stages knows only "asleep", so the two share a colour.
        SleepStage.LIGHT, SleepStage.ASLEEP -> if (dark) Color(0xFF4A9BF5) else Color(0xFF2A78D6)
        SleepStage.REM -> if (dark) Color(0xFF00A080) else Color(0xFF1BAF7A)
        SleepStage.AWAKE -> if (dark) Color(0xFFE76624) else Color(0xFFEB6834)
    }
}

@Composable
fun SleepCards(page: PageContext) {
    var window by rememberSaveable { mutableStateOf(Window.MONTH) }
    var selected by remember(window) { mutableStateOf<Int?>(null) }
    val from = window.from(page.today)
    val loaded = rememberLoaded(page.model, "nights", window, page.today, page.history) {
        // A day earlier, for the night that ended on the first one.
        mainNights(nights(startOf(from.minusDays(1))), from)
    }
    val slots = remember(window, page.today) { HealthConnectReader.slots(window.size, from, page.today) }
    val nights = (loaded as? Loaded.Ready)?.value.orEmpty()
    val bars = remember(nights, slots) { sleepBars(nights, slots) }
    val chosen = selected?.let(bars::getOrNull)
    val colors = SleepStage.entries.associateWith { it.color() }
    Tinted(page.type.category.color) { ChartCard(
        when {
            chosen == null -> stringResource(
                if (window == Window.YEAR) R.string.explore_nights_by_week else R.string.explore_nights,
            )
            chosen.stages.isEmpty() -> stringResource(R.string.explore_none)
            else -> stringResource(R.string.explore_asleep, duration(chosen.asleep))
        },
        chosen?.let { bucketText(Bucket(it.start, it.end, null), window.size) },
    ) {
        loaded.Show(284.dp) { all ->
            if (all.isEmpty()) {
                NothingHere()
                return@Show
            }
            val asleep = all.fold(Duration.ZERO) { sum, night -> sum + night.asleep }.dividedBy(all.size.toLong())
            val hours = stringResource(R.string.explore_duration_hours)
            Hero(stringResource(R.string.explore_average_night), duration(asleep))
            BarChart(
                remember(slots) { slots.slots() },
                bars.map { it.parts(colors) },
                selected, { selected = it },
                "${stringResource(R.string.explore_average_night)}, ${stringResource(R.string.explore_asleep, duration(asleep))}",
                label = { hours.replace("%1\$d", number(it)) },
            )
        }
        WindowPicker(window) { window = it }
        if (window == Window.YEAR) HistoryLine(page)
    } }
    if (nights.isEmpty()) return
    // Also what the chart's colours mean.
    val average = averageStages(nights)
    val most = average.values.max().toMillis().toFloat()
    val asleep = average.filterKeys { it != SleepStage.AWAKE }.values.fold(Duration.ZERO, Duration::plus)
    ChartCard(
        chosen?.takeIf { it.stages.isNotEmpty() }?.let { bucketText(Bucket(it.start, it.end, null), window.size) }
            ?: stringResource(R.string.explore_average_night),
        stringResource(R.string.explore_asleep, duration(chosen?.asleep?.takeIf { !it.isZero } ?: asleep)),
    ) {
        val stages = chosen?.stages?.takeIf { it.isNotEmpty() } ?: average
        val shown = SleepStage.entries.filter { it in stages }
        Row(Modifier.fillMaxWidth().height(40.dp).clip(RoundedCornerShape(20.dp)), Arrangement.spacedBy(3.dp)) {
            for (stage in shown) {
                Box(Modifier.weight(stages.getValue(stage).toMillis().coerceAtLeast(1).toFloat()).fillMaxHeight().clip(RoundedCornerShape(4.dp)).background(colors.getValue(stage)))
            }
        }
        for (pair in shown.chunked(2)) {
            Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                for (stage in pair) {
                    Row(Modifier.weight(1f).semantics(mergeDescendants = true) {}, Arrangement.spacedBy(10.dp)) {
                        Box(Modifier.padding(top = 4.dp).size(12.dp).clip(CircleShape).background(colors.getValue(stage)))
                        Column {
                            Quiet(stringResource(stage.label))
                            Text(duration(stages.getValue(stage)), style = MaterialTheme.typography.titleLarge)
                        }
                    }
                }
                if (pair.size == 1) Box(Modifier.weight(1f))
            }
        }
    }
    val newest = nights.asReversed()
    RecentCard(stringResource(R.string.explore_recent_nights), newest.size) { index ->
        val night = newest[index]
        RecentRow(dateText(night.day), night.hours(), duration(night.asleep), under = { OnTheClock(night, newest.take(30), page.type.category.color) })
    }
}

private fun SleepBar.parts(colors: Map<SleepStage, Color>): List<BarPart> {
    var top = 0.0
    return SleepStage.entries.mapNotNull { stage ->
        val time = stages[stage] ?: return@mapNotNull null
        val low = top
        top += time.toMillis() / 3_600_000.0
        BarPart(low, top, colors.getValue(stage))
    }
}

private fun SleepNight.hours(): String {
    val zone = ZoneId.systemDefault()
    return "${timeText(start.atZone(zone).toLocalDateTime())} – ${timeText(end.atZone(zone).toLocalDateTime())}"
}

/** When in the night, on the same hours for every row, so that late and early ones stand out. */
@Composable
private fun OnTheClock(night: SleepNight, all: List<SleepNight>, color: Color) {
    fun hours(one: SleepNight, time: java.time.Instant) =
        Duration.between(startOf(one.day.minusDays(1)), time).toMinutes() / 60f
    val from = all.minOf { hours(it, it.start) }
    val to = all.maxOf { hours(it, it.end) }
    val start = (hours(night, night.start) - from) / (to - from)
    val length = (hours(night, night.end) - hours(night, night.start)) / (to - from)
    val mark = tones(color).mark
    Canvas(Modifier.padding(top = 10.dp).fillMaxWidth().height(10.dp)) {
        val round = CornerRadius(size.height / 2)
        drawRoundRect(mark.copy(alpha = 0.15f), cornerRadius = round)
        drawRoundRect(mark, Offset(start * size.width, 0f), Size(length * size.width, size.height), round)
    }
}
