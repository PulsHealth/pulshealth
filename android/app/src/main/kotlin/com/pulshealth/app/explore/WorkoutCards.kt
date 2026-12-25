package com.pulshealth.app.explore

import com.pulshealth.app.ui.ShapeIcon
import com.pulshealth.app.ui.shape
import com.pulshealth.app.ui.tones
import com.pulshealth.app.ui.Tinted
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import com.pulshealth.app.R
import com.pulshealth.sync.Bucket
import com.pulshealth.sync.BucketSize
import com.pulshealth.sync.HealthConnectReader
import java.time.Duration

@Composable
fun WorkoutCards(page: PageContext) {
    var selected by remember { mutableStateOf<Int?>(null) }
    val from = Window.YEAR.from(page.today)
    val loaded = rememberLoaded(page.model, "workouts", page.today, page.history) {
        workouts(startOf(HealthConnectReader.slots(BucketSize.WEEK, from, page.today).first().start.toLocalDate()))
    }
    val slots = remember(page.today) { HealthConnectReader.slots(BucketSize.WEEK, from, page.today) }
    val workouts = (loaded as? Loaded.Ready)?.value.orEmpty()
    val weeks = remember(workouts, slots) { workoutWeeks(workouts, slots) }
    val chosen = selected?.let(weeks::getOrNull)
    val color = page.type.category.color
    Tinted(color) { ChartCard(
        when {
            chosen == null -> stringResource(R.string.explore_time_per_week)
            chosen.count == 0 -> stringResource(R.string.explore_none)
            else -> duration(chosen.time)
        },
        if (chosen == null) stringResource(R.string.explore_past_year)
        else listOfNotNull(
            bucketText(Bucket(chosen.start, chosen.end, null), BucketSize.WEEK),
            workoutCount(chosen.count).takeIf { chosen.count > 0 },
        ).joinToString(" · "),
    ) {
        loaded.Show { all ->
            if (all.isEmpty()) {
                NothingHere()
                return@Show
            }
            val average = weeklyAverage(weeks)
            // Minutes for someone whose weeks are short.
            val long = weeks.maxOf { it.time } >= Duration.ofHours(2)
            val pattern = stringResource(if (long) R.string.explore_duration_hours else R.string.explore_duration_minutes)
            val week = weeks.last()
            Hero(
                listOfNotNull(stringResource(R.string.explore_this_week), workoutCount(week.count).takeIf { week.count > 0 }).joinToString(" · "),
                if (week.count == 0) stringResource(R.string.explore_none) else duration(week.time),
                stringResource(R.string.explore_weekly_average), average?.let { duration(it) },
            )
            BarChart(
                remember(slots) { slots.slots() },
                weeks.map { listOf(BarPart(0.0, it.time.toMillis() / (if (long) 3_600_000.0 else 60_000.0), tones(color).mark)) },
                selected, { selected = it },
                stringResource(R.string.explore_time_per_week) +
                    average?.let { ", ${stringResource(R.string.explore_average)} ${duration(it)}" }.orEmpty(),
                label = { pattern.replace("%1\$d", number(it)) },
                average = average?.let { it.toMillis() / (if (long) 3_600_000.0 else 60_000.0) }, newestFirst = true,
            )
        }
        HistoryLine(page)
    } }
    if (workouts.isEmpty()) return
    val activities = remember(workouts) {
        workouts.groupBy { it.activity }
            .map { (activity, own) -> Triple(activity, own.size, own.fold(Duration.ZERO) { sum, one -> sum + one.duration }) }
            .sortedByDescending { it.third }
    }
    ChartCard(stringResource(R.string.explore_by_activity), stringResource(R.string.explore_past_year)) {
        val most = activities.first().third.toMillis().coerceAtLeast(1).toFloat()
        Shares(
            activities.take(8).map { (activity, times, time) ->
                Share(words(activity), "${workoutCount(times)} · ${duration(time)}", time.toMillis() / most, color)
            },
        )
    }
    val context = LocalContext.current
    val unit = displayUnit("distance", "m")
    RecentCard(stringResource(R.string.explore_recent_workouts), workouts.size) { index ->
        val workout = workouts[index]
        val distance = rememberLoaded(page.model, "distance", workout.id) { listOfNotNull(distance(workout)) }
        RecentRow(
            workout.title ?: words(workout.activity),
            listOfNotNull(momentText(workout.start), appName(context, workout.app)).joinToString(" · "),
            listOfNotNull(
                duration(workout.duration),
                (distance as? Loaded.Ready)?.value?.firstOrNull()?.let(unit::text),
            ).joinToString("\n"),
            leading = { tones(color).let { ShapeIcon(activityIcon(workout.activity), page.type.category.shape, it.ground, it.ink) } },
        )
    }
}

@Composable
private fun workoutCount(count: Int) = pluralStringResource(R.plurals.explore_workouts, count, number(count.toDouble()))

private fun activityIcon(activity: String) = when {
    "bik" in activity || "cycl" in activity -> R.drawable.ic_directions_bike
    "walk" in activity || "hik" in activity -> R.drawable.ic_steps
    "run" in activity -> R.drawable.ic_directions_run
    "yoga" in activity || "pilates" in activity || "stretch" in activity -> R.drawable.ic_self_improvement
    else -> R.drawable.ic_exercise
}
