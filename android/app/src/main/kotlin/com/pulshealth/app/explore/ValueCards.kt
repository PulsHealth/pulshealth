package com.pulshealth.app.explore

import com.pulshealth.app.ui.tones
import com.pulshealth.app.ui.Tinted
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringArrayResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import com.pulshealth.app.R
import com.pulshealth.sync.Bucket
import com.pulshealth.sync.BucketSize
import com.pulshealth.sync.BucketValue
import com.pulshealth.sync.HealthConnectReader
import com.pulshealth.sync.bucketsNewestFirst
import java.time.Duration
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import kotlinx.coroutines.flow.map

fun startOf(day: LocalDate): Instant = day.atStartOfDay(ZoneId.systemDefault()).toInstant()

fun List<Bucket>.slots() = map { ChartSlot(it.start, it.end) }

private val BucketSize.label
    get() = when (this) {
        BucketSize.HOUR -> R.string.explore_hour
        BucketSize.DAY -> R.string.explore_day
        BucketSize.WEEK -> R.string.explore_week
        BucketSize.MONTH -> R.string.explore_month
    }

/** The number over time. */
@Composable
fun ValuesCard(page: PageContext) {
    val type = page.type
    val adds = type.kind != PageKind.LEVEL
    var window by rememberSaveable { mutableStateOf(Window.MONTH) }
    var chosenSize by rememberSaveable { mutableStateOf<BucketSize?>(null) }
    var value by rememberSaveable { mutableStateOf(if (adds) BucketValue.TOTAL else BucketValue.AVERAGE) }
    val sizes = when (window) {
        Window.WEEK -> listOf(BucketSize.HOUR, BucketSize.DAY)
        Window.MONTH -> listOf(BucketSize.DAY, BucketSize.WEEK)
        Window.YEAR -> listOf(BucketSize.DAY, BucketSize.WEEK, BucketSize.MONTH)
    }
    val size = chosenSize?.takeIf { it in sizes } ?: window.size
    var selected by remember(window, size, value) { mutableStateOf<Int?>(null) }
    val unit = displayUnit(type.id, type.unit)
    val loaded = rememberLoadedInParts(page.model, type.id, "values", window, size, value, page.today, page.history) {
        bucketsNewestFirst(type.healthField, value, size, window.from(page.today), page.today)
            .map { all -> all.map { bucket -> bucket.copy(value = bucket.value?.let(unit::value)) } }
    }
    val complete = (loaded as? Loaded.Ready)?.complete == true
    val buckets = (loaded as? Loaded.Ready)?.value.orEmpty()
    val chosen = selected?.let(buckets::getOrNull)
    val title = stringArrayResource(R.array.explore_chart_titles)[size.ordinal * 4 + value.ordinal]
    Tinted(type.category.color) { ChartCard(
        title,
        action = { ChartOptions(sizes, size, { chosenSize = it }, value.takeIf { !adds }) { value = it } },
    ) {
        loaded.Show(284.dp) { all ->
            val known = all.mapNotNull { it.value }
            if (known.isEmpty()) {
                if (complete) NothingHere() else Loaded.Loading.Show {}
                return@Show
            }
            val color = tones(type.category.color).mark
            val says = stringResource(
                R.string.explore_chart_description, type.title(), title,
                unit.shown(known.min()), unit.shown(known.max()),
            )
            val slots = remember(all) { all.slots() }
            val last = all.last { it.value != null }
            // An amount still grows until its day or week is over.
            val mean = average(if (adds && all.size > 1) all.dropLast(1) else all)
            Hero(
                when {
                    chosen != null -> bucketText(chosen, size)
                    size == BucketSize.DAY && last === all.last() -> stringResource(R.string.explore_today)
                    else -> stringResource(R.string.explore_latest)
                },
                if (chosen != null) chosen.value?.let { unit.shown(it) } ?: stringResource(R.string.explore_none) else unit.shown(last.value!!),
                stringResource(R.string.explore_average), mean?.let { if (complete) unit.shown(it) else "…" },
            )
            Box {
                if (adds) {
                    BarChart(
                        slots, all.map { bucket -> bucket.value?.let { listOf(BarPart(0.0, it, color)) }.orEmpty() },
                        selected, { selected = it }, says, ::number, average = mean.takeIf { complete }, newestFirst = true,
                    )
                } else {
                    LineChart(slots, all.map { it.value }, color, selected, { selected = it }, says, ::number)
                }
                if (!complete) LinearProgressIndicator(Modifier.fillMaxWidth().align(Alignment.TopCenter), color = color)
            }
        }
        WindowPicker(window) { window = it }
        if (window == Window.YEAR) HistoryLine(page)
    } }
}

@Composable
private fun ChartOptions(
    sizes: List<BucketSize>,
    size: BucketSize,
    onSize: (BucketSize) -> Unit,
    value: BucketValue?,
    onValue: (BucketValue) -> Unit,
) = Box {
    var open by remember { mutableStateOf(false) }
    IconButton({ open = true }) {
        Icon(painterResource(R.drawable.ic_tune), stringResource(R.string.explore_chart_options))
    }
    DropdownMenu(open, { open = false }) {
        if (value != null) {
            MenuTitle(stringResource(R.string.explore_value))
            val names = mapOf(
                BucketValue.AVERAGE to R.string.explore_average,
                BucketValue.LOWEST to R.string.explore_lowest,
                BucketValue.HIGHEST to R.string.explore_highest,
            )
            for ((choice, label) in names) Choice(stringResource(label), choice == value) { onValue(choice); open = false }
            HorizontalDivider()
        }
        MenuTitle(stringResource(R.string.explore_interval))
        for (choice in sizes) Choice(stringResource(choice.label), choice == size) { onSize(choice); open = false }
    }
}

/** Where the readings of the last month lie. */
@Composable
fun RangeCard(page: PageContext) {
    val unit = displayUnit(page.type.id, page.type.unit)
    // A long unit would not fit three times.
    val short = unit.suffix.length <= 5
    var selected by remember { mutableStateOf<Int?>(null) }
    val loaded = rememberLoaded(page.model, page.type.id, "range", page.today) {
        val all = page.model.lastMonth(page.type)
        val raw = all.mapNotNull { it.number?.let(unit::value) }
        // A watch measures the heart every second in a workout and every few minutes otherwise.
        val even = if (page.type.id == "heart_rate") evenly(all).map(unit::value) else raw
        listOfNotNull(ValueRange.of(even)?.copy(lowest = raw.min(), highest = raw.max()))
    }
    if (loaded is Loaded.Ready && loaded.value.isEmpty()) return
    val range = (loaded as? Loaded.Ready)?.value?.first()
    val bin = selected?.takeIf { range != null && it in range.counts.indices }
    val from = if (range != null && bin != null) range.from + bin * range.step else 0.0
    ChartCard(
        if (range == null || bin == null) stringResource(R.string.explore_range)
        else stringResource(R.string.explore_between, number(from), unit.shown(from + range.step)),
        if (range == null || bin == null) listOfNotNull(stringResource(R.string.explore_past_month), unit.label.takeIf { !short }).joinToString(" · ")
        else share(range.counts[bin], range.total),
    ) {
        loaded.Show { found ->
            val all = found.first()
            Tiles {
                Tile(stringResource(R.string.explore_lowest), unit.shown(all.lowest, short))
                Tile(stringResource(R.string.explore_median), unit.shown(all.median, short))
                Tile(stringResource(R.string.explore_highest), unit.shown(all.highest, short))
            }
            // A few readings have no shape.
            if (all.total >= 10 && all.counts.size > 2) {
                RangeChart(
                    all, page.type.category.color, bin, { selected = it },
                    stringResource(R.string.explore_between, number(all.lowest), unit.shown(all.highest)),
                )
                if (all.outside > 0) Quiet(stringResource(R.string.explore_outside, share(all.outside, all.total)))
            }
        }
    }
}

fun share(part: Int, total: Int): String {
    val percent = 100.0 * part / total
    return if (percent < 1) "<1%" else "${Math.round(percent)}%"
}

/** How often, and by which apps. */
@Composable
fun RecordedCard(page: PageContext) {
    val loaded = rememberLoaded(page.model, page.type.id, "recorded", page.today) {
        listOfNotNull(Recording.of(page.model.lastMonth(page.type)))
    }
    if (loaded is Loaded.Ready && loaded.value.isEmpty()) return
    val context = LocalContext.current
    ChartCard(stringResource(R.string.explore_recorded), stringResource(R.string.explore_past_month)) {
        loaded.Show { found ->
            val recording = found.first()
            Tiles {
                recording.usualGap?.let { Tile(stringResource(R.string.explore_every), gap(maxOf(it, Duration.ofSeconds(1)))) }
                Tile(stringResource(R.string.explore_per_day), number(recording.perDay))
                recording.longestGap?.let { Tile(stringResource(R.string.explore_gap), gap(it)) }
            }
            CardLine()
            val color = page.type.category.color
            Shares(
                recording.apps.take(6).map { (app, readings) ->
                    Share(
                        appName(context, app) ?: stringResource(R.string.explore_unknown_app),
                        share(readings, recording.total), readings.toFloat() / recording.total, color,
                    )
                },
            )
        }
    }
}

/** Each time something was done, such as a meditation. */
@Composable
fun SessionsCard(page: PageContext) {
    val loaded = rememberLoaded(page.model, page.type.id, "sessions", page.today, page.history) {
        readings(page.type.type, page.type.part?.name, startOf(Window.YEAR.from(page.today))).readings
    }
    val sessions = (loaded as? Loaded.Ready)?.value?.takeIf { it.isNotEmpty() } ?: return
    val context = LocalContext.current
    RecentCard(stringResource(R.string.explore_recent), sessions.size) { index ->
        val session = sessions[index]
        RecentRow(
            session.state?.let(::words) ?: page.type.title(),
            listOfNotNull(momentText(session.start), appName(context, session.app)).joinToString(" · "),
            duration(Duration.between(session.start, session.end)),
        )
    }
}

/** For what is logged now and then: how often each answer came up, and the newest ones. */
@Composable
fun EntryCards(page: PageContext) {
    val loaded = rememberLoaded(page.model, page.type.id, "entries", page.today, page.history) {
        readings(page.type.type, page.type.part?.name, startOf(Window.YEAR.from(page.today))).readings
    }
    val context = LocalContext.current
    loaded.Show { entries ->
        if (entries.isEmpty()) {
            ChartCard(stringResource(R.string.explore_past_year)) { NothingHere() }
            return@Show
        }
        Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
            val states = entries.mapNotNull { it.state }.groupingBy { it }.eachCount().toList().sortedByDescending { it.second }
            if (states.isNotEmpty()) {
                ChartCard(stringResource(R.string.explore_values), stringResource(R.string.explore_past_year)) {
                    val color = page.type.category.color
                    Shares(
                        states.map { (state, times) ->
                            Share(words(state), number(times.toDouble()), times / states.first().second.toFloat(), color)
                        },
                    )
                    HistoryLine(page)
                }
            }
            RecentCard(stringResource(R.string.explore_recent), entries.size) { index ->
                val entry = entries[index]
                val from = dayOf(entry.start)
                val to = dayOf(entry.end)
                RecentRow(
                    if (to > from) stringResource(R.string.explore_between, dateText(from), dateText(to)) else momentText(entry.start),
                    appName(context, entry.app),
                    entry.state?.let(::words) ?: when {
                        to > from -> gap(Duration.ofDays(daysBetween(from, to) + 1))
                        entry.end > entry.start -> duration(Duration.between(entry.start, entry.end))
                        else -> null
                    },
                )
            }
        }
    }
}

/** Both numbers of a reading as one bar, from the lower to the upper. */
@Composable
fun BloodPressureCard(page: PageContext) {
    var window by rememberSaveable { mutableStateOf(Window.MONTH) }
    var selected by remember(window) { mutableStateOf<Int?>(null) }
    val loaded = rememberLoaded(page.model, page.type.id, "pressure", window, page.today, page.history) {
        bloodPressure(startOf(window.from(page.today)))
    }
    val slots = remember(window, page.today) { HealthConnectReader.slots(window.size, window.from(page.today), page.today) }
    val readings = (loaded as? Loaded.Ready)?.value.orEmpty()
    val zone = ZoneId.systemDefault()
    val bars = remember(readings, slots) {
        slots.map { slot ->
            val own = readings.filter { it.time.atZone(zone).toLocalDateTime().let { time -> time >= slot.start && time < slot.end } }
            if (own.isEmpty()) null else own.map { it.systolic }.average() to own.map { it.diastolic }.average()
        }
    }
    val chosen = selected?.let(bars::getOrNull)
    ChartCard(
        when {
            selected == null -> stringResource(
                if (window == Window.YEAR) R.string.explore_weekly_average else R.string.explore_daily_average,
            )
            chosen == null -> stringResource(R.string.explore_none)
            else -> pressure(chosen.first, chosen.second)
        },
        selected?.let { bucketText(slots[it], window.size) } ?: stringResource(R.string.explore_over),
    ) {
        WindowPicker(window) { window = it }
        loaded.Show { all ->
            if (all.isEmpty()) {
                NothingHere()
                return@Show
            }
            val color = page.type.category.color
            val latest = all.last()
            val average = pressure(all.map { it.systolic }.average(), all.map { it.diastolic }.average())
            BarChart(
                remember(slots) { slots.slots() },
                bars.map { pair -> pair?.let { listOf(BarPart(it.second, it.first, color)) }.orEmpty() },
                selected, { selected = it },
                "${page.type.title()}, ${stringResource(R.string.explore_average)} $average", ::number, fromZero = false,
            )
            Tiles {
                Tile(stringResource(R.string.explore_latest), pressure(latest.systolic, latest.diastolic), ago(latest.time))
                Tile(stringResource(R.string.explore_average), average, stringResource(window.label))
            }
        }
        if (window == Window.YEAR) HistoryLine(page)
    }
}

private fun pressure(systolic: Double, diastolic: Double) = "${Math.round(systolic)}/${Math.round(diastolic)}"
