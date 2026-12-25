package com.pulshealth.app.ui

import androidx.annotation.DrawableRes
import androidx.compose.foundation.background
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.ButtonGroupDefaults
import androidx.compose.material3.ExperimentalMaterial3ExpressiveApi
import androidx.compose.material3.Icon
import androidx.compose.material3.LocalContentColor
import androidx.compose.material3.MaterialShapes
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.ToggleButton
import androidx.compose.material3.ToggleButtonDefaults
import androidx.compose.material3.toShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.pulshealth.app.types.TypeCategory

/** The tones made of one colour: the ground, what is written on it, and what is drawn on it. */
class Tones(val ground: Color, val ink: Color, val mark: Color)

@Composable
fun tones(color: Color): Tones =
    if (isSystemInDarkTheme()) Tones(lerp(Color(0xFF101114), color, 0.20f), lerp(color, Color.White, 0.78f), color)
    else Tones(lerp(Color.White, color, 0.17f), lerp(color, Color.Black, 0.62f), lerp(color, Color.Black, 0.08f))

/** Everything inside is written in the tones of [color]. */
@Composable
fun Tinted(color: Color, content: @Composable () -> Unit) {
    val tones = tones(color)
    MaterialTheme(
        MaterialTheme.colorScheme.copy(
            primary = tones.ink, onPrimary = tones.ground, onSurface = tones.ink, onSurfaceVariant = tones.ink.copy(alpha = 0.78f),
            surfaceContainer = tones.ground, outlineVariant = tones.ink.copy(alpha = 0.14f),
            secondaryContainer = tones.ink.copy(alpha = 0.10f), onSecondaryContainer = tones.ink,
        ),
    ) { CompositionLocalProvider(LocalContentColor provides tones.ink, content) }
}

/** Each category has a shape of Android's own, so that it is known by more than its colour. */
@OptIn(ExperimentalMaterial3ExpressiveApi::class)
val TypeCategory.shape: Shape
    @Composable get() = when (this) {
        TypeCategory.ACTIVITY -> MaterialShapes.Sunny
        TypeCategory.BODY -> MaterialShapes.Cookie4Sided
        TypeCategory.HEART -> MaterialShapes.Cookie9Sided
        TypeCategory.RESPIRATORY -> MaterialShapes.Clover4Leaf
        TypeCategory.SLEEP -> MaterialShapes.Cookie6Sided
        TypeCategory.WORKOUTS -> MaterialShapes.Pentagon
        TypeCategory.VITALS -> MaterialShapes.Cookie12Sided
        TypeCategory.NUTRITION -> MaterialShapes.Clover8Leaf
        TypeCategory.CYCLE -> MaterialShapes.Flower
        TypeCategory.OTHER -> MaterialShapes.Cookie7Sided
    }.toShape()

@Composable
fun ShapeIcon(
    @DrawableRes icon: Int, shape: Shape, ground: Color, ink: Color, modifier: Modifier = Modifier, size: Dp = 48.dp,
) = Box(modifier.size(size).clip(shape).background(ground), Alignment.Center) {
    Icon(painterResource(icon), null, Modifier.size(size * 0.5f), ink)
}

/** One piece of a [Group]: its own surface, with small corners where it meets the next. */
@Composable
fun Modifier.segment(): Modifier = clip(RoundedCornerShape(4.dp)).background(MaterialTheme.colorScheme.surfaceContainer)

/** One of a few, as Android's connected buttons: the chosen one is filled and round. */
@OptIn(ExperimentalMaterial3ExpressiveApi::class)
@Composable
fun <T> ConnectedChoice(all: List<T>, chosen: T, label: @Composable (T) -> String, modifier: Modifier = Modifier, onChange: (T) -> Unit) = Row(
    modifier.fillMaxWidth().selectableGroup(),
    Arrangement.spacedBy(ButtonGroupDefaults.ConnectedSpaceBetween),
) {
    all.forEachIndexed { index, item ->
        ToggleButton(
            item == chosen, { onChange(item) },
            Modifier.weight(1f).heightIn(min = 44.dp).semantics { role = Role.RadioButton },
            shapes = when (index) {
                0 -> ButtonGroupDefaults.connectedLeadingButtonShapes()
                all.lastIndex -> ButtonGroupDefaults.connectedTrailingButtonShapes()
                else -> ButtonGroupDefaults.connectedMiddleButtonShapes()
            },
            colors = ToggleButtonDefaults.colors(
                containerColor = MaterialTheme.colorScheme.secondaryContainer,
                contentColor = MaterialTheme.colorScheme.onSecondaryContainer,
                checkedContainerColor = MaterialTheme.colorScheme.primary,
                checkedContentColor = MaterialTheme.colorScheme.onPrimary,
            ),
            contentPadding = PaddingValues(horizontal = 4.dp),
        ) { Text(label(item), maxLines = 1, softWrap = false) }
    }
}
