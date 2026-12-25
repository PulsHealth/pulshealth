package com.pulshealth.app

import androidx.annotation.StringRes
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import java.time.LocalDate
import java.time.format.DateTimeFormatter
import java.time.format.FormatStyle

/**
 * The iPhone app's plans and US prices (docs/appstore/subscriptions.md). Nothing
 * can be bought yet and nothing is locked. Once Google Play sells them, the
 * prices come from there, in the person's own currency.
 */
enum class Plan(@StringRes val label: Int, @StringRes val detail: Int, val price: String) {
    YEARLY(R.string.pro_yearly, R.string.pro_yearly_detail, "$12.00"),
    LIFETIME(R.string.pro_lifetime, R.string.pro_lifetime_detail, "$24.00"),
    MONTHLY(R.string.pro_monthly, R.string.pro_monthly_detail, "$2.00"),
}

/**
 * The last free day, or null while no end is set. An update sets it well ahead,
 * so that everyone sees the date here and on the first screen before it comes.
 */
private val freeUntil: LocalDate? = null

@Composable
fun freeText(): String = freeUntil
    ?.let { stringResource(R.string.pro_free_until, it.format(DateTimeFormatter.ofLocalizedDate(FormatStyle.MEDIUM))) }
    ?: stringResource(R.string.pro_free)

@Composable
fun ProScreen(onBack: () -> Unit) = Screen(stringResource(R.string.pro), onBack) {
    Group {
        Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Text(freeText(), style = MaterialTheme.typography.headlineSmall, color = MaterialTheme.colorScheme.primary)
            Text(stringResource(R.string.pro_free_detail), style = MaterialTheme.typography.bodyLarge)
        }
    }
    Group(stringResource(R.string.pro_included)) {
        Lines(R.string.pro_history, R.string.pro_history_detail)
        HorizontalDivider(Modifier.padding(start = 16.dp))
        Lines(R.string.pro_types, R.string.pro_types_detail)
        HorizontalDivider(Modifier.padding(start = 16.dp))
        Lines(R.string.pro_future, R.string.pro_future_detail)
    }
    Group(stringResource(R.string.pro_plans)) {
        Plan.entries.forEachIndexed { index, plan ->
            if (index > 0) HorizontalDivider(Modifier.padding(start = 16.dp))
            Lines(plan.label, plan.detail, plan.price, if (plan == Plan.YEARLY) R.string.pro_save else null)
        }
    }
}

@Composable
private fun Lines(title: Int, detail: Int, value: String? = null, badge: Int? = null) = Row(
    Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 12.dp).semantics(mergeDescendants = true) {},
    horizontalArrangement = Arrangement.spacedBy(12.dp),
    verticalAlignment = Alignment.CenterVertically,
) {
    Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
            Text(stringResource(title), style = MaterialTheme.typography.titleMedium)
            if (badge != null) {
                Text(
                    stringResource(badge),
                    Modifier.background(MaterialTheme.colorScheme.primary, CircleShape).padding(horizontal = 8.dp, vertical = 2.dp),
                    color = MaterialTheme.colorScheme.onPrimary,
                    style = MaterialTheme.typography.labelMedium,
                )
            }
        }
        Text(
            stringResource(detail),
            color = MaterialTheme.colorScheme.onSurfaceVariant,
            style = MaterialTheme.typography.bodyMedium,
        )
    }
    if (value != null) Text(value, style = MaterialTheme.typography.titleMedium)
}
