package com.pulshealth.app.explore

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
    ChartCard(
        when {
            chosen == null -> stringResource(
                if (window == Window.YEAR) R.string.explore_nights_by_week else R.string.explore_nights,
            )
            chosen.stages.isEmpty() -> stringResource(R.string.explore_none)
            else -> stringResource(R.string.explore_asleep, duration(chosen.asleep))
        },
        chosen?.let { bucketText(Bucket(it.start, it.end, null), window.size) },
    ) {
        WindowPicker(window) { window = it }
        loaded.Show { all ->
            if (all.isEmpty()) {
                NothingHere()
                return@Show
            }
            val asleep = all.fold(Duration.ZERO) { sum, night -> sum + night.asleep }.dividedBy(all.size.toLong())
            val hours = stringResource(R.string.explore_duration_hours)
            BarChart(
                remember(slots) { slots.slots() },
                bars.map { it.parts(colors) },
                selected, { selected = it },
                "${stringResource(R.string.explore_average_night)}, ${stringResource(R.string.explore_asleep, duration(asleep))}",
                label = { hours.replace("%1\$d", number(it)) },
            )
        }
        if (window == Window.YEAR) HistoryLine(page)
    }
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
        Shares(
            SleepStage.entries.filter { it in stages }.map {
                Share(
                    stringResource(it.label), duration(stages.getValue(it)),
                    stages.getValue(it).toMillis() / most, colors.getValue(it),
                )
            },
        )
    }
    val newest = nights.asReversed()
    RecentCard(stringResource(R.string.explore_recent_nights), newest.size) { index ->
        val night = newest[index]
        RecentRow(dateText(night.day), night.hours(), duration(night.asleep))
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
