package com.pulshealth.app.introduction

import androidx.compose.ui.unit.Dp
import androidx.compose.ui.draw.clip
import androidx.compose.foundation.layout.offset
import androidx.compose.material3.ExperimentalMaterial3ExpressiveApi
import androidx.compose.material3.toShape
import androidx.compose.material3.MaterialShapes
import com.pulshealth.app.ui.ShapeIcon
import com.pulshealth.app.ui.shape
import com.pulshealth.app.ui.tones
import android.content.Context
import androidx.activity.compose.BackHandler
import androidx.annotation.DrawableRes
import androidx.annotation.StringRes
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.core.content.edit
import com.pulshealth.app.R
import com.pulshealth.app.access.HealthAccessText
import com.pulshealth.app.access.PrivacyPolicyButton
import com.pulshealth.app.access.rememberAndroidHealthAccess
import com.pulshealth.app.types.TypeCategory
import com.pulshealth.app.types.commonTypes
import com.pulshealth.app.types.rememberOfferedTypes
import com.pulshealth.app.ui.MainButton
import kotlinx.coroutines.launch

/** Whether the introduction was seen. Someone who comes in by a link has something else to do. */
class IntroductionSeen(context: Context) {
    private val saved = context.getSharedPreferences("introduction", Context.MODE_PRIVATE)
    var value: Boolean
        get() = saved.getBoolean("seen", false)
        set(new) = saved.edit { putBoolean("seen", new) }
}

private enum class Page { WELCOME, EXPORT, SYNC, HEALTH }

/**
 * What the app is for, and then Android's question about health data. The last
 * page is the one Google Play wants right before that question. With [onClose] it
 * is shown again from Settings and can be left at any time.
 */
@Composable
fun Introduction(onDone: () -> Unit, onClose: (() -> Unit)? = null, firstPage: Int = 0) {
    val pages = rememberPagerState(firstPage) { Page.entries.size }
    val scope = rememberCoroutineScope()
    val types = rememberOfferedTypes().filterTo(LinkedHashSet()) { it in commonTypes }
    val ask = rememberAndroidHealthAccess(onDone)
    BackHandler(onClose != null || pages.currentPage > 0) {
        if (pages.currentPage > 0) scope.launch { pages.animateScrollToPage(pages.currentPage - 1) } else onClose?.invoke()
    }
    Surface(Modifier.fillMaxSize()) {
        Column(Modifier.safeDrawingPadding()) {
            if (onClose != null) {
                IconButton(onClose) { Icon(painterResource(R.drawable.ic_close), stringResource(R.string.close)) }
            }
            HorizontalPager(pages, Modifier.weight(1f)) { page ->
                when (Page.entries[page]) {
                    Page.WELCOME -> WelcomePage()
                    Page.EXPORT -> ExportPage()
                    Page.SYNC -> SyncPage()
                    Page.HEALTH -> Centered {
                        BigIcon(R.drawable.ic_ecg_heart, TypeCategory.HEART.color)
                        Title(R.string.intro_health_title)
                        Column(verticalArrangement = Arrangement.spacedBy(16.dp)) { HealthAccessText(types) }
                        PrivacyPolicyButton()
                    }
                }
            }
            Column(
                Modifier.align(Alignment.CenterHorizontally).widthIn(max = WIDTH).padding(horizontal = 24.dp, vertical = 12.dp),
                verticalArrangement = Arrangement.spacedBy(16.dp),
                horizontalAlignment = Alignment.CenterHorizontally,
            ) {
                MainButton(stringResource(R.string.access_continue), {
                    if (pages.currentPage == Page.HEALTH.ordinal) ask(types)
                    else scope.launch { pages.animateScrollToPage(pages.currentPage + 1) }
                })
                Dots(pages.currentPage)
            }
        }
    }
}

private val WIDTH = 560.dp

@Composable
private fun WelcomePage() = Centered {
    ShapesPicture()
    Title(R.string.intro_welcome, MaterialTheme.typography.headlineLarge)
    Feature(R.drawable.ic_explore, R.string.tab_explore, R.string.intro_explore)
    Feature(R.drawable.ic_export, R.string.tab_export, R.string.intro_export)
    Feature(R.drawable.ic_connections, R.string.tab_connections, R.string.intro_connections)
}

@Composable
private fun ExportPage() = Centered {
    BigIcon(R.drawable.ic_export)
    Title(R.string.intro_export_title)
    Quiet(R.string.intro_export_text)
    Feature(R.drawable.ic_list, R.string.raw_samples, R.string.intro_samples)
    Feature(R.drawable.ic_bar_chart, R.string.export_aggregates, R.string.intro_aggregates)
}

@Composable
private fun SyncPage() = Centered {
    BigIcon(R.drawable.ic_sync)
    Title(R.string.intro_sync_title)
    Quiet(R.string.intro_sync_text)
    Feature(R.drawable.ic_storage, R.string.connect_title, R.string.intro_server)
    Feature(R.drawable.ic_group, R.string.share_title, R.string.intro_share)
}

/** In the middle of the page, and scrolling where large text doesn't fit. */
@Composable
private fun Centered(content: @Composable () -> Unit) = BoxWithConstraints(Modifier.fillMaxSize()) {
    Box(
        Modifier.verticalScroll(rememberScrollState()).fillMaxWidth().heightIn(min = maxHeight),
        contentAlignment = Alignment.Center,
    ) {
        Column(
            Modifier.widthIn(max = WIDTH).padding(24.dp),
            verticalArrangement = Arrangement.spacedBy(20.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
        ) { content() }
    }
}

@Composable
private fun BigIcon(@DrawableRes icon: Int, color: Color = MaterialTheme.colorScheme.primary) =
    tones(color).let { ShapeIcon(icon, TypeCategory.HEART.shape, it.ground, it.ink, size = 168.dp) }

/** The app's own line on a large shape, with the kinds of data around it. */
@OptIn(ExperimentalMaterial3ExpressiveApi::class)
@Composable
private fun ShapesPicture() = Box(Modifier.size(320.dp, 264.dp)) {
    val colors = MaterialTheme.colorScheme
    Box(Modifier.align(Alignment.Center).size(208.dp).clip(MaterialShapes.Cookie9Sided.toShape()).background(colors.primary), Alignment.Center) {
        Icon(painterResource(R.drawable.ic_launcher_foreground), null, Modifier.size(250.dp), colors.onPrimary)
    }
    @Composable
    fun small(category: TypeCategory, at: Alignment, size: Dp, x: Dp, y: Dp) = tones(category.color).let {
        ShapeIcon(category.icon, category.shape, it.ground, it.ink, Modifier.align(at).offset(x, y), size)
    }
    small(TypeCategory.HEART, Alignment.TopStart, 88.dp, 0.dp, 12.dp)
    small(TypeCategory.ACTIVITY, Alignment.TopEnd, 72.dp, (-8).dp, 0.dp)
    small(TypeCategory.SLEEP, Alignment.BottomStart, 68.dp, 12.dp, (-8).dp)
    small(TypeCategory.NUTRITION, Alignment.BottomEnd, 84.dp, 0.dp, (-4).dp)
}

@Composable
private fun Title(@StringRes text: Int, style: TextStyle = MaterialTheme.typography.headlineMedium) =
    Text(stringResource(text), Modifier.semantics { heading() }, style = style, textAlign = TextAlign.Center)

@Composable
private fun Quiet(@StringRes text: Int) = Text(
    stringResource(text), color = MaterialTheme.colorScheme.onSurfaceVariant,
    style = MaterialTheme.typography.bodyLarge, textAlign = TextAlign.Center,
)

@Composable
private fun Feature(@DrawableRes icon: Int, @StringRes title: Int, @StringRes text: Int) = Row(
    Modifier.fillMaxWidth().semantics(mergeDescendants = true) {},
    horizontalArrangement = Arrangement.spacedBy(16.dp),
) {
    ShapeIcon(icon, CircleShape, MaterialTheme.colorScheme.primaryContainer, MaterialTheme.colorScheme.onPrimaryContainer, size = 44.dp)
    Column {
        Text(stringResource(title), style = MaterialTheme.typography.titleMedium)
        Text(stringResource(text), color = MaterialTheme.colorScheme.onSurfaceVariant)
    }
}

@Composable
private fun Dots(current: Int) {
    val label = stringResource(R.string.intro_page, current + 1, Page.entries.size)
    Row(Modifier.clearAndSetSemantics { contentDescription = label }, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
        for (page in Page.entries) {
            val here = page.ordinal == current
            Box(
                Modifier.size(if (here) 22.dp else 7.dp, 7.dp).background(
                    if (here) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.outlineVariant, CircleShape,
                ),
            )
        }
    }
}
