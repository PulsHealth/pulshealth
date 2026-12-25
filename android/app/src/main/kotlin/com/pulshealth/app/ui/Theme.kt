package com.pulshealth.app.ui

import androidx.compose.ui.unit.sp
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.material3.Typography
import androidx.compose.material3.ColorScheme
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.ui.graphics.Color

/** The iPhone app's colours: blue on white or black, with quiet grey cards. */
private val light = lightColorScheme(
    primary = Color(0xFF0070D1),
    onPrimary = Color.White,
    primaryContainer = Color(0xFFD9ECFC),
    onPrimaryContainer = Color(0xFF004B8D),
    secondaryContainer = Color(0xFFD9ECFC),
    onSecondaryContainer = Color(0xFF004B8D),
    background = Color(0xFFEDF1F8),
    surface = Color(0xFFEDF1F8),
    onSurface = Color(0xFF111114),
    onSurfaceVariant = Color(0xFF5F5F66),
    surfaceContainer = Color(0xFFFCFCFF),
    surfaceContainerHigh = Color.White,
    outlineVariant = Color(0xFFE2E2E8),
    error = Color(0xFFC62828),
)

private val dark = darkColorScheme(
    primary = Color(0xFF3DA9FF),
    onPrimary = Color(0xFF00233F),
    primaryContainer = Color(0xFF0B2F4C),
    onPrimaryContainer = Color(0xFFA9D8FF),
    secondaryContainer = Color(0xFF0B2F4C),
    onSecondaryContainer = Color(0xFFA9D8FF),
    background = Color(0xFF0E1013),
    surface = Color(0xFF0E1013),
    onSurface = Color(0xFFF2F2F7),
    onSurfaceVariant = Color(0xFFA0A0A8),
    surfaceContainer = Color(0xFF1C1F24),
    surfaceContainerHigh = Color(0xFF2C2C2E),
    outlineVariant = Color(0xFF38383A),
    error = Color(0xFFFF7A70),
)

private val type = Typography().run {
    copy(
        displayMedium = displayMedium.copy(fontWeight = FontWeight.SemiBold, letterSpacing = (-1).sp),
        headlineLarge = headlineLarge.copy(fontWeight = FontWeight.SemiBold, letterSpacing = (-0.5).sp),
        headlineMedium = headlineMedium.copy(fontWeight = FontWeight.SemiBold),
        headlineSmall = headlineSmall.copy(fontWeight = FontWeight.SemiBold),
        titleLarge = titleLarge.copy(fontWeight = FontWeight.SemiBold),
        titleMedium = titleMedium.copy(fontWeight = FontWeight.SemiBold),
        labelLarge = labelLarge.copy(fontWeight = FontWeight.SemiBold),
    )
}

/** Tests and previews can put the phone's own colours here, as the wallpaper would. */
val LocalPhoneColors = staticCompositionLocalOf<ColorScheme?> { null }

@Composable
fun PulsTheme(content: @Composable () -> Unit) =
    MaterialTheme(LocalPhoneColors.current ?: if (isSystemInDarkTheme()) dark else light, typography = type, content = content)
