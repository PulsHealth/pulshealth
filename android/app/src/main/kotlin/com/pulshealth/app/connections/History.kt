package com.pulshealth.app.connections

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import com.pulshealth.app.R
import com.pulshealth.app.types.label
import com.pulshealth.app.ui.Group
import com.pulshealth.app.ui.Item
import com.pulshealth.app.ui.Line
import com.pulshealth.app.ui.Screen
import com.pulshealth.sync.SentCopy
import java.net.URI

/** What was sent once, without a connection. */
@Composable
fun HistoryScreen(copies: List<SentCopy>, onBack: () -> Unit, onForget: (SentCopy) -> Unit) {
    var opened by rememberSaveable { mutableStateOf<Long?>(null) }
    Screen(stringResource(R.string.connection_history), onBack) {
        if (copies.isEmpty()) {
            Text(stringResource(R.string.history_none), color = MaterialTheme.colorScheme.onSurfaceVariant)
        } else {
            Group {
                copies.forEachIndexed { index, copy ->
                    if (index > 0) Line()
                    Item(
                        URI(copy.url).host, detail = stringResource(R.string.copy_sent_on, day(copy.time)),
                        onClick = { opened = copy.id },
                    )
                }
            }
        }
    }
    copies.find { it.id == opened }?.let { copy ->
        CopyDialog(copy, onClose = { opened = null }, onForget = { opened = null; onForget(copy) })
    }
}

@Composable
private fun CopyDialog(copy: SentCopy, onClose: () -> Unit, onForget: () -> Unit) = AlertDialog(
    onDismissRequest = onClose,
    title = { Text(URI(copy.url).host) },
    text = {
        Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
            Text(copy.types.map { stringResource(it.label) }.joinToString(", "))
            Text("${day(copy.period.first)} – ${day(copy.period.last)}")
            Text(stringResource(R.string.copy_stays), color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
    },
    confirmButton = { TextButton(onClose) { Text(stringResource(R.string.done)) } },
    dismissButton = { TextButton(onForget) { Text(stringResource(R.string.copy_forget)) } },
)
