package com.infalsuspad.v2.model

import android.content.Context
import java.io.File

data class PadSettings(
    val skyRatio: Float = 0.35f,
    val edgeDeadzoneDp: Float = 16f,
    val keyGapDp: Float = 8f,
    val slideAcrossKeys: Boolean = true,
    val showStatusBar: Boolean = true,
    val hapticEnabled: Boolean = true,
    val hapticStrength: Int = 2, // 1 = 轻柔, 2 = 适中, 3 = 强劲
    // Official Theme Mode: 0 = Follow System, 1 = Light, 2 = Dark
    val themeMode: Int = 0,
    // 4-Parameter Custom Photo Background
    val hasCustomBackground: Boolean = false,
    val bgOverlayOpacity: Float = 0.45f, // 0f..1f (45%)
    val bgOverlayTint: Int = 0,          // 0 = Follow Theme, 1 = Dark, 2 = Light
    val bgBlurRadius: Float = 6f,        // 0f..25f
    val bgFillMode: Int = 0,             // 0 = Fill, 1 = Fit, 2 = Stretch
    val bgAlignMode: Int = 1             // 0 = Top, 1 = Center, 2 = Bottom
) {
    fun sanitized(): PadSettings = copy(
        skyRatio = skyRatio.coerceIn(0.20f, 0.55f),
        edgeDeadzoneDp = edgeDeadzoneDp.coerceIn(0f, 72f),
        keyGapDp = keyGapDp.coerceIn(0f, 24f),
        hapticStrength = hapticStrength.coerceIn(1, 3),
        themeMode = themeMode.coerceIn(0, 2),
        bgOverlayOpacity = bgOverlayOpacity.coerceIn(0f, 1f),
        bgOverlayTint = bgOverlayTint.coerceIn(0, 2),
        bgBlurRadius = bgBlurRadius.coerceIn(0f, 25f),
        bgFillMode = bgFillMode.coerceIn(0, 2),
        bgAlignMode = bgAlignMode.coerceIn(0, 2)
    )

    fun resetBackgroundParams(): PadSettings = copy(
        bgOverlayOpacity = Defaults.bgOverlayOpacity,
        bgOverlayTint = Defaults.bgOverlayTint,
        bgBlurRadius = Defaults.bgBlurRadius,
        bgFillMode = Defaults.bgFillMode,
        bgAlignMode = Defaults.bgAlignMode
    )

    fun resetLayoutParams(): PadSettings = copy(
        skyRatio = Defaults.skyRatio,
        edgeDeadzoneDp = Defaults.edgeDeadzoneDp,
        keyGapDp = Defaults.keyGapDp,
        slideAcrossKeys = Defaults.slideAcrossKeys,
        showStatusBar = Defaults.showStatusBar,
        hapticEnabled = Defaults.hapticEnabled,
        hapticStrength = Defaults.hapticStrength
    )

    companion object {
        private const val PREF_NAME = "infalsus_pad_v2_prefs"
        private const val K_SKY_RATIO = "sky_ratio"
        private const val K_DEADZONE = "edge_deadzone_dp"
        private const val K_KEY_GAP = "key_gap_dp"
        private const val K_SLIDE_ACROSS = "slide_across_keys"
        private const val K_SHOW_STATUS = "show_status_bar"
        private const val K_HAPTIC_ENABLED = "haptic_enabled"
        private const val K_HAPTIC_STRENGTH = "haptic_strength"
        private const val K_THEME_MODE = "theme_mode"
        private const val K_HAS_CUSTOM_BG = "has_custom_bg"
        private const val K_BG_OVERLAY_OPACITY = "bg_overlay_opacity"
        private const val K_BG_OVERLAY_TINT = "bg_overlay_tint"
        private const val K_BG_BLUR_RADIUS = "bg_blur_radius"
        private const val K_BG_FILL_MODE = "bg_fill_mode"
        private const val K_BG_ALIGN_MODE = "bg_align_mode"

        val Defaults = PadSettings()

        fun customBackgroundFile(context: Context): File = File(context.filesDir, "custom_bg.jpg")

        fun load(context: Context): PadSettings {
            val prefs = context.getSharedPreferences(PREF_NAME, Context.MODE_PRIVATE)
            val savedHasBg = prefs.getBoolean(K_HAS_CUSTOM_BG, false)
            val bgExists = savedHasBg && customBackgroundFile(context).exists()
            return PadSettings(
                skyRatio = prefs.getFloat(K_SKY_RATIO, Defaults.skyRatio),
                edgeDeadzoneDp = prefs.getFloat(K_DEADZONE, Defaults.edgeDeadzoneDp),
                keyGapDp = prefs.getFloat(K_KEY_GAP, Defaults.keyGapDp),
                slideAcrossKeys = prefs.getBoolean(K_SLIDE_ACROSS, Defaults.slideAcrossKeys),
                showStatusBar = prefs.getBoolean(K_SHOW_STATUS, Defaults.showStatusBar),
                hapticEnabled = prefs.getBoolean(K_HAPTIC_ENABLED, Defaults.hapticEnabled),
                hapticStrength = prefs.getInt(K_HAPTIC_STRENGTH, Defaults.hapticStrength),
                themeMode = prefs.getInt(K_THEME_MODE, Defaults.themeMode),
                hasCustomBackground = bgExists,
                bgOverlayOpacity = prefs.getFloat(K_BG_OVERLAY_OPACITY, Defaults.bgOverlayOpacity),
                bgOverlayTint = prefs.getInt(K_BG_OVERLAY_TINT, Defaults.bgOverlayTint),
                bgBlurRadius = prefs.getFloat(K_BG_BLUR_RADIUS, Defaults.bgBlurRadius),
                bgFillMode = prefs.getInt(K_BG_FILL_MODE, Defaults.bgFillMode),
                bgAlignMode = prefs.getInt(K_BG_ALIGN_MODE, Defaults.bgAlignMode)
            ).sanitized()
        }

        fun save(context: Context, settings: PadSettings) {
            val clean = settings.sanitized()
            context.getSharedPreferences(PREF_NAME, Context.MODE_PRIVATE)
                .edit()
                .putFloat(K_SKY_RATIO, clean.skyRatio)
                .putFloat(K_DEADZONE, clean.edgeDeadzoneDp)
                .putFloat(K_KEY_GAP, clean.keyGapDp)
                .putBoolean(K_SLIDE_ACROSS, clean.slideAcrossKeys)
                .putBoolean(K_SHOW_STATUS, clean.showStatusBar)
                .putBoolean(K_HAPTIC_ENABLED, clean.hapticEnabled)
                .putInt(K_HAPTIC_STRENGTH, clean.hapticStrength)
                .putInt(K_THEME_MODE, clean.themeMode)
                .putBoolean(K_HAS_CUSTOM_BG, clean.hasCustomBackground)
                .putFloat(K_BG_OVERLAY_OPACITY, clean.bgOverlayOpacity)
                .putInt(K_BG_OVERLAY_TINT, clean.bgOverlayTint)
                .putFloat(K_BG_BLUR_RADIUS, clean.bgBlurRadius)
                .putInt(K_BG_FILL_MODE, clean.bgFillMode)
                .putInt(K_BG_ALIGN_MODE, clean.bgAlignMode)
                .apply()
        }
    }
}
