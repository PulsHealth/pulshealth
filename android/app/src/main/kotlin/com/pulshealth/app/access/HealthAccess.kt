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
    val context = LocalContext.current
    val links = LocalUriHandler.current
    val resources = LocalResources.current
    val answered by rememberUpdatedState(onAnswer)
    var asking by rememberSaveable { mutableStateOf(emptyList<String>()) }
    var asked by rememberSaveable { mutableStateOf(emptyList<String>()) }
    var askedAt by rememberSaveable { mutableLongStateOf(0) }
    val android = rememberLauncherForActivityResult(PermissionController.createRequestPermissionResultContract()) { granted ->
        val refused = asked.any { type -> RecordType.entries.none { it.wire == type && HealthConnectSource.permission(it) in granted } }
        // Refused twice, Android no longer shows its screen and answers at
        // once; its settings are then the only way left.
        if (refused && System.currentTimeMillis() - askedAt < 1_000) context.openHealthSettings()
        answered()
    }

    if (asking.isNotEmpty()) {
        val types = RecordType.entries.filter { it.wire in asking }
        ModalBottomSheet({ asking = emptyList() }, sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)) {
            Column(
                Modifier.verticalScroll(rememberScrollState()).padding(start = 24.dp, end = 24.dp, bottom = 24.dp),
                verticalArrangement = Arrangement.spacedBy(16.dp),
            ) {
                Text(stringResource(R.string.access_title), style = MaterialTheme.typography.headlineSmall)
                Text(stringResource(R.string.access_what), style = MaterialTheme.typography.bodyLarge)
                Text(stringResource(R.string.access_when), style = MaterialTheme.typography.bodyLarge)
                Text(
                    types.map { resources.getString(it.label) }.sorted().joinToString(", "),
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
                MainButton(stringResource(R.string.access_continue), {
                    asked = asking
                    asking = emptyList()
                    askedAt = System.currentTimeMillis()
                    android.launch(HealthConnectSource.permissions(context, types.toSet()))
                })
                TextButton({ links.openUri(PRIVACY_POLICY) }, Modifier.align(Alignment.CenterHorizontally)) {
                    Text(stringResource(R.string.privacy_policy))
                }
            }
        }
    }
    return { types -> asking = types.map { it.wire } }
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
