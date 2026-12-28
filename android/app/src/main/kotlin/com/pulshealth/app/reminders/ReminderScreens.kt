package com.pulshealth.app.reminders

import android.Manifest
import android.content.Context
import android.content.Intent
import android.provider.Settings
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LifecycleEventEffect
import com.pulshealth.app.R
import com.pulshealth.app.ui.Group
import com.pulshealth.app.ui.Item
import com.pulshealth.app.ui.Line
import com.pulshealth.app.ui.MainButton
import com.pulshealth.app.ui.MenuItem
import com.pulshealth.app.ui.Screen
import com.pulshealth.app.ui.SwitchItem
import com.pulshealth.core.ReminderSettings
import kotlinx.coroutines.launch

/** Settings, Reminders: for all servers of the person. */
@Composable
fun RemindersScreen(reminders: Reminders, onBack: () -> Unit) {
    val settings by reminders.settings.collectAsState()
    var allowed by remember { mutableStateOf(reminders.isAllowed) }
    // Android's own settings can change it meanwhile.
    LifecycleEventEffect(Lifecycle.Event.ON_RESUME) { allowed = reminders.isAllowed }
    val allow = rememberNotifications { allowed = reminders.isAllowed }
    val scope = rememberCoroutineScope()
    val change = { new: ReminderSettings -> scope.launch { reminders.change(new) }; Unit }

    Screen(stringResource(R.string.reminders), onBack) {
        Group {
            SwitchItem(R.string.reminders_on, settings.isOn) { change(settings.copy(isOn = it)) }
            if (settings.isOn) {
                Line()
                MenuItem(
                    R.string.reminders_after, ReminderSettings.DAYS, settings.days,
                    { pluralStringResource(R.plurals.reminders_days, it, it) },
                ) { change(settings.copy(days = it)) }
                Line()
                SwitchItem(R.string.reminders_weekly, settings.weekly) { change(settings.copy(weekly = it)) }
            }
        }
        if (settings.isOn && !allowed) {
            Group {
                Item(stringResource(R.string.reminders_not_allowed), trailing = { TextButton(allow) { Text(stringResource(R.string.allow)) } })
            }
        }
    }
}

/** What [Reminders] asks once, over the page that is open. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun ReminderQuestion(reminders: Reminders) {
    val question by reminders.question.collectAsState()
    val settings by reminders.settings.collectAsState()
    val scope = rememberCoroutineScope()
    val allow = rememberNotifications {}
    val asked = question ?: return
    ModalBottomSheet(reminders::answered, sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)) {
        ReminderQuestionText(asked, settings.days) { yes ->
            reminders.answered()
            when {
                !yes -> if (asked == Reminders.Question.ALLOW) scope.launch { reminders.change(settings.copy(isOn = false)) }
                asked == Reminders.Question.ALLOW -> allow()
                else -> scope.launch { reminders.change(settings.copy(days = minOf(settings.days, 3), weekly = true)) }
            }
        }
    }
}

@Composable
internal fun ReminderQuestionText(question: Reminders.Question, days: Int, onAnswer: (Boolean) -> Unit) = Column(
    Modifier.fillMaxWidth().padding(start = 24.dp, end = 24.dp, bottom = 24.dp),
    verticalArrangement = Arrangement.spacedBy(12.dp),
    horizontalAlignment = Alignment.CenterHorizontally,
) {
    Icon(painterResource(R.drawable.ic_notifications), null, Modifier.size(44.dp), MaterialTheme.colorScheme.primary)
    val sooner = question == Reminders.Question.SOONER
    Text(
        stringResource(if (sooner) R.string.reminder_ask_sooner else R.string.reminder_ask_allow),
        style = MaterialTheme.typography.headlineSmall, textAlign = TextAlign.Center,
    )
    Text(
        if (sooner) stringResource(R.string.reminder_ask_sooner_text) else pluralStringResource(R.plurals.reminder_ask_allow_text, days, days),
        color = MaterialTheme.colorScheme.onSurfaceVariant, textAlign = TextAlign.Center,
    )
    MainButton(stringResource(R.string.reminder_yes), { onAnswer(true) }, Modifier.padding(top = 12.dp))
    TextButton({ onAnswer(false) }) { Text(stringResource(R.string.reminder_no)) }
}

/** Android's own question. Refused twice, it no longer appears, and its settings are the only way left. */
@Composable
private fun rememberNotifications(onAnswer: () -> Unit): () -> Unit {
    val context = LocalContext.current
    var askedAt by rememberSaveable { mutableLongStateOf(0) }
    val question = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { granted ->
        if (!granted && System.currentTimeMillis() - askedAt < 1_000) context.openNotificationSettings()
        onAnswer()
    }
    return {
        if (context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == android.content.pm.PackageManager.PERMISSION_GRANTED) {
            // Allowed once, and switched off in Android's settings since.
            context.openNotificationSettings()
        } else {
            askedAt = System.currentTimeMillis()
            question.launch(Manifest.permission.POST_NOTIFICATIONS)
        }
    }
}

private fun Context.openNotificationSettings() = startActivity(
    Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).putExtra(Settings.EXTRA_APP_PACKAGE, packageName),
)
