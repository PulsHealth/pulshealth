package com.pulshealth.app.ui

import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.draw.clip
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.IconButtonDefaults
import androidx.compose.material3.FilledTonalIconButton
import androidx.compose.material3.TopAppBar
import androidx.annotation.DrawableRes
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.IconButton
import androidx.compose.material3.LargeTopAppBar
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.material3.TopAppBarDefaults
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.nestedscroll.nestedScroll
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import com.pulshealth.app.R

/** A page: a large title and, under it, [Group]s of [Item]s. [compact] is for one that should fit without scrolling. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun Screen(
    title: String,
    onBack: (() -> Unit)? = null,
    actions: @Composable () -> Unit = {},
    compact: Boolean = false,
    content: @Composable ColumnScope.() -> Unit,
) {
    val scroll = TopAppBarDefaults.exitUntilCollapsedScrollBehavior()
    Scaffold(
        modifier = Modifier.nestedScroll(scroll.nestedScrollConnection),
        topBar = {
            if (onBack == null) TopAppBar(
                title = { Text(title, style = MaterialTheme.typography.headlineLarge) },
                actions = { actions() },
                expandedHeight = 76.dp,
                scrollBehavior = TopAppBarDefaults.pinnedScrollBehavior(),
            ) else LargeTopAppBar(
                title = { Text(title, fontWeight = FontWeight.SemiBold) },
                navigationIcon = {
                    run {
                        FilledTonalIconButton(
                            onBack, Modifier.padding(start = 8.dp),
                            colors = IconButtonDefaults.filledTonalIconButtonColors(MaterialTheme.colorScheme.surfaceContainer, MaterialTheme.colorScheme.onSurface),
                        ) { Icon(painterResource(R.drawable.ic_back), stringResource(R.string.back)) }
                    }
                },
                actions = { actions() },
                expandedHeight = if (compact) TopAppBarDefaults.MediumAppBarExpandedHeight else 124.dp,
                scrollBehavior = scroll,
            )
        },
    ) { insets ->
        Column(
            Modifier.padding(insets).imePadding().verticalScroll(rememberScrollState())
                .padding(PaddingValues(16.dp, 8.dp, 16.dp, 32.dp)),
            verticalArrangement = Arrangement.spacedBy(if (compact) 8.dp else 12.dp),
            content = content,
        )
    }
}

@Composable
fun Group(title: String? = null, content: @Composable ColumnScope.() -> Unit) {
    if (title != null) {
        Text(
            title,
            Modifier.padding(start = 8.dp, top = 12.dp).semantics { heading() },
            style = MaterialTheme.typography.titleMedium,
        )
    }
    Column(
        Modifier.fillMaxWidth().clip(RoundedCornerShape(24.dp)),
        verticalArrangement = Arrangement.spacedBy(2.dp),
        content = content,
    )
}

/** One line in a [Group], with a quieter [detail] under it. With [onClick] it opens something, and says so with an arrow. */
@Composable
fun Item(
    title: String,
    modifier: Modifier = Modifier,
    value: String? = null,
    onClick: (() -> Unit)? = null,
    trailing: (@Composable () -> Unit)? = null,
    leading: (@Composable () -> Unit)? = null,
    detail: String? = null,
    @DrawableRes arrow: Int = R.drawable.ic_chevron,
) = Row(
    Modifier.segment().then(modifier)
        .then(if (onClick != null) Modifier.clickable(onClick = onClick) else Modifier)
        .fillMaxWidth().heightIn(min = 60.dp)
        .padding(start = 16.dp, end = if (trailing == null) 16.dp else 4.dp),
    horizontalArrangement = Arrangement.spacedBy(12.dp),
    verticalAlignment = Alignment.CenterVertically,
) {
    leading?.invoke()
    Column(Modifier.weight(1f).padding(vertical = 8.dp)) {
        Text(title, style = MaterialTheme.typography.bodyLarge)
        if (detail != null) Text(detail, style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
    }
    if (value != null) Text(value, color = MaterialTheme.colorScheme.onSurfaceVariant)
    if (onClick != null) {
        Icon(painterResource(arrow), null, tint = MaterialTheme.colorScheme.onSurfaceVariant)
    }
    trailing?.invoke()
}

/** What a page is for, as wide as the page. White on the iPhone app's blue, light and dark. */
@Composable
fun MainButton(
    text: String,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    enabled: Boolean = true,
    @DrawableRes icon: Int? = null,
) = Button(
    onClick,
    modifier.fillMaxWidth().heightIn(min = 56.dp),
    enabled,
    colors = LocalPhoneColors.current.let { if (it == null) ButtonDefaults.buttonColors(Color(0xFF0070D1), Color.White) else ButtonDefaults.buttonColors(it.primary, it.onPrimary) },
) {
    if (icon != null) Icon(painterResource(icon), null, Modifier.padding(end = 8.dp).size(20.dp))
    Text(text, style = MaterialTheme.typography.titleMedium)
}

/** The line between two [Item]s. */
@Composable
fun Line() = Unit
