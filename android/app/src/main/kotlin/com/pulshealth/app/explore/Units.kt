package com.pulshealth.app.explore

import android.icu.util.LocaleData
import android.icu.util.ULocale
import androidx.core.text.util.LocalePreferences
import java.text.NumberFormat
import java.util.Locale
import kotlin.math.abs

/** A unit for the screen, and what turns Health Connect's number into it. */
data class DisplayUnit(val label: String?, val factor: Double = 1.0, val offset: Double = 0.0, val whole: Boolean = false) {
    fun value(stored: Double) = stored * factor + offset

    /** A number already in this unit. */
    fun shown(value: Double, withUnit: Boolean = true) =
        number(if (whole) Math.round(value).toDouble() else value) + if (withUnit) suffix else ""

    fun text(stored: Double) = shown(value(stored))

    val suffix get() = if (label == null) "" else "\u00A0$label"
}

/** What this phone's region measures in. */
data class Region(
    val miles: Boolean = false,
    val pounds: Boolean = false,
    val fahrenheit: Boolean = false,
    val mmol: Boolean = false,
) {
    companion object {
        fun current(locale: Locale = Locale.getDefault()): Region {
            val system = LocaleData.getMeasurementSystem(ULocale.forLocale(locale))
            val us = system == LocaleData.MeasurementSystem.US
            return Region(
                miles = us || system == LocaleData.MeasurementSystem.UK,
                pounds = us,
                // Android has a setting of its own for the temperature.
                fahrenheit = LocalePreferences.getTemperatureUnit(locale) == LocalePreferences.TemperatureUnit.FAHRENHEIT,
                mmol = locale.country in mmolCountries,
            )
        }

        private val mmolCountries = setOf(
            "AU", "CA", "CH", "CN", "CZ", "DK", "EE", "FI", "GB", "HK", "HR", "HU", "IE", "IS", "KZ", "LV", "MY", "NL",
            "NO", "NZ", "RU", "SE", "SG", "SI", "SK", "UA", "VN", "ZA",
        )
    }
}

/** How this region reads a type; [unit] is the one Health Connect's number came in. */
fun displayUnit(id: String, unit: String?, region: Region = Region.current()): DisplayUnit = when (unit) {
    null, "count" -> DisplayUnit(null)
    "m" -> when (id) {
        "distance" -> if (region.miles) DisplayUnit("mi", 1 / 1_609.344) else DisplayUnit("km", 0.001)
        "height" -> if (region.pounds) DisplayUnit("in", 1 / 0.0254) else DisplayUnit("cm", 100.0)
        else -> if (region.pounds) DisplayUnit("ft", 1 / 0.3048) else DisplayUnit("m")
    }
    "m/s" -> if (region.miles) DisplayUnit("mph", 3_600 / 1_609.344) else DisplayUnit("km/h", 3.6)
    "kg" -> if (region.pounds) DisplayUnit("lb", 1 / 0.45359237) else DisplayUnit("kg")
    "degC" -> when {
        !region.fahrenheit -> DisplayUnit("°C")
        id == "skin_temperature_delta" -> DisplayUnit("°F", 1.8)
        else -> DisplayUnit("°F", 1.8, 32.0)
    }
    "mL" -> if (region.pounds) DisplayUnit("fl oz", 1 / 29.5735295625) else DisplayUnit("mL")
    "mmol/L" -> if (region.mmol) DisplayUnit("mmol/L") else DisplayUnit("mg/dL", 18.01559)
    "count/min" -> DisplayUnit(
        when (id) {
            "heart_rate", "resting_heart_rate" -> "bpm"
            "step_cadence" -> "steps/min"
            "cycling_cadence" -> "rpm"
            else -> "per min"
        },
        whole = id in setOf("heart_rate", "resting_heart_rate"),
    )
    "ml/kg*min" -> DisplayUnit("mL/kg·min")
    "mcg" -> DisplayUnit("µg")
    "percent" -> DisplayUnit("%")
    "kcal/day" -> DisplayUnit("kcal")
    "s" -> DisplayUnit("min", 1 / 60.0)
    else -> DisplayUnit(unit)
}

/** With as many decimals as the number's size warrants. */
fun number(value: Double): String = NumberFormat.getNumberInstance().apply {
    maximumFractionDigits = when {
        abs(value) >= 1_000 -> 0
        abs(value) >= 10 -> 1
        else -> 2
    }
}.format(value + 0.0)
