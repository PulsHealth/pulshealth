package com.pulshealth.app.explore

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
    ChartCard(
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
            BarChart(
                remember(slots) { slots.slots() },
                weeks.map { listOf(BarPart(0.0, it.time.toMillis() / (if (long) 3_600_000.0 else 60_000.0), color)) },
                selected, { selected = it },
                stringResource(R.string.explore_time_per_week) +
                    average?.let { ", ${stringResource(R.string.explore_average)} ${duration(it)}" }.orEmpty(),
                label = { pattern.replace("%1\$d", number(it)) },
            )
            Tiles {
                val week = weeks.last()
                Tile(
                    stringResource(R.string.explore_this_week),
                    if (week.count == 0) stringResource(R.string.explore_none) else duration(week.time),
                    workoutCount(week.count).takeIf { week.count > 0 },
                )
                if (average != null) Tile(stringResource(R.string.explore_weekly_average), duration(average))
            }
        }
        HistoryLine(page)
    }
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
        )
    }
}

@Composable
private fun workoutCount(count: Int) = pluralStringResource(R.plurals.explore_workouts, count, number(count.toDouble()))
