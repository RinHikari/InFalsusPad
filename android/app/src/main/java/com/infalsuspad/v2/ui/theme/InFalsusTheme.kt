package com.infalsuspad.v2.ui.theme

import android.app.Activity
import android.os.Build
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.SpringSpec
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.material3.ColorScheme
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Shapes
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.dynamicDarkColorScheme
import androidx.compose.material3.dynamicLightColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.compositionLocalOf
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import androidx.core.view.WindowInsetsControllerCompat

private const val THEME_ANIM_DURATION_MS = 260

/**
 * Official Material 3 Expressive spring physics tokens:
 * - Spatial springs: expressive overshoot for movement & shape morphing (Side Sheet, toolbar corners).
 * - Effects springs: critically damped (no overshoot) for opacity & scrim transitions.
 */
object ExpressiveMotion {
    val SpatialIntOffset: SpringSpec<IntOffset> = spring(
        dampingRatio = 0.82f,
        stiffness = 380f
    )
    val FastSpatialDp: SpringSpec<Dp> = spring(
        dampingRatio = 0.72f,
        stiffness = 700f
    )
    val FastSpatialFloat: SpringSpec<Float> = spring(
        dampingRatio = 0.72f,
        stiffness = 700f
    )
    val EffectsFloat: SpringSpec<Float> = spring(
        dampingRatio = Spring.DampingRatioNoBouncy,
        stiffness = 800f
    )
}

/**
 * Dedicated rhythmic playfield palette (6K tracks & Sky Track beam) cleanly separated from
 * Material 3 UI chrome so UI controls follow pure Monet Dynamic Color while arcade lanes stay vivid.
 */
data class ArcadePalette(
    val isDark: Boolean,
    val cyan: Color,
    val magenta: Color,
    val canvasBackground: Color,
    val keyIdleSurface: Color
)

val LocalArcadePalette = compositionLocalOf {
    ArcadePalette(
        isDark = true,
        cyan = Color(0xFF00F0FF),
        magenta = Color(0xFFFF2A85),
        canvasBackground = Color(0xFF07090E),
        keyIdleSurface = Color(0xFF141B2B)
    )
}

private val ExpressiveShapes = Shapes(
    extraSmall = RoundedCornerShape(6.dp),
    small = RoundedCornerShape(10.dp),
    medium = RoundedCornerShape(16.dp),
    large = RoundedCornerShape(20.dp),
    extraLarge = RoundedCornerShape(28.dp)
)

// Harmonious Material 3 Expressive tonal baseline for Android 7.0–11 (API 24–30)
private val FallbackDarkScheme = darkColorScheme(
    primary = Color(0xFF8CD3FF),
    onPrimary = Color(0xFF00344C),
    primaryContainer = Color(0xFF004C6D),
    onPrimaryContainer = Color(0xFFCBE6FF),
    secondary = Color(0xFFB7C9D9),
    onSecondary = Color(0xFF21323F),
    secondaryContainer = Color(0xFF384956),
    onSecondaryContainer = Color(0xFFD3E5F5),
    tertiary = Color(0xFFD5BEE6),
    onTertiary = Color(0xFF3A2949),
    tertiaryContainer = Color(0xFF513F61),
    onTertiaryContainer = Color(0xFFF1DAFF),
    error = Color(0xFFFFB4AB),
    onError = Color(0xFF690005),
    errorContainer = Color(0xFF93000A),
    onErrorContainer = Color(0xFFFFDAD6),
    background = Color(0xFF0E1419),
    onBackground = Color(0xFFDFE3E8),
    surface = Color(0xFF0E1419),
    onSurface = Color(0xFFDFE3E8),
    surfaceVariant = Color(0xFF41484D),
    onSurfaceVariant = Color(0xFFC1C7CE),
    surfaceContainerLowest = Color(0xFF090F14),
    surfaceContainerLow = Color(0xFF161C21),
    surfaceContainer = Color(0xFF1B2026),
    surfaceContainerHigh = Color(0xFF252B30),
    surfaceContainerHighest = Color(0xFF30363B),
    outline = Color(0xFF8B9198),
    outlineVariant = Color(0xFF41484D)
)

private val FallbackLightScheme = lightColorScheme(
    primary = Color(0xFF006491),
    onPrimary = Color(0xFFFFFFFF),
    primaryContainer = Color(0xFFCBE6FF),
    onPrimaryContainer = Color(0xFF001E2F),
    secondary = Color(0xFF50606F),
    onSecondary = Color(0xFFFFFFFF),
    secondaryContainer = Color(0xFFD3E5F5),
    onSecondaryContainer = Color(0xFF0C1D29),
    tertiary = Color(0xFF69577A),
    onTertiary = Color(0xFFFFFFFF),
    tertiaryContainer = Color(0xFFF1DAFF),
    onTertiaryContainer = Color(0xFF241433),
    error = Color(0xFFBA1A1A),
    onError = Color(0xFFFFFFFF),
    errorContainer = Color(0xFFFFDAD6),
    onErrorContainer = Color(0xFF410002),
    background = Color(0xFFF6FAFE),
    onBackground = Color(0xFF181C20),
    surface = Color(0xFFF6FAFE),
    onSurface = Color(0xFF181C20),
    surfaceVariant = Color(0xFFDDE3EA),
    onSurfaceVariant = Color(0xFF41484D),
    surfaceContainerLowest = Color(0xFFFFFFFF),
    surfaceContainerLow = Color(0xFFF0F4F8),
    surfaceContainer = Color(0xFFEAEEF3),
    surfaceContainerHigh = Color(0xFFE5E9ED),
    surfaceContainerHighest = Color(0xFFDFE3E8),
    outline = Color(0xFF72787E),
    outlineVariant = Color(0xFFC1C7CE)
)

@Composable
private fun animateThemeColor(target: Color, label: String): Color =
    animateColorAsState(
        targetValue = target,
        animationSpec = tween(durationMillis = THEME_ANIM_DURATION_MS, easing = FastOutSlowInEasing),
        label = label
    ).value

@Composable
private fun animateColorScheme(target: ColorScheme): ColorScheme = target.copy(
    primary = animateThemeColor(target.primary, "primary"),
    onPrimary = animateThemeColor(target.onPrimary, "onPrimary"),
    primaryContainer = animateThemeColor(target.primaryContainer, "primaryContainer"),
    onPrimaryContainer = animateThemeColor(target.onPrimaryContainer, "onPrimaryContainer"),
    secondary = animateThemeColor(target.secondary, "secondary"),
    onSecondary = animateThemeColor(target.onSecondary, "onSecondary"),
    secondaryContainer = animateThemeColor(target.secondaryContainer, "secondaryContainer"),
    onSecondaryContainer = animateThemeColor(target.onSecondaryContainer, "onSecondaryContainer"),
    tertiary = animateThemeColor(target.tertiary, "tertiary"),
    onTertiary = animateThemeColor(target.onTertiary, "onTertiary"),
    tertiaryContainer = animateThemeColor(target.tertiaryContainer, "tertiaryContainer"),
    onTertiaryContainer = animateThemeColor(target.onTertiaryContainer, "onTertiaryContainer"),
    error = animateThemeColor(target.error, "error"),
    onError = animateThemeColor(target.onError, "onError"),
    errorContainer = animateThemeColor(target.errorContainer, "errorContainer"),
    onErrorContainer = animateThemeColor(target.onErrorContainer, "onErrorContainer"),
    background = animateThemeColor(target.background, "background"),
    onBackground = animateThemeColor(target.onBackground, "onBackground"),
    surface = animateThemeColor(target.surface, "surface"),
    onSurface = animateThemeColor(target.onSurface, "onSurface"),
    surfaceVariant = animateThemeColor(target.surfaceVariant, "surfaceVariant"),
    onSurfaceVariant = animateThemeColor(target.onSurfaceVariant, "onSurfaceVariant"),
    surfaceContainerLowest = animateThemeColor(target.surfaceContainerLowest, "surfaceContainerLowest"),
    surfaceContainerLow = animateThemeColor(target.surfaceContainerLow, "surfaceContainerLow"),
    surfaceContainer = animateThemeColor(target.surfaceContainer, "surfaceContainer"),
    surfaceContainerHigh = animateThemeColor(target.surfaceContainerHigh, "surfaceContainerHigh"),
    surfaceContainerHighest = animateThemeColor(target.surfaceContainerHighest, "surfaceContainerHighest"),
    outline = animateThemeColor(target.outline, "outline"),
    outlineVariant = animateThemeColor(target.outlineVariant, "outlineVariant")
)

@Composable
fun InFalsusTheme(
    themeMode: Int, // 0 = Follow System, 1 = Light, 2 = Dark
    content: @Composable () -> Unit
) {
    val context = LocalContext.current
    val view = LocalView.current
    val darkTheme = when (themeMode) {
        1 -> false
        2 -> true
        else -> isSystemInDarkTheme()
    }

    val targetScheme = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
        if (darkTheme) dynamicDarkColorScheme(context) else dynamicLightColorScheme(context)
    } else {
        if (darkTheme) FallbackDarkScheme else FallbackLightScheme
    }

    // Smooth 260ms FastOutSlowIn color interpolation without ever recreating Activity or dropping TCP
    val animatedScheme = animateColorScheme(targetScheme)

    val targetCyan = if (darkTheme) Color(0xFF00F0FF) else Color(0xFF007B8E)
    val targetMagenta = if (darkTheme) Color(0xFFFF2A85) else Color(0xFFC2185B)
    val targetCanvasBg = if (darkTheme) Color(0xFF080B10) else targetScheme.surfaceContainerLow
    val targetKeyIdle = if (darkTheme) targetScheme.surfaceContainer else targetScheme.surfaceContainerLowest

    val arcadePalette = ArcadePalette(
        isDark = darkTheme,
        cyan = animateThemeColor(targetCyan, "arcadeCyan"),
        magenta = animateThemeColor(targetMagenta, "arcadeMagenta"),
        canvasBackground = animateThemeColor(targetCanvasBg, "arcadeCanvasBg"),
        keyIdleSurface = animateThemeColor(targetKeyIdle, "arcadeKeyIdle")
    )

    if (!view.isInEditMode) {
        SideEffect {
            val window = (context as? Activity)?.window ?: return@SideEffect
            val insetsController = WindowInsetsControllerCompat(window, view)
            insetsController.isAppearanceLightStatusBars = !darkTheme
            insetsController.isAppearanceLightNavigationBars = !darkTheme
        }
    }

    CompositionLocalProvider(LocalArcadePalette provides arcadePalette) {
        MaterialTheme(
            colorScheme = animatedScheme,
            shapes = ExpressiveShapes,
            content = content
        )
    }
}
