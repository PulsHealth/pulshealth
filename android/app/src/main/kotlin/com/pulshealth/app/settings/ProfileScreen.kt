package com.pulshealth.app.settings

import android.text.format.DateUtils
import androidx.annotation.StringRes
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.text.input.InputTransformation
import androidx.compose.foundation.text.input.TextFieldLineLimits
import androidx.compose.foundation.text.input.TextFieldState
import androidx.compose.foundation.text.input.maxLength
import androidx.compose.foundation.text.input.rememberTextFieldState
import androidx.compose.material3.DatePicker
import androidx.compose.material3.DatePickerDialog
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.SelectableDates
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.rememberDatePickerState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.foundation.selection.toggleable
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import com.pulshealth.app.R
import com.pulshealth.app.connections.title
import com.pulshealth.app.ui.Group
import com.pulshealth.app.ui.Item
import com.pulshealth.app.ui.Line
import com.pulshealth.app.ui.MenuItem
import com.pulshealth.app.ui.Screen
import com.pulshealth.core.Profile
import com.pulshealth.sync.Server
import java.time.LocalDate
import java.time.format.DateTimeFormatter
import java.time.format.FormatStyle

/** What the person says about themselves, and which servers get it: none until they say so. */
@Composable
internal fun ProfileScreen(before: Profile, servers: List<Server>, onBack: () -> Unit, onSave: (Profile, Set<Long>) -> Unit) {
    val name = rememberTextFieldState(before.name.orEmpty())
    val email = rememberTextFieldState(before.email.orEmpty())
    var born by rememberSaveable { mutableStateOf(before.dateOfBirth?.toEpochDay()) }
    var sex by rememberSaveable { mutableStateOf(before.sex) }
    val gotIt = servers.filter { it.getsProfile }.map { it.id }
    var chosen by rememberSaveable { mutableStateOf(gotIt) }

    fun TextFieldState.value() = text.toString().trim().ifEmpty { null }
    val profile = Profile(name.value(), email.value(), born?.let(LocalDate::ofEpochDay), sex)
    val takers = servers.filter { it.takesProfile || it.getsProfile }

    Screen(
        stringResource(R.string.profile), onBack,
        actions = {
            TextButton({ onSave(profile, chosen.toSet()) }, enabled = profile != before || chosen.toSet() != gotIt.toSet()) {
                Text(stringResource(R.string.save))
            }
        },
    ) {
        Group {
            Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                Field(R.string.profile_name, name, KeyboardType.Text)
                Field(R.string.profile_email, email, KeyboardType.Email)
            }
            Line()
            Birthday(born?.let(LocalDate::ofEpochDay)) { born = it?.toEpochDay() }
            Line()
            MenuItem(R.string.profile_sex, listOf(null) + Profile.Sex.entries, sex, { stringResource(it.label) }) { sex = it }
        }
        if (takers.isNotEmpty()) {
            Group(stringResource(R.string.profile_send)) {
                takers.forEachIndexed { index, server ->
                    if (index > 0) Line()
                    val on = server.id in chosen
                    Item(
                        server.title,
                        Modifier.toggleable(on, role = Role.Switch) { chosen = if (it) chosen + server.id else chosen - server.id },
                        trailing = { Switch(on, null, Modifier.padding(end = 12.dp)) },
                    )
                }
            }
        }
    }
}

private val Profile.Sex?.label
    get() = when (this) {
        null -> R.string.profile_unset
        Profile.Sex.FEMALE -> R.string.profile_female
        Profile.Sex.MALE -> R.string.profile_male
        Profile.Sex.OTHER -> R.string.profile_other
    }

@Composable
private fun Field(@StringRes label: Int, state: TextFieldState, keyboard: KeyboardType) = OutlinedTextField(
    state, Modifier.fillMaxWidth(), label = { Text(stringResource(label)) }, lineLimits = TextFieldLineLimits.SingleLine,
    // What the server takes.
    inputTransformation = InputTransformation.maxLength(200),
    keyboardOptions = KeyboardOptions(keyboardType = keyboard, autoCorrectEnabled = false),
)

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun Birthday(day: LocalDate?, onChange: (LocalDate?) -> Unit) {
    var open by rememberSaveable { mutableStateOf(false) }
    Item(
        stringResource(R.string.profile_birthday),
        value = day?.format(DateTimeFormatter.ofLocalizedDate(FormatStyle.MEDIUM)) ?: stringResource(R.string.profile_unset),
        onClick = { open = true },
    )
    if (!open) return
    // The picker speaks in midnights of UTC, whatever the phone's zone.
    val today = LocalDate.now()
    val picker = rememberDatePickerState(
        initialSelectedDateMillis = day?.let { it.toEpochDay() * DateUtils.DAY_IN_MILLIS },
        initialDisplayedMonthMillis = (day ?: today.minusYears(30)).toEpochDay() * DateUtils.DAY_IN_MILLIS,
        yearRange = 1900..today.year,
        selectableDates = object : SelectableDates {
            override fun isSelectableDate(utcTimeMillis: Long) = utcTimeMillis <= today.toEpochDay() * DateUtils.DAY_IN_MILLIS
        },
    )
    DatePickerDialog(
        onDismissRequest = { open = false },
        confirmButton = {
            TextButton(
                { open = false; onChange(LocalDate.ofEpochDay(picker.selectedDateMillis!! / DateUtils.DAY_IN_MILLIS)) },
                enabled = picker.selectedDateMillis != null,
            ) { Text(stringResource(R.string.done)) }
        },
        dismissButton = { TextButton({ open = false; onChange(null) }) { Text(stringResource(R.string.profile_clear)) } },
    ) { DatePicker(picker) }
}
