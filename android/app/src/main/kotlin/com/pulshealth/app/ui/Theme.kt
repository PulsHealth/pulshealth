package com.pulshealth.app.ui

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
    background = Color(0xFFF2F2F7),
    surface = Color(0xFFF2F2F7),
    onSurface = Color(0xFF111114),
    onSurfaceVariant = Color(0xFF5F5F66),
    surfaceContainer = Color.White,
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
    background = Color.Black,
    surface = Color.Black,
    onSurface = Color(0xFFF2F2F7),
    onSurfaceVariant = Color(0xFFA0A0A8),
    surfaceContainer = Color(0xFF1C1C1E),
    surfaceContainerHigh = Color(0xFF2C2C2E),
    outlineVariant = Color(0xFF38383A),
    error = Color(0xFFFF7A70),
)

@Composable
fun PulsTheme(content: @Composable () -> Unit) =
    MaterialTheme(if (isSystemInDarkTheme()) dark else light, content = content)
