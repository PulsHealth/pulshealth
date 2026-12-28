package com.pulshealth.app.export

import androidx.annotation.StringRes
import com.pulshealth.app.R
import com.pulshealth.core.DailyRule
import com.pulshealth.core.RecordType
import com.pulshealth.core.export.AggregateFunction
import com.pulshealth.core.export.AggregateSeries
import com.pulshealth.core.export.AggregateUnit
import com.pulshealth.core.export.CsvLayout
import com.pulshealth.core.export.CsvOptions
import com.pulshealth.core.export.ExportFormat
import com.pulshealth.core.export.ExportQuery
import com.pulshealth.core.export.ExportReader
import com.pulshealth.core.export.ExportSelection
import java.time.LocalDate
import java.time.ZoneId

enum class ExportRange(@StringRes val label: Int, @StringRes val title: Int) {
    MONTH(R.string.export_range_month, R.string.export_range_month_long),
    QUARTER(R.string.export_range_quarter, R.string.export_range_quarter_long),
    YEAR(R.string.export_range_year, R.string.export_range_year_long),
    ALL(R.string.export_range_all, R.string.export_range_all_long),
    CUSTOM(R.string.export_range_custom, R.string.export_range_custom),
}

/** One value per hour, day, week or month. The ones many want come first. */
enum class Amount(
    val function: AggregateFunction,
    val unit: AggregateUnit,
    @StringRes val label: Int,
    /** Offered at once; the others are under Custom. */
    val isCommon: Boolean = true,
) {
    DAILY_SUM(AggregateFunction.SUM, AggregateUnit.DAY, R.string.export_daily_sum),
    HOURLY_SUM(AggregateFunction.SUM, AggregateUnit.HOUR, R.string.export_hourly_sum),
    WEEKLY_SUM(AggregateFunction.SUM, AggregateUnit.WEEK, R.string.export_weekly_sum),
    MONTHLY_SUM(AggregateFunction.SUM, AggregateUnit.MONTH, R.string.export_monthly_sum),
    DAILY_AVERAGE(AggregateFunction.AVERAGE, AggregateUnit.DAY, R.string.export_daily_average),
    HOURLY_AVERAGE(AggregateFunction.AVERAGE, AggregateUnit.HOUR, R.string.export_hourly_average),
    DAILY_MIN(AggregateFunction.MIN, AggregateUnit.DAY, R.string.export_daily_min),
    DAILY_MAX(AggregateFunction.MAX, AggregateUnit.DAY, R.string.export_daily_max),
    DAILY_LATEST(AggregateFunction.LATEST, AggregateUnit.DAY, R.string.export_daily_latest),
    WEEKLY_AVERAGE(AggregateFunction.AVERAGE, AggregateUnit.WEEK, R.string.export_weekly_average),
    MONTHLY_AVERAGE(AggregateFunction.AVERAGE, AggregateUnit.MONTH, R.string.export_monthly_average),
    HOURLY_MIN(AggregateFunction.MIN, AggregateUnit.HOUR, R.string.export_hourly_min, isCommon = false),
    HOURLY_MAX(AggregateFunction.MAX, AggregateUnit.HOUR, R.string.export_hourly_max, isCommon = false),
    HOURLY_LATEST(AggregateFunction.LATEST, AggregateUnit.HOUR, R.string.export_hourly_latest, isCommon = false),
    WEEKLY_MIN(AggregateFunction.MIN, AggregateUnit.WEEK, R.string.export_weekly_min, isCommon = false),
    WEEKLY_MAX(AggregateFunction.MAX, AggregateUnit.WEEK, R.string.export_weekly_max, isCommon = false),
    WEEKLY_LATEST(AggregateFunction.LATEST, AggregateUnit.WEEK, R.string.export_weekly_latest, isCommon = false),
    MONTHLY_MIN(AggregateFunction.MIN, AggregateUnit.MONTH, R.string.export_monthly_min, isCommon = false),
    MONTHLY_MAX(AggregateFunction.MAX, AggregateUnit.MONTH, R.string.export_monthly_max, isCommon = false),
    MONTHLY_LATEST(AggregateFunction.LATEST, AggregateUnit.MONTH, R.string.export_monthly_latest, isCommon = false),
    ;

    companion object {
        /** What a type can be summed up to; the first is what choosing it means. Empty for a type without numbers. */
        fun of(type: RecordType): List<Amount> {
            val measured = type.fields.filter { it.metric.unit != null }
            if (measured.isEmpty()) return emptyList()
            val sums = measured.first().metric.daily == DailyRule.SUM
            return entries.filter { (it.function == AggregateFunction.SUM) == sums }
        }
    }
}

/** Every number of these types, by what was chosen for each. */
internal fun Map<RecordType, Set<Amount>>.series(): Set<AggregateSeries> = flatMapTo(LinkedHashSet()) { (type, amounts) ->
    type.fields.filter { it.metric.unit != null }.flatMap { field ->
        amounts.map { AggregateSeries(type.wire, field.name, it.function, it.unit) }
    }
}

/** The same the other way round. */
internal fun Set<AggregateSeries>.amounts(): Map<RecordType, Set<Amount>> =
    groupBy { RecordType.named(it.type) }.mapNotNull { (type, all) ->
        type?.let { it to all.mapNotNullTo(LinkedHashSet()) { one -> Amount.entries.find { it.function == one.function && it.unit == one.unit } } }
    }.toMap()

/** What the Export tab is about to export. Each launch starts with nothing chosen. */
data class ExportDraft(
    val types: Set<RecordType> = emptySet(),
    val aggregates: Map<RecordType, Set<Amount>> = emptyMap(),
    val routes: Boolean = false,
    val workoutDetails: Boolean = false,
    val range: ExportRange = ExportRange.MONTH,
    val firstDay: LocalDate = LocalDate.now().minusDays(29),
    val lastDay: LocalDate = LocalDate.now(),
    val format: ExportFormat = ExportFormat.CSV,
    val csv: CsvOptions = CsvOptions(),
    val zipped: Boolean = false,
) {
    val isEmpty get() = types.isEmpty() && aggregates.isEmpty()

    /** Why this can't be exported as it is, as a text's ID. */
    val problem: Int?
        get() = when {
            format != ExportFormat.CSV || csv.layout != CsvLayout.DAILY_SUMMARY -> null
            aggregates.isEmpty() -> R.string.export_summary_needs
            aggregates.values.flatten().any { it.unit != AggregateUnit.DAY } -> R.string.export_summary_only_daily
            else -> null
        }

    /** Keeps what was already chosen for a type, and starts a new one with its first amount. */
    fun aggregating(chosen: Set<RecordType>) =
        copy(aggregates = chosen.associateWith { aggregates[it] ?: setOf(Amount.of(it).first()) })

    fun toggling(type: RecordType, amount: Amount): ExportDraft {
        val now = aggregates[type].orEmpty()
        val amounts = if (amount in now) now - amount else now + amount
        return copy(aggregates = if (amounts.isEmpty()) aggregates - type else aggregates + (type to amounts))
    }

    /**
     * 30 days are today and the 29 before it: what Android lets an app read
     * without a further question to the person goes back no more than that.
     */
    fun start(today: LocalDate = LocalDate.now()): Long? = when (range) {
        ExportRange.MONTH -> today.minusDays(29)
        ExportRange.QUARTER -> today.minusDays(89)
        ExportRange.YEAR -> today.minusYears(1)
        ExportRange.ALL -> null
        ExportRange.CUSTOM -> firstDay
    }?.millis()

    /** Exclusive; null is up to now. */
    fun end(today: LocalDate = LocalDate.now()): Long? =
        if (range == ExportRange.CUSTOM && lastDay < today) lastDay.plusDays(1).millis() else null

    private fun LocalDate.millis() = atStartOfDay(ZoneId.systemDefault()).toInstant().toEpochMilli()

    private fun selection() = ExportSelection(
        types = types.mapTo(HashSet()) { it.wire },
        aggregates = aggregates.series(),
        routes = routes && RecordType.WORKOUT in types,
        workoutDetails = workoutDetails && RecordType.WORKOUT in types,
    )

    fun query() = ExportQuery(selection(), start(), end())

    /** Also what a workout's numbers come from. */
    fun typesToRead(): Set<RecordType> =
        ExportReader.typesToRead(selection(), format).mapNotNullTo(LinkedHashSet(), RecordType::named)
}
