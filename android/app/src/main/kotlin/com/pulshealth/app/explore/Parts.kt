package com.pulshealth.app.explore

import android.content.Context
import android.content.pm.PackageManager
import android.text.format.DateUtils
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.SegmentedButton
import androidx.compose.material3.SegmentedButtonDefaults
import androidx.compose.material3.SingleChoiceSegmentedButtonRow
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalLocale
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.pulshealth.app.R
import com.pulshealth.app.ui.Group
import com.pulshealth.sync.Bucket
import com.pulshealth.sync.BucketSize
import java.time.Duration
import java.time.Instant
import java.time.LocalDate
import java.time.LocalDateTime
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.time.format.FormatStyle
import java.util.Locale

/** A card with a title of its own; what is touched in a chart is read out there. */
@Composable
fun ChartCard(
    title: String,
    subtitle: String? = null,
    action: @Composable () -> Unit = {},
    content: @Composable ColumnScope.() -> Unit,
) = Group {
    Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
        Row(Modifier.heightIn(min = 24.dp), verticalAlignment = Alignment.Top) {
            Column(Modifier.weight(1f)) {
                Text(title, Modifier.semantics { heading() }, style = MaterialTheme.typography.titleMedium)
                if (subtitle != null) Quiet(subtitle)
            }
            action()
        }
        content()
    }
}

@Composable
fun Quiet(text: String, modifier: Modifier = Modifier, end: Boolean = false) = Text(
    text, modifier, style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant,
    textAlign = if (end) TextAlign.End else null,
)

/** Numbers under or over a chart, side by side. */
@Composable
fun Tiles(content: @Composable RowScope.() -> Unit) =
    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(12.dp), content = content)

@Composable
fun RowScope.Tile(label: String, value: String, note: String? = null) =
    Column(Modifier.weight(1f).semantics(mergeDescendants = true) {}) {
        Text(label, style = MaterialTheme.typography.labelMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
        Text(value, style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.SemiBold)
        if (note != null) {
            Text(note, style = MaterialTheme.typography.labelMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
    }

@Composable
fun CardLine() = HorizontalDivider(color = MaterialTheme.colorScheme.outlineVariant)

/** What stands in for a chart while it loads, or when it can't. */
@Composable
fun <T> Loaded<T>.Show(height: Dp = 200.dp, content: @Composable (T) -> Unit) = when (this) {
    is Loaded.Ready -> content(value)
    is Loaded.Loading -> Box(Modifier.fillMaxWidth().height(height), Alignment.Center) { CircularProgressIndicator() }
    is Loaded.Failed -> Column(
        Modifier.fillMaxWidth().height(height), Arrangement.Center, Alignment.CenterHorizontally,
    ) {
        Quiet(stringResource(R.string.explore_failed))
        TextButton(retry) { Text(stringResource(R.string.explore_retry)) }
    }
}

@Composable
fun NothingHere(height: Dp = 200.dp) = Box(Modifier.fillMaxWidth().height(height), Alignment.Center) {
    Quiet(stringResource(R.string.explore_empty_window))
}

enum class Window(val label: Int, val days: Long, val size: BucketSize) {
    WEEK(R.string.explore_window_week, 7, BucketSize.DAY),
    MONTH(R.string.explore_window_month, 30, BucketSize.DAY),
    YEAR(R.string.explore_window_year, 365, BucketSize.WEEK),
    ;

    fun from(today: LocalDate): LocalDate = today.minusDays(days - 1)
}

@Composable
fun WindowPicker(window: Window, onChange: (Window) -> Unit) = SingleChoiceSegmentedButtonRow(Modifier.fillMaxWidth()) {
    Window.entries.forEachIndexed { index, choice ->
        SegmentedButton(
            selected = choice == window,
            onClick = { onChange(choice) },
            shape = SegmentedButtonDefaults.itemShape(index, Window.entries.size),
            icon = {},
        ) { Text(stringResource(choice.label), maxLines = 1) }
    }
}

data class Share(val label: String, val value: String, val part: Float, val color: Color)

/** A name, its number, and a bar under both. */
@Composable
fun Shares(rows: List<Share>) {
    for (row in rows) {
        Column(Modifier.semantics(mergeDescendants = true) {}, verticalArrangement = Arrangement.spacedBy(6.dp)) {
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Text(row.label, Modifier.weight(1f), style = MaterialTheme.typography.bodyMedium)
                Quiet(row.value)
            }
            Box(Modifier.fillMaxWidth().height(8.dp).clip(CircleShape).background(row.color.copy(alpha = 0.14f))) {
                Box(
                    Modifier.fillMaxWidth(row.part.coerceIn(0f, 1f)).size(8.dp).clip(CircleShape).background(row.color),
                )
            }
        }
    }
}

data class RecentRow(val title: String, val detail: String?, val value: String?)

/** The newest entries, a few at first and more on request. */
@Composable
fun RecentCard(title: String, count: Int, row: @Composable (Int) -> RecentRow) {
    var limit by rememberSaveable { mutableIntStateOf(5) }
    ChartCard(title) {
        repeat(minOf(limit, count)) { index ->
            if (index > 0) CardLine()
            val entry = row(index)
            Row(
                Modifier.semantics(mergeDescendants = true) {},
                Arrangement.spacedBy(12.dp), Alignment.CenterVertically,
            ) {
                Column(Modifier.weight(1f)) {
                    Text(entry.title, style = MaterialTheme.typography.bodyLarge)
                    if (entry.detail != null) Quiet(entry.detail)
                }
                if (entry.value != null) Quiet(entry.value, end = true)
            }
        }
        if (count > limit) {
            CardLine()
            TextButton({ limit += 20 }, Modifier.offset(x = (-12).dp)) { Text(stringResource(R.string.explore_show_more)) }
        }
    }
}

// Words for times.

/** "7 h 20 min", "45 s", "3 days". */
@Composable
fun duration(time: Duration): String {
    val seconds = time.seconds
    if (seconds < 90) return stringResource(R.string.explore_duration_seconds, seconds)
    val minutes = time.plusSeconds(30).toMinutes()
    if (minutes < 90) return stringResource(R.string.explore_duration_minutes, minutes)
    if (minutes % 60 == 0L) return stringResource(R.string.explore_duration_hours, minutes / 60)
    return stringResource(R.string.explore_duration_hours_minutes, minutes / 60, minutes % 60)
}

/** A gap between readings, coarser the longer it is. */
@Composable
fun gap(time: Duration): String =
    if (time < Duration.ofHours(10)) duration(time)
    else if (time < Duration.ofHours(36)) stringResource(R.string.explore_duration_hours, time.plusMinutes(30).toHours())
    else time.plusHours(12).toDays().toInt().let { pluralStringResource(R.plurals.explore_duration_days, it, it) }

@Composable
fun ago(time: Instant): String {
    val now = System.currentTimeMillis()
    if (now - time.toEpochMilli() < DateUtils.MINUTE_IN_MILLIS) return stringResource(R.string.explore_just_now)
    return DateUtils.getRelativeTimeSpanString(
        time.toEpochMilli(), now, DateUtils.MINUTE_IN_MILLIS, DateUtils.FORMAT_ABBREV_RELATIVE,
    ).toString()
}

fun dayOf(time: Instant): LocalDate = time.atZone(ZoneId.systemDefault()).toLocalDate()

fun dateText(date: LocalDate): String =
    if (date.year == LocalDate.now().year) date.format(shortDate())
    else date.format(DateTimeFormatter.ofLocalizedDate(FormatStyle.MEDIUM))

fun timeText(time: LocalDateTime): String =
    time.format(DateTimeFormatter.ofLocalizedTime(FormatStyle.SHORT))

fun momentText(time: Instant): String =
    time.atZone(ZoneId.systemDefault()).toLocalDateTime().let { "${dateText(it.toLocalDate())}, ${timeText(it)}" }

/** A bar's time for the card's title. */
@Composable
fun bucketText(bucket: Bucket, size: BucketSize): String {
    val date = bucket.start.toLocalDate()
    return when (size) {
        BucketSize.HOUR -> "${dateText(date)}, ${timeText(bucket.start)}"
        BucketSize.DAY -> dateText(date)
        BucketSize.WEEK -> stringResource(R.string.explore_week_of, dateText(date))
        BucketSize.MONTH -> date.format(DateTimeFormatter.ofPattern("LLLL yyyy", LocalLocale.current.platformLocale))
    }
}

/** `egg_white` as "Egg white". */
fun words(name: String) = name.replace('_', ' ').replaceFirstChar { it.titlecase(Locale.getDefault()) }

/** An app by its own name when Android lets us see it, else by the names of the usual ones. */
fun appName(context: Context, app: String?): String? = when {
    app == null -> null
    // How Android names the steps it counts itself.
    app == "android" || app.startsWith("com.android.healthconnect") -> context.getString(R.string.explore_this_phone)
    else -> try {
        context.packageManager.run { getApplicationLabel(getApplicationInfo(app, 0)).toString() }
    } catch (_: PackageManager.NameNotFoundException) {
        knownApps[app] ?: app
    }
}

private val knownApps = mapOf(
    "com.sec.android.app.shealth" to "Samsung Health",
    "com.google.android.apps.fitness" to "Google Fit",
    "com.fitbit.FitbitMobile" to "Fitbit",
    "com.garmin.android.apps.connectmobile" to "Garmin Connect",
    "com.ouraring.oura" to "Oura",
    "com.whoop.android" to "WHOOP",
    "com.withings.wiscale2" to "Withings",
    "com.strava" to "Strava",
    "com.myfitnesspal.android" to "MyFitnessPal",
)
