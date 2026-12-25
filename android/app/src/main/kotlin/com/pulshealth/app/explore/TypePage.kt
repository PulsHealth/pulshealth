package com.pulshealth.app.explore

import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.Button
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.LifecycleResumeEffect
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.pulshealth.app.R
import com.pulshealth.app.access.rememberHealthAccess
import com.pulshealth.app.types.rememberOfferedTypes
import com.pulshealth.app.ui.Screen
import java.time.LocalDate
import kotlinx.coroutines.launch

/** What every card of a type's page needs to know. */
class PageContext(val model: ExploreModel, val type: ExploreType, val history: Boolean, val onAllowHistory: () -> Unit) {
    val today: LocalDate = LocalDate.now()
}

@Composable
fun TypePage(model: ExploreModel, type: ExploreType, onBack: () -> Unit) {
    val state by model.state.collectAsStateWithLifecycle()
    val scope = rememberCoroutineScope()
    val refresh = { scope.launch { model.refresh() }; Unit }
    val ask = rememberHealthAccess(refresh)
    LifecycleResumeEffect(model) {
        refresh()
        onPauseOrDispose {}
    }
    val page = PageContext(model, type, state.history) { ask(setOf(type.record)) }

    Screen(type.title(), onBack) {
        Quiet(
            if (type.about == R.string.about_nutrient) stringResource(type.about, type.title().replaceFirstChar { it.lowercase() }) else stringResource(type.about),
            Modifier.padding(horizontal = 4.dp),
        )
        when {
            state.granted == null && state.failed -> ChartCard(stringResource(R.string.explore_failed)) {
                Button(refresh, Modifier.fillMaxWidth().heightIn(min = 48.dp)) { Text(stringResource(R.string.explore_retry)) }
            }
            state.granted == null || state.allows(type) && !state.knows(type) && !state.failed ->
                Box(Modifier.fillMaxWidth().padding(48.dp), Alignment.Center) { CircularProgressIndicator() }
            !state.allows(type) -> ChartCard(stringResource(R.string.explore_no_access)) {
                if (type.record in rememberOfferedTypes()) {
                    Button({ ask(setOf(type.record)) }, Modifier.fillMaxWidth().heightIn(min = 52.dp)) {
                        Text(stringResource(R.string.explore_allow))
                    }
                }
            }
            state.knows(type) && state.latest(type) == null ->
                ChartCard(stringResource(R.string.explore_no_data), stringResource(R.string.explore_empty)) {}
            else -> when (type.kind) {
                PageKind.AMOUNT -> {
                    ValuesCard(page)
                    RecordedCard(page)
                }
                PageKind.LEVEL -> {
                    ValuesCard(page)
                    RangeCard(page)
                    RecordedCard(page)
                }
                PageKind.TIME -> {
                    ValuesCard(page)
                    SessionsCard(page)
                }
                PageKind.SLEEP -> SleepCards(page)
                PageKind.WORKOUTS -> WorkoutCards(page)
                PageKind.BLOOD_PRESSURE -> {
                    BloodPressureCard(page)
                    RecordedCard(page)
                }
                PageKind.ENTRIES -> EntryCards(page)
            }
        }
    }
}

/** Without the permission for the past, Health Connect gives the last 30 days and says nothing of the rest. */
@Composable
fun HistoryLine(page: PageContext) {
    if (page.history) return
    Row(verticalAlignment = Alignment.CenterVertically) {
        Quiet(stringResource(R.string.explore_history), Modifier.weight(1f))
        TextButton(page.onAllowHistory) { Text(stringResource(R.string.explore_allow)) }
    }
}
