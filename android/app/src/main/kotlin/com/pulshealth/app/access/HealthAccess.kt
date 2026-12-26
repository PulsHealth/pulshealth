package com.pulshealth.app.access

import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.health.connect.HealthConnectManager
import android.provider.Settings
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalResources
import androidx.compose.ui.platform.LocalUriHandler
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import androidx.health.connect.client.PermissionController
import com.pulshealth.app.R
import com.pulshealth.app.types.label
import com.pulshealth.app.ui.MainButton
import com.pulshealth.core.RecordType
import com.pulshealth.sync.HealthConnectSource

const val PRIVACY_POLICY = "https://pulshealth.com/privacy/"

/**
 * The only way any page asks for Health Connect data. Calling what this returns
 * first shows our own sheet, which says what is read and where it goes, and
 * only its button opens Android's. Google Play requires both, in this order,
 * and dismissing ours is a no.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun rememberHealthAccess(onAnswer: () -> Unit): (Set<RecordType>) -> Unit {
    var asking by rememberSaveable { mutableStateOf(emptyList<String>()) }
    val android = rememberAndroidHealthAccess(onAnswer)
    if (asking.isNotEmpty()) {
        val types = RecordType.entries.filterTo(LinkedHashSet()) { it.wire in asking }
        ModalBottomSheet({ asking = emptyList() }, sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)) {
            Column(
                Modifier.verticalScroll(rememberScrollState()).padding(start = 24.dp, end = 24.dp, bottom = 24.dp),
                verticalArrangement = Arrangement.spacedBy(16.dp),
            ) {
                Text(stringResource(R.string.access_title), style = MaterialTheme.typography.headlineSmall)
                HealthAccessText(types)
                MainButton(stringResource(R.string.access_continue), {
                    asking = emptyList()
                    android(types)
                })
                PrivacyPolicyButton(Modifier.align(Alignment.CenterHorizontally))
            }
        }
    }
    return { types -> asking = types.map { it.wire } }
}

/** What our own page or sheet has to say before Android's: what is read, and where it goes. */
@Composable
internal fun HealthAccessText(types: Set<RecordType>) {
    val resources = LocalResources.current
    Text(stringResource(R.string.access_what), style = MaterialTheme.typography.bodyLarge)
    Text(stringResource(R.string.access_when), style = MaterialTheme.typography.bodyLarge)
    Text(
        types.map { resources.getString(it.label) }.sorted().joinToString(", "),
        color = MaterialTheme.colorScheme.onSurfaceVariant,
    )
}

@Composable
internal fun PrivacyPolicyButton(modifier: Modifier = Modifier) {
    val links = LocalUriHandler.current
    TextButton({ links.openUri(PRIVACY_POLICY) }, modifier) { Text(stringResource(R.string.privacy_policy)) }
}

/** Only for a page that shows [HealthAccessText] itself; every other one uses [rememberHealthAccess]. */
@Composable
internal fun rememberAndroidHealthAccess(onAnswer: () -> Unit): (Set<RecordType>) -> Unit {
    val context = LocalContext.current
    val answered by rememberUpdatedState(onAnswer)
    var asked by rememberSaveable { mutableStateOf(emptyList<String>()) }
    var askedAt by rememberSaveable { mutableLongStateOf(0) }
    val android = rememberLauncherForActivityResult(PermissionController.createRequestPermissionResultContract()) { granted ->
        val refused = asked.any { type -> RecordType.entries.none { it.wire == type && HealthConnectSource.permission(it) in granted } }
        // Refused twice, Android no longer shows its screen and answers at
        // once; its settings are then the only way left.
        if (refused && System.currentTimeMillis() - askedAt < 1_000) context.openHealthSettings()
        answered()
    }
    return { types ->
        asked = types.map { it.wire }
        askedAt = System.currentTimeMillis()
        android.launch(HealthConnectSource.permissions(context, types))
    }
}

fun Context.openHealthSettings() = startActivity(
    Intent(HealthConnectManager.ACTION_MANAGE_HEALTH_PERMISSIONS).putExtra(Intent.EXTRA_PACKAGE_NAME, packageName),
)

/** Health Connect is a part of Android that updates by itself, or here. */
fun Context.openSystemUpdate() = try {
    startActivity(Intent("android.settings.MODULE_UPDATE_SETTINGS"))
} catch (_: ActivityNotFoundException) {
    startActivity(Intent(Settings.ACTION_SETTINGS))
}
