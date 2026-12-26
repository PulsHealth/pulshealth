package com.pulshealth.app.requests

import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.Color
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.browser.auth.AuthTabIntent
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.text.input.TextFieldLineLimits
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.FilterQuality
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import androidx.core.graphics.createBitmap
import androidx.core.net.toUri
import androidx.navigation.NavGraphBuilder
import androidx.navigation.NavHostController
import androidx.navigation.compose.composable
import com.pulshealth.app.PulsHealthApp
import com.pulshealth.app.R
import com.pulshealth.app.connections.openPage
import com.pulshealth.app.connections.title
import com.pulshealth.app.export.AggregatesPicker
import com.pulshealth.app.export.Choice
import com.pulshealth.app.export.ChosenRow
import com.pulshealth.app.export.DayItem
import com.pulshealth.app.ui.MenuItem
import com.pulshealth.app.export.Note
import com.pulshealth.app.export.label
import com.pulshealth.app.export.shareIntent
import com.pulshealth.app.types.QuickChoices
import com.pulshealth.app.types.TypeCategory
import com.pulshealth.app.types.TypePicker
import com.pulshealth.app.types.label
import com.pulshealth.app.types.rememberOfferedTypes
import com.pulshealth.app.ui.Group
import com.pulshealth.app.ui.Item
import com.pulshealth.app.ui.Line
import com.pulshealth.app.ui.MainButton
import com.pulshealth.app.ui.Screen
import com.pulshealth.core.QrCode
import com.pulshealth.core.RecordType
import com.pulshealth.core.SignIn
import com.pulshealth.core.export.ExportFormat
import com.pulshealth.sync.Exporter
import com.pulshealth.sync.Server
import com.pulshealth.sync.SyncController.CanAsk
import java.io.File
import java.net.URI
import java.time.LocalDate
import kotlinx.coroutines.launch

private const val WEBSITE = "app.pulshealth.com"
private const val RECEIVER = "https://pulshealth.com/docs/requests/"

/** Longer web links make a code too fine to scan well. The site's link builder draws the line there too. */
private const val LONGEST_WEB_LINK = 1_000

/** The pages of Request data under [root], which every tab that offers it has. */
fun NavGraphBuilder.ask(app: PulsHealthApp, nav: NavHostController, root: String, onServer: () -> Unit) {
    val back: () -> Unit = { nav.popBackStack() }
    composable(root) {
        AskScreen(
            app, rememberServers(app), back, { nav.navigate("$root/samples") }, { nav.navigate("$root/aggregates") }, { nav.navigate("$root/destination") },
            onLink = { nav.navigate("$root/link") { launchSingleTop = true } },
        )
    }
    composable("$root/samples") { AskSamples(app, back) }
    composable("$root/aggregates") { AggregatesPicker(app.ask.draft, app.ask::change, back) }
    composable("$root/destination") { AskDestination(app, rememberServers(app), back, onServer) }
    composable("$root/link") {
        val link = app.ask.link
        val done = {
            nav.popBackStack(root, inclusive = true)
            app.ask.done()
        }
        if (link != null) AskLink(link) { done() } else LaunchedEffect(Unit) { nav.popBackStack(root, inclusive = false) }
    }
}

@Composable
private fun rememberServers(app: PulsHealthApp): List<Server> {
    val state by app.sync.state.collectAsState()
    return state.servers.map { it.server }
}

@Composable
internal fun AskScreen(
    app: PulsHealthApp,
    servers: List<Server>,
    onBack: () -> Unit,
    onSamples: () -> Unit,
    onAggregates: () -> Unit,
    onDestination: () -> Unit,
    onLink: () -> Unit,
) {
    val ask = app.ask
    val draft = ask.draft
    val context = LocalContext.current
    val destination = ask.destination(servers)
    val offered = rememberOfferedTypes()
    LaunchedEffect(servers.map { it.id to it.paused }) { ask.askServers(servers) }
    LaunchedEffect(ask.link) { if (ask.link != null) onLink() }

    val signIn = rememberSignIn(app) { signedIn ->
        if (signedIn) ask.create(Destination.PulsHealth) {} else ask.failed(R.string.sign_in_failed)
    }

    Screen(stringResource(R.string.ask_title), onBack) {
        Group {
            Choice(listOf(false, true), ask.once, { if (it) R.string.ask_once else R.string.ask_sync }) { ask.once = it }
        }
        Group(stringResource(R.string.export_data)) {
            ChosenRow(
                R.string.raw_samples, offered.filter { it in draft.types }, R.drawable.ic_vital_signs, TypeCategory.HEART.color, onSamples,
            )
            Line()
            ChosenRow(
                R.string.export_aggregates, offered.filter { it in draft.aggregates }, R.drawable.ic_bar_chart, TypeCategory.ACTIVITY.color, onAggregates,
            )
        }
        val missing = ask.onlyAndroid().map { stringResource(it.label) }
        if (missing.isNotEmpty() && destination != Destination.PulsHealth) Note(stringResource(R.string.ask_not_on_iphone, missing.joinToString(", ")))
        if (ask.once && draft.aggregates.isNotEmpty() && destination is Destination.Own) Note(stringResource(R.string.ask_values_from_iphone))

        if (ask.once) {
            Group(stringResource(R.string.ask_days)) {
                DayItem(R.string.ask_from, draft.firstDay, null, draft.lastDay) { ask.change(draft.copy(firstDay = it)) }
                Line()
                DayItem(R.string.ask_through, draft.lastDay, draft.firstDay, LocalDate.now()) { ask.change(draft.copy(lastDay = it)) }
            }
        }

        Group(stringResource(R.string.ask_destination)) {
            when (destination) {
                is Destination.Own -> Item(destination.server.title, onClick = onDestination)
                Destination.PulsHealth -> Item(stringResource(R.string.pulshealth_server), onClick = onDestination)
                Destination.AFile -> Item(stringResource(R.string.ask_file), onClick = onDestination)
                null -> Item(stringResource(R.string.ask_server), value = stringResource(R.string.ask_choose), onClick = onDestination)
            }
            if (destination == Destination.AFile) {
                Line()
                MenuItem(R.string.export_format, ExportFormat.entries, draft.format, { stringResource(it.label) }) { ask.change(draft.copy(format = it)) }
                Line()
                MenuItem(
                    R.string.ask_sent_to, listOf(false, true), ask.uploads,
                    { stringResource(if (it) R.string.ask_web_address else R.string.ask_they_choose) },
                ) { ask.uploads = it }
                if (ask.uploads) {
                    Column(Modifier.padding(start = 16.dp, end = 16.dp, bottom = 8.dp)) {
                        OutlinedTextField(
                            ask.address, Modifier.fillMaxWidth(), label = { Text(stringResource(R.string.ask_address)) },
                            placeholder = { Text("https://") }, lineLimits = TextFieldLineLimits.SingleLine,
                            keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Uri, autoCorrectEnabled = false),
                        )
                        TextButton({ context.openPage(RECEIVER) }) { Text(stringResource(R.string.ask_address_needs)) }
                    }
                }
            }
        }
        (destination as? Destination.Own)?.let { Ask.localHost(it.server) }?.let { Note(stringResource(R.string.ask_local, it)) }

        Group(stringResource(R.string.ask_what_they_see)) {
            Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                OutlinedTextField(
                    ask.name, Modifier.fillMaxWidth(), label = { Text(stringResource(R.string.ask_name)) },
                    lineLimits = TextFieldLineLimits.SingleLine,
                )
                OutlinedTextField(ask.message, Modifier.fillMaxWidth(), label = { Text(stringResource(R.string.ask_message)) })
            }
        }

        val misfit = ask.misfit(destination)
        (misfit ?: ask.problem)?.let { Text(it, color = MaterialTheme.colorScheme.error) }
        MainButton(
            stringResource(R.string.ask_create), { destination?.let { ask.create(it, signIn) } },
            enabled = !ask.busy && !draft.isEmpty && destination != null && misfit == null,
        )
    }
}

/** Opens the sign-in page of the PulsHealth server over the app; [onResult] says whether someone signed in. */
@Composable
internal fun rememberSignIn(app: PulsHealthApp, onResult: (Boolean) -> Unit): () -> Unit {
    val browser = rememberLauncherForActivityResult(AuthTabIntent.AuthenticateUserResultContract()) { result ->
        val callback = result.resultUri
        // Closing the page is an answer too, and needs no message.
        if (result.resultCode == AuthTabIntent.RESULT_OK && callback != null) {
            app.mainScope.launch { onResult(app.account.finish(callback.toString())) }
        }
    }
    return {
        try {
            AuthTabIntent.Builder().build().launch(browser, app.account.start().toUri(), SignIn.CALLBACK.substringBefore(':'))
        } catch (_: ActivityNotFoundException) {
            onResult(false)
        }
    }
}

@Composable
private fun AskSamples(app: PulsHealthApp, onBack: () -> Unit) {
    val ask = app.ask
    val offered = rememberOfferedTypes()
    val servers = rememberServers(app)
    val choose = { types: Set<RecordType> -> ask.change(ask.draft.copy(types = types)) }
    Screen(stringResource(R.string.raw_samples), onBack, actions = { QuickChoices(offered, ask.draft.types, choose) }) {
        TypePicker(ask.draft.types, choose, offered)
        // A file never has maps, and the PulsHealth server takes no workouts.
        if (RecordType.WORKOUT in ask.draft.types && ask.destination(servers) is Destination.Own) {
            Group {
                Item(
                    stringResource(R.string.access_maps),
                    Modifier.toggleable(ask.routes, role = Role.Switch) { ask.routes = it },
                    trailing = { Switch(ask.routes, onCheckedChange = null, Modifier.padding(end = 12.dp)) },
                )
            }
        }
    }
}

@Composable
internal fun AskDestination(app: PulsHealthApp, servers: List<Server>, onBack: () -> Unit, onServer: () -> Unit) {
    val ask = app.ask
    val chosen = ask.destination(servers)
    LaunchedEffect(servers.map { it.id to it.paused }) { ask.askServers(servers) }
    val choose = { destination: Destination -> ask.choose(destination); onBack() }
    Screen(stringResource(R.string.ask_destination), onBack) {
        Group {
            for (server in ask.own(servers)) {
                val answer = ask.answers[server.id]
                Place(server.title, detail(server, answer), chosen == Destination.Own(server), answer == CanAsk.YES) { choose(Destination.Own(server)) }
                Line()
            }
            // PulsHealth's own server collects for as long as it goes on.
            if (ask.once) Place(stringResource(R.string.ask_file), null, chosen == Destination.AFile) { choose(Destination.AFile) }
            else Place(stringResource(R.string.pulshealth_server), WEBSITE, chosen == Destination.PulsHealth) { choose(Destination.PulsHealth) }
            Line()
            Item(stringResource(R.string.ask_other_server), onClick = onServer)
        }
    }
}

@Composable
private fun detail(server: Server, answer: CanAsk?): String? = when (answer) {
    CanAsk.PAUSED -> stringResource(R.string.ask_paused)
    CanAsk.UNREACHABLE -> stringResource(R.string.ask_unreachable)
    CanAsk.NEEDS_UPDATE -> stringResource(R.string.ask_needs_update)
    CanAsk.NOT_OWNER -> stringResource(R.string.ask_not_owner)
    CanAsk.YES, null -> URI(server.url).host.takeIf { server.name != null }
}

@Composable
private fun Place(title: String, detail: String?, isChosen: Boolean, enabled: Boolean = true, onClick: () -> Unit) = Column(
    Modifier.selectable(isChosen, enabled, Role.RadioButton, onClick = onClick).fillMaxWidth().heightIn(min = 60.dp).padding(horizontal = 16.dp, vertical = 8.dp),
    verticalArrangement = Arrangement.Center,
) {
    val alpha = if (enabled) 1f else 0.5f
    Row(verticalAlignment = Alignment.CenterVertically) {
        Column(Modifier.weight(1f)) {
            Text(title, style = MaterialTheme.typography.bodyLarge, color = MaterialTheme.colorScheme.onSurface.copy(alpha = alpha))
            if (detail != null) Text(detail, style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
        if (isChosen) Icon(painterResource(R.drawable.ic_check_circle), null, tint = MaterialTheme.colorScheme.primary)
    }
}

/** The request, ready to hand over. */
@Composable
internal fun AskLink(link: String, onDone: () -> Unit) {
    val context = LocalContext.current
    val code = remember(link) {
        if (link.startsWith("https://") && link.length > LONGEST_WEB_LINK) null else QrCode.of(link)?.picture()
    }
    // Going back would only offer to make another.
    BackHandler(onBack = onDone)
    Screen(stringResource(R.string.ask_title), actions = { TextButton(onDone) { Text(stringResource(R.string.done)) } }) {
        Text(stringResource(R.string.ask_ready), Modifier.semantics { heading() }, style = MaterialTheme.typography.headlineSmall)
        if (code != null) {
            Image(
                code.asImageBitmap(), stringResource(R.string.ask_code),
                Modifier.align(Alignment.CenterHorizontally).padding(vertical = 12.dp).size(320.dp)
                    .background(androidx.compose.ui.graphics.Color.White, RoundedCornerShape(24.dp)).padding(8.dp),
                filterQuality = FilterQuality.None,
            )
        }
        MainButton(stringResource(R.string.ask_share_link), { context.startActivity(context.sendLink(link)) }, icon = R.drawable.ic_share)
        if (code != null) {
            FilledTonalButton({ context.sendCode(code) }, Modifier.fillMaxWidth().heightIn(min = 52.dp)) {
                Text(stringResource(R.string.ask_share_code))
            }
        }
    }
}

private fun Context.sendLink(link: String): Intent {
    // One that opens only in the app says where to get it. A web address has a page that does.
    val text = if (link.startsWith("puls://")) getString(R.string.ask_open_with) + "\n" + link else link
    return Intent.createChooser(Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, text), null)
}

private fun Context.sendCode(code: Bitmap) {
    val folder = Exporter.Folder.REQUESTS.of(this).apply { mkdirs() }
    val file = File(folder, "pulshealth-request.png")
    file.outputStream().use { code.compress(Bitmap.CompressFormat.PNG, 100, it) }
    startActivity(shareIntent(listOf(file)))
}

/** With the white border that a scanner needs, large enough to print. */
private fun QrCode.picture(): Bitmap {
    val scale = maxOf(4, 1_000 / (size + 8))
    val side = (size + 8) * scale
    val pixels = IntArray(side * side) { index ->
        val x = index % side / scale - 4
        val y = index / side / scale - 4
        if (x in 0 until size && y in 0 until size && this[x, y]) Color.BLACK else Color.WHITE
    }
    return createBitmap(side, side).apply { setPixels(pixels, 0, side, 0, 0, side, side) }
}
