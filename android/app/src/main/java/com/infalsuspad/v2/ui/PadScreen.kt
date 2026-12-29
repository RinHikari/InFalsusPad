package com.infalsuspad.v2.ui

import android.graphics.Paint
import android.graphics.Typeface
import android.os.Build
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInHorizontally
import androidx.compose.animation.slideOutHorizontally
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.WindowInsetsSides
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.displayCutout
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.only
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Settings
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.blur
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.BlendMode
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.nativeCanvas
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.PointerEventType
import androidx.compose.ui.input.pointer.changedToDownIgnoreConsumed
import androidx.compose.ui.input.pointer.changedToUpIgnoreConsumed
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.unit.toSize
import com.infalsuspad.v2.engine.TouchEngine
import com.infalsuspad.v2.haptics.PadHaptics
import com.infalsuspad.v2.model.PadSettings
import com.infalsuspad.v2.network.PadTcpServer
import com.infalsuspad.v2.ui.theme.ExpressiveMotion
import com.infalsuspad.v2.ui.theme.LocalArcadePalette
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlin.math.abs
import kotlin.math.roundToInt

private val TrackLabels = arrayOf("L-SIDE", "K1", "K2", "K3", "K4", "R-SIDE")

@Composable
fun PadScreen(
    server: PadTcpServer,
    engine: TouchEngine,
    haptics: PadHaptics,
    settings: PadSettings,
    onSettingsChanged: (PadSettings) -> Unit
) {
    val context = LocalContext.current
    val palette = LocalArcadePalette.current
    val colorScheme = MaterialTheme.colorScheme
    val haptic = LocalHapticFeedback.current
    val serverState by server.state.collectAsState()

    var drawerOpen by remember { mutableStateOf(false) }
    var closeCooldownActive by remember { mutableStateOf(false) }
    var bgReloadToken by remember { mutableIntStateOf(0) }
    var cachedBgBitmap by remember { mutableStateOf<ImageBitmap?>(null) }

    val density = LocalDensity.current
    val scope = rememberCoroutineScope()
    val topBarAreaHeightDp = 56.dp
    val topBarAreaHeightPx = with(density) { topBarAreaHeightDp.toPx() }
    val hiddenTopPadPx = with(density) { 10.dp.toPx() }

    val useHardwareBlur = Build.VERSION.SDK_INT >= Build.VERSION_CODES.S
    val swBlurKey = if (useHardwareBlur) 0 else settings.bgBlurRadius.roundToInt()

    // Single isolated background bitmap loader (reused by both backdrop & Side Sheet thumbnail)
    LaunchedEffect(settings.hasCustomBackground, bgReloadToken, swBlurKey) {
        if (!settings.hasCustomBackground) {
            cachedBgBitmap = null
            return@LaunchedEffect
        }
        if (!useHardwareBlur && swBlurKey > 0) {
            delay(80L)
        }
        cachedBgBitmap = BackgroundImageManager.loadImageBitmap(context, softwareBlurRadius = swBlurKey)
    }

    val photoPickerLauncher = rememberLauncherForActivityResult(
        contract = ActivityResultContracts.PickVisualMedia()
    ) { uri ->
        if (uri != null) {
            scope.launch {
                val ok = BackgroundImageManager.importFromUri(context, uri)
                if (ok) {
                    bgReloadToken++
                    onSettingsChanged(settings.copy(hasCustomBackground = true))
                }
            }
        }
    }

    // Sync topBarHeightPx whenever showStatusBar is toggled
    LaunchedEffect(settings.showStatusBar) {
        if (engine.canvasSize != Size.Zero) {
            val effTop = if (settings.showStatusBar) topBarAreaHeightPx else hiddenTopPadPx
            engine.updateLayout(engine.canvasSize, effTop, density.density)
        }
    }

    // Native VSync decay loop — runs ONLY while touches, trails, fading indicators, or retrigger flashes are active
    LaunchedEffect(engine.animationActive) {
        while (engine.animationActive) {
            withFrameNanos {
                engine.tickAnimation(System.nanoTime())
            }
        }
    }

    var cooldownJob by remember { mutableStateOf<Job?>(null) }
    var escPulseJob by remember { mutableStateOf<Job?>(null) }
    var rPulseJob by remember { mutableStateOf<Job?>(null) }

    fun openSettings() {
        if (drawerOpen) return
        engine.clearAllPointers()
        closeCooldownActive = true
        cooldownJob?.cancel()
        cooldownJob = scope.launch {
            delay(350L)
            closeCooldownActive = false
        }
        drawerOpen = true
    }

    fun closeSettings() {
        if (!drawerOpen || closeCooldownActive) return
        cooldownJob?.cancel()
        closeCooldownActive = false
        drawerOpen = false
    }

    fun pulseEsc() {
        if (drawerOpen) return
        escPulseJob?.cancel()
        engine.setFunctionKey(esc = true)
        escPulseJob = scope.launch {
            delay(70L)
            engine.setFunctionKey(esc = false)
        }
    }

    fun pulseR() {
        if (drawerOpen) return
        rPulseJob?.cancel()
        engine.setFunctionKey(r = true)
        rPulseJob = scope.launch {
            delay(70L)
            engine.setFunctionKey(r = false)
        }
    }

    fun applySettings(next: PadSettings) {
        val clean = next.sanitized()
        engine.updateSettings(clean)
        onSettingsChanged(clean)
    }

    // Native Android system Back gesture closes the M3 Side Sheet
    BackHandler(enabled = drawerOpen) {
        closeSettings()
    }

    BoxWithConstraints(
        modifier = Modifier
            .fillMaxSize()
            .background(palette.canvasBackground)
            .onSizeChanged { intSize ->
                val effTop = if (settings.showStatusBar) topBarAreaHeightPx else hiddenTopPadPx
                engine.updateLayout(intSize.toSize(), effTop, density.density)
            }
    ) {
        val sideSheetWidth = (maxWidth * 0.86f).coerceAtMost(384.dp).coerceAtLeast(312.dp)

        // 0. Isolated Static Custom Photo Background Layer (NEVER recomposes on touch ticks)
        if (settings.hasCustomBackground) {
            StaticCustomBackgroundLayer(
                bitmap = cachedBgBitmap,
                blurRadius = settings.bgBlurRadius,
                overlayOpacity = settings.bgOverlayOpacity,
                overlayTint = settings.bgOverlayTint,
                fillMode = settings.bgFillMode,
                alignMode = settings.bgAlignMode,
                isDarkTheme = palette.isDark
            )
        }

        // 1. Raw Multi-Touch Surface (Zero-lag pointerInput + awaitPointerEventScope, ZERO press animation latency)
        val tick = engine.renderTick
        Canvas(
            modifier = Modifier
                .fillMaxSize()
                .pointerInput(drawerOpen) {
                    if (drawerOpen) return@pointerInput
                    awaitPointerEventScope {
                        while (true) {
                            val event = awaitPointerEvent()
                            for (change in event.changes) {
                                val id = change.id.value
                                when {
                                    change.changedToDownIgnoreConsumed() -> {
                                        engine.handlePointerDown(id, change.position)
                                        change.consume()
                                    }
                                    change.changedToUpIgnoreConsumed() ||
                                        event.type == PointerEventType.Exit -> {
                                        engine.handlePointerUpOrCancel(id)
                                        change.consume()
                                    }
                                    change.pressed -> {
                                        engine.handlePointerMove(id, change.position)
                                        change.consume()
                                    }
                                }
                            }
                        }
                    }
                }
        ) {
            @Suppress("UNUSED_EXPRESSION")
            tick

            val nowNs = System.nanoTime()
            val skyRect = engine.skyTrackRect
            val splitY = engine.splitY
            val cardRadius = 24.dp.toPx()
            val cyan = palette.cyan
            val magenta = palette.magenta
            val hasPhoto = settings.hasCustomBackground

            if (!hasPhoto) {
                drawRect(color = palette.canvasBackground)
            }

            // --- SKY TRACK (Top 35% default, M3 24dp rounded surface) ---
            val idleAlpha = if (hasPhoto) 0.56f else 0.96f
            val skyBg = if (engine.isSliderActive) {
                Brush.verticalGradient(
                    listOf(
                        cyan.copy(alpha = if (palette.isDark) 0.24f else 0.18f),
                        palette.keyIdleSurface.copy(alpha = idleAlpha)
                    )
                )
            } else {
                Brush.verticalGradient(
                    listOf(
                        palette.keyIdleSurface.copy(alpha = idleAlpha),
                        palette.keyIdleSurface.copy(alpha = idleAlpha * 0.88f)
                    )
                )
            }
            drawRoundRect(
                brush = skyBg,
                topLeft = skyRect.topLeft,
                size = skyRect.size,
                cornerRadius = CornerRadius(cardRadius, cardRadius)
            )
            drawRoundRect(
                color = if (engine.isSliderActive) cyan else colorScheme.outline.copy(alpha = if (palette.isDark) 0.65f else 0.45f),
                topLeft = skyRect.topLeft,
                size = skyRect.size,
                cornerRadius = CornerRadius(cardRadius, cardRadius),
                style = Stroke(width = if (engine.isSliderActive) 2.2.dp.toPx() else 1.2.dp.toPx())
            )

            // Ruler ticks & center reference lines
            val tickCount = 24
            val step = skyRect.width / tickCount
            val tickMajorColor = colorScheme.onSurface.copy(alpha = if (palette.isDark) 0.34f else 0.30f)
            val tickMinorColor = colorScheme.onSurface.copy(alpha = if (palette.isDark) 0.16f else 0.14f)
            for (i in 1 until tickCount) {
                val x = skyRect.left + i * step
                val major = i % 4 == 0
                val len = if (major) 12.dp.toPx() else 6.dp.toPx()
                val c = if (major) tickMajorColor else tickMinorColor
                drawLine(c, Offset(x, skyRect.top + 4f), Offset(x, skyRect.top + 4f + len), strokeWidth = 1.2.dp.toPx())
                drawLine(c, Offset(x, skyRect.bottom - 4f), Offset(x, skyRect.bottom - 4f - len), strokeWidth = 1.2.dp.toPx())
            }

            // Horizontal center rail line (midY) + vertical center reference line
            val midY = skyRect.center.y
            val edgePadPx = 14.dp.toPx().coerceAtMost(skyRect.width * 0.45f)
            val minRenderX = skyRect.left + edgePadPx
            val maxRenderX = (skyRect.right - edgePadPx).coerceAtLeast(minRenderX)

            drawLine(
                color = cyan.copy(alpha = if (engine.isSliderActive) 0.36f else 0.20f),
                start = Offset(minRenderX, midY),
                end = Offset(maxRenderX, midY),
                strokeWidth = 1.2.dp.toPx()
            )
            drawLine(
                color = cyan.copy(alpha = 0.42f),
                start = Offset(skyRect.center.x, skyRect.top + 8.dp.toPx()),
                end = Offset(skyRect.center.x, skyRect.bottom - 8.dp.toPx()),
                strokeWidth = 1.4.dp.toPx()
            )

            // Theme-adaptive 1D horizontal beam glow palette
            val outerGlowColor = if (palette.isDark) Color(0xFF00F0FF) else Color(0xFF007A94)
            val innerCoreColor = if (palette.isDark) Color(0xFFDBFCFF) else Color(0xFF00D6F5)
            val glowBlend = if (palette.isDark) BlendMode.Plus else BlendMode.SrcOver
            val trailLifeNs = TouchEngine.TRAIL_LIFETIME_NS.toFloat()
            val fadeLifeNs = TouchEngine.INDICATOR_FADE_LIFETIME_NS.toFloat()

            // Per-finger independent 1D horizontal glowing beams (locked strictly to midY)
            for (points in engine.sliderTrails) {
                if (points.size < 2) continue
                for (i in 1 until points.size) {
                    val p0 = points[i - 1]
                    val p1 = points[i]
                    val ageNs = nowNs - p1.timestampNs
                    if (ageNs < 0L || ageNs > TouchEngine.TRAIL_LIFETIME_NS) continue

                    val x0 = p0.x.coerceIn(minRenderX, maxRenderX)
                    val x1 = p1.x.coerceIn(minRenderX, maxRenderX)
                    if (abs(x1 - x0) < 0.5f) continue

                    val life = (1f - ageNs / trailLifeNs).coerceIn(0f, 1f)
                    val alphaCurve = life * life

                    drawLine(
                        color = outerGlowColor.copy(alpha = alphaCurve * (if (palette.isDark) 0.42f else 0.34f)),
                        start = Offset(x0, midY),
                        end = Offset(x1, midY),
                        strokeWidth = (2f + 12f * life).dp.toPx(),
                        cap = StrokeCap.Round,
                        blendMode = glowBlend
                    )
                    drawLine(
                        color = innerCoreColor.copy(alpha = alphaCurve * (if (palette.isDark) 0.95f else 0.92f)),
                        start = Offset(x0, midY),
                        end = Offset(x1, midY),
                        strokeWidth = (0.5f + 3.5f * life).dp.toPx(),
                        cap = StrokeCap.Round,
                        blendMode = glowBlend
                    )
                }
            }

            // Fading touch indicators on finger lift (~120ms smooth shrink-fade)
            for (fading in engine.fadingIndicators) {
                val ageNs = nowNs - fading.liftTimestampNs
                if (ageNs < 0L || ageNs > TouchEngine.INDICATOR_FADE_LIFETIME_NS) continue
                val progress = (1f - ageNs / fadeLifeNs).coerceIn(0f, 1f)
                val vx = fading.x.coerceIn(minRenderX, maxRenderX)
                drawSkyTouchIndicator(
                    x = vx,
                    midY = midY,
                    trackHeight = skyRect.height,
                    scale = 0.35f + 0.65f * progress,
                    alpha = progress * progress,
                    outerColor = outerGlowColor,
                    coreColor = innerCoreColor,
                    isDark = palette.isDark,
                    blendMode = glowBlend
                )
            }

            // Active touch indicators locked to (renderX, midY)
            for (finger in engine.activeSliders) {
                val vx = finger.x.coerceIn(minRenderX, maxRenderX)
                drawSkyTouchIndicator(
                    x = vx,
                    midY = midY,
                    trackHeight = skyRect.height,
                    scale = 1f,
                    alpha = 1f,
                    outerColor = outerGlowColor,
                    coreColor = innerCoreColor,
                    isDark = palette.isDark,
                    blendMode = glowBlend
                )
            }

            // Divider laser line
            drawLine(
                brush = Brush.horizontalGradient(
                    listOf(Color.Transparent, cyan.copy(alpha = 0.75f), magenta.copy(alpha = 0.75f), Color.Transparent)
                ),
                start = Offset(skyRect.left, splitY),
                end = Offset(skyRect.right, splitY),
                strokeWidth = 1.5.dp.toPx()
            )

            // --- 6K GROUND KEYS (0ms instantaneous visual response) ---
            val labelPaint = Paint().apply {
                isAntiAlias = true
                textAlign = Paint.Align.CENTER
                typeface = Typeface.create(Typeface.DEFAULT, Typeface.BOLD)
            }

            for (i in 0 until 6) {
                val rect = engine.getKeyRect(i)
                val isOuter = i == 0 || i == 5
                val accent = if (isOuter) magenta else cyan
                val active = engine.isTrackPressed(i)
                val retriggerGlow = engine.retriggerGlowIntensity(i, nowNs)
                val fingerCount = engine.trackPointerCount(i)

                val inset = if (active) 2.dp.toPx() else 0f
                val drawRect = Rect(
                    rect.left + inset,
                    rect.top + inset,
                    rect.right - inset,
                    rect.bottom - inset
                )

                if (active) {
                    drawRoundRect(
                        brush = Brush.verticalGradient(
                            colors = listOf(
                                accent.copy(alpha = if (palette.isDark) 0.52f else 0.36f),
                                accent.copy(alpha = if (palette.isDark) 0.18f else 0.12f)
                            ),
                            startY = drawRect.top,
                            endY = drawRect.bottom
                        ),
                        topLeft = drawRect.topLeft,
                        size = drawRect.size,
                        cornerRadius = CornerRadius(cardRadius, cardRadius)
                    )
                } else {
                    drawRoundRect(
                        color = palette.keyIdleSurface.copy(alpha = if (hasPhoto) 0.54f else 0.96f),
                        topLeft = drawRect.topLeft,
                        size = drawRect.size,
                        cornerRadius = CornerRadius(cardRadius, cardRadius)
                    )
                }

                if (retriggerGlow > 0f) {
                    drawRoundRect(
                        color = Color.White.copy(alpha = retriggerGlow * 0.35f),
                        topLeft = drawRect.topLeft,
                        size = drawRect.size,
                        cornerRadius = CornerRadius(cardRadius, cardRadius)
                    )
                }

                // Top accent bar
                drawRoundRect(
                    color = if (active) accent else accent.copy(alpha = 0.42f),
                    topLeft = Offset(drawRect.left + 12.dp.toPx(), drawRect.top + 8.dp.toPx()),
                    size = Size((drawRect.width - 24.dp.toPx()).coerceAtLeast(8f), if (active) 5.dp.toPx() else 3.dp.toPx()),
                    cornerRadius = CornerRadius(4.dp.toPx(), 4.dp.toPx())
                )

                drawRoundRect(
                    color = if (active) accent else accent.copy(alpha = if (palette.isDark) 0.42f else 0.35f),
                    topLeft = drawRect.topLeft,
                    size = drawRect.size,
                    cornerRadius = CornerRadius(cardRadius, cardRadius),
                    style = Stroke(width = if (active) 2.5.dp.toPx() else 1.2.dp.toPx())
                )

                labelPaint.textSize = if (drawRect.width < 90.dp.toPx()) 13.sp.toPx() else 15.sp.toPx()
                val textColor = if (active) {
                    if (palette.isDark) android.graphics.Color.WHITE else android.graphics.Color.rgb(16, 22, 34)
                } else {
                    android.graphics.Color.argb(
                        215,
                        (accent.red * 255).toInt(),
                        (accent.green * 255).toInt(),
                        (accent.blue * 255).toInt()
                    )
                }
                labelPaint.color = textColor
                drawContext.canvas.nativeCanvas.drawText(
                    TrackLabels[i],
                    drawRect.center.x,
                    drawRect.bottom - 18.dp.toPx(),
                    labelPaint
                )

                if (fingerCount > 1) {
                    labelPaint.textSize = 12.sp.toPx()
                    labelPaint.color = if (palette.isDark) android.graphics.Color.WHITE else android.graphics.Color.BLACK
                    drawContext.canvas.nativeCanvas.drawText(
                        "×$fingerCount",
                        drawRect.center.x,
                        drawRect.top + 28.dp.toPx(),
                        labelPaint
                    )
                }
            }

            // Deadzone dashed guide preview strictly below top status bar area while Side Sheet is open
            if (drawerOpen) {
                val p = engine.playableRect
                val shade = magenta.copy(alpha = 0.18f)
                val fieldTop = p.top
                val fieldHeight = (size.height - fieldTop).coerceAtLeast(0f)
                drawRect(shade, Offset(0f, fieldTop), Size(p.left, fieldHeight))
                drawRect(shade, Offset(p.right, fieldTop), Size((size.width - p.right).coerceAtLeast(0f), fieldHeight))
                drawRect(shade, Offset(p.left, p.bottom), Size(p.width, (size.height - p.bottom).coerceAtLeast(0f)))
                drawRect(
                    color = magenta.copy(alpha = 0.88f),
                    topLeft = p.topLeft,
                    size = p.size,
                    style = Stroke(
                        width = 1.6.dp.toPx(),
                        pathEffect = PathEffect.dashPathEffect(floatArrayOf(14f, 10f), 0f)
                    )
                )
            }
        }

        // 2. Material 3 Expressive Floating Top Control Bar (cutout-safe & gesture-safe)
        if (settings.showStatusBar) {
            Row(
                modifier = Modifier
                    .align(Alignment.TopCenter)
                    .fillMaxWidth()
                    .windowInsetsPadding(WindowInsets.displayCutout.only(WindowInsetsSides.Horizontal))
                    .padding(start = 16.dp, end = 20.dp, top = 8.dp)
                    .height(44.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.SpaceBetween
            ) {
                // Left M3 Status Assist Container
                ConnectionStatusPill(
                    isConnected = serverState.isConnected,
                    isListening = serverState.isListening,
                    rttMs = serverState.rttMs,
                    localIps = serverState.localIps,
                    hasPhoto = settings.hasCustomBackground,
                    modifier = Modifier.weight(1f, fill = false)
                )

                Spacer(Modifier.width(12.dp))

                // Right M3 Expressive Floating Toolbar with Connected Button Group (ESC | R | 设置)
                ExpressiveFloatingToolbar(
                    drawerOpen = drawerOpen,
                    hasPhoto = settings.hasCustomBackground,
                    onEscClick = {
                        haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                        pulseEsc()
                    },
                    onRClick = {
                        haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                        pulseR()
                    },
                    onOpenSettings = {
                        haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                        openSettings()
                    }
                )
            }
        } else {
            Box(
                modifier = Modifier
                    .align(Alignment.TopEnd)
                    .windowInsetsPadding(WindowInsets.displayCutout.only(WindowInsetsSides.End))
                    .padding(top = 10.dp, end = 22.dp)
            ) {
                FilledTonalButton(
                    onClick = {
                        haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                        openSettings()
                    },
                    enabled = !drawerOpen,
                    shape = CircleShape
                ) {
                    Icon(
                        imageVector = Icons.Rounded.Settings,
                        contentDescription = "设置",
                        modifier = Modifier.size(18.dp)
                    )
                    Spacer(Modifier.width(6.dp))
                    Text("设置", style = MaterialTheme.typography.labelLarge)
                }
            }
        }

        // 3. Soft M3 Scrim (Animated with Expressive EffectsSpring; leaves left 6K keys clearly previewable)
        AnimatedVisibility(
            visible = drawerOpen,
            enter = fadeIn(animationSpec = ExpressiveMotion.EffectsFloat),
            exit = fadeOut(animationSpec = ExpressiveMotion.EffectsFloat),
            modifier = Modifier.fillMaxSize()
        ) {
            Box(
                modifier = Modifier
                    .fillMaxSize()
                    .background(colorScheme.scrim.copy(alpha = 0.28f))
                    .pointerInput(closeCooldownActive) {
                        awaitPointerEventScope {
                            var downId: Long? = null
                            while (true) {
                                val event = awaitPointerEvent()
                                for (change in event.changes) {
                                    when {
                                        change.changedToDownIgnoreConsumed() -> {
                                            if (!closeCooldownActive) downId = change.id.value
                                            change.consume()
                                        }
                                        change.changedToUpIgnoreConsumed() -> {
                                            if (change.id.value == downId && !closeCooldownActive) {
                                                downId = null
                                                closeSettings()
                                            }
                                            change.consume()
                                        }
                                    }
                                }
                            }
                        }
                    }
            )
        }

        // 4. Docked Right Google Material 3 Side Sheet (Symmetric M3 Expressive SpatialSpring enter/exit)
        AnimatedVisibility(
            visible = drawerOpen,
            enter = slideInHorizontally(animationSpec = ExpressiveMotion.SpatialIntOffset) { it },
            exit = slideOutHorizontally(animationSpec = ExpressiveMotion.SpatialIntOffset) { it },
            modifier = Modifier.align(Alignment.CenterEnd)
        ) {
            SettingsSideSheet(
                settings = settings,
                previewBitmap = cachedBgBitmap,
                sheetWidth = sideSheetWidth,
                canClose = !closeCooldownActive,
                onChanged = ::applySettings,
                onPickPhoto = {
                    photoPickerLauncher.launch(
                        PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly)
                    )
                },
                onResetBgParams = { applySettings(settings.resetBackgroundParams()) },
                onClearPhoto = {
                    BackgroundImageManager.clear(context)
                    bgReloadToken++
                    applySettings(settings.copy(hasCustomBackground = false))
                },
                onPreviewHaptic = { level -> haptics.triggerKey(level) },
                onResetLayout = { applySettings(settings.resetLayoutParams()) },
                onClose = ::closeSettings
            )
        }
    }
}

@Composable
private fun ConnectionStatusPill(
    isConnected: Boolean,
    isListening: Boolean,
    rttMs: Int,
    localIps: String,
    hasPhoto: Boolean,
    modifier: Modifier = Modifier
) {
    val colorScheme = MaterialTheme.colorScheme
    val dotColor = when {
        isConnected -> Color(0xFF2E9E5B)
        isListening -> Color(0xFFE6A100)
        else -> colorScheme.error
    }
    val statusText = when {
        isConnected -> {
            val rttStr = when {
                rttMs < 0 -> "-- ms"
                rttMs == 0 -> "<1ms"
                else -> "${rttMs}ms"
            }
            "已连接 · $rttStr"
        }
        isListening -> "等待 PC 连接 (:23333)"
        else -> "服务未就绪"
    }

    Surface(
        shape = CircleShape,
        color = colorScheme.surfaceContainerHigh.copy(alpha = if (hasPhoto) 0.90f else 0.96f),
        tonalElevation = 2.dp,
        shadowElevation = 2.dp,
        modifier = modifier.height(40.dp)
    ) {
        Row(
            modifier = Modifier.padding(horizontal = 14.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            Box(
                modifier = Modifier
                    .size(8.dp)
                    .clip(CircleShape)
                    .background(dotColor)
            )
            Spacer(Modifier.width(8.dp))
            Text(
                text = statusText,
                style = MaterialTheme.typography.labelLarge,
                fontWeight = FontWeight.SemiBold,
                color = colorScheme.onSurface,
                maxLines = 1
            )
            Spacer(Modifier.width(8.dp))
            Box(
                modifier = Modifier
                    .width(1.dp)
                    .height(14.dp)
                    .background(colorScheme.outlineVariant)
            )
            Spacer(Modifier.width(8.dp))
            Text(
                text = localIps,
                style = MaterialTheme.typography.labelMedium,
                color = colorScheme.onSurfaceVariant,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis
            )
        }
    }
}

/**
 * Material 3 Expressive Floating Toolbar hosting a Connected Button Group (`ESC` | `R` | `设置`):
 * - Uses native M3 tonal color roles, native Ripple, and Expressive FastSpatial corner-morph on press.
 * - `ESC` / `R` fire clean non-blocking 70ms pulses (zero stuck keys / zero residual highlight).
 * - `设置` is single-tap open-only.
 */
@Composable
private fun ExpressiveFloatingToolbar(
    drawerOpen: Boolean,
    hasPhoto: Boolean,
    onEscClick: () -> Unit,
    onRClick: () -> Unit,
    onOpenSettings: () -> Unit
) {
    val colorScheme = MaterialTheme.colorScheme

    Surface(
        shape = CircleShape,
        color = colorScheme.surfaceContainerHigh.copy(alpha = if (hasPhoto) 0.90f else 0.96f),
        tonalElevation = 3.dp,
        shadowElevation = 3.dp,
        modifier = Modifier.height(44.dp)
    ) {
        Row(
            modifier = Modifier.padding(4.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(3.dp)
        ) {
            ConnectedToolbarSegment(
                enabled = !drawerOpen,
                position = ToolbarSegmentPosition.START,
                idleContainer = colorScheme.surfaceContainerLowest,
                pressedContainer = colorScheme.errorContainer,
                idleContent = colorScheme.onSurface,
                pressedContent = colorScheme.onErrorContainer,
                onClick = onEscClick,
                minWidth = 52.dp
            ) {
                Text(
                    text = "ESC",
                    style = MaterialTheme.typography.labelLarge,
                    fontWeight = FontWeight.Bold,
                    maxLines = 1
                )
            }

            ConnectedToolbarSegment(
                enabled = !drawerOpen,
                position = ToolbarSegmentPosition.MIDDLE,
                idleContainer = colorScheme.surfaceContainerLowest,
                pressedContainer = colorScheme.tertiaryContainer,
                idleContent = colorScheme.onSurface,
                pressedContent = colorScheme.onTertiaryContainer,
                onClick = onRClick,
                minWidth = 44.dp
            ) {
                Text(
                    text = "R",
                    style = MaterialTheme.typography.labelLarge,
                    fontWeight = FontWeight.Bold,
                    maxLines = 1
                )
            }

            ConnectedToolbarSegment(
                enabled = !drawerOpen,
                position = ToolbarSegmentPosition.END,
                idleContainer = colorScheme.primaryContainer,
                pressedContainer = colorScheme.primary,
                idleContent = colorScheme.onPrimaryContainer,
                pressedContent = colorScheme.onPrimary,
                onClick = onOpenSettings,
                minWidth = 78.dp
            ) {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(5.dp)
                ) {
                    Icon(
                        imageVector = Icons.Rounded.Settings,
                        contentDescription = "设置",
                        modifier = Modifier.size(16.dp)
                    )
                    Text(
                        text = "设置",
                        style = MaterialTheme.typography.labelLarge,
                        fontWeight = FontWeight.SemiBold,
                        maxLines = 1,
                        softWrap = false
                    )
                }
            }
        }
    }
}

private enum class ToolbarSegmentPosition { START, MIDDLE, END }

@Composable
private fun ConnectedToolbarSegment(
    enabled: Boolean,
    position: ToolbarSegmentPosition,
    idleContainer: Color,
    pressedContainer: Color,
    idleContent: Color,
    pressedContent: Color,
    minWidth: androidx.compose.ui.unit.Dp,
    onClick: () -> Unit,
    content: @Composable () -> Unit
) {
    val interactionSource = remember { MutableInteractionSource() }
    val isPressed by interactionSource.collectIsPressedAsState()

    val innerCorner by animateDpAsState(
        targetValue = if (isPressed) 14.dp else 6.dp,
        animationSpec = ExpressiveMotion.FastSpatialDp,
        label = "toolbarInnerCorner"
    )
    val pressScale by animateFloatAsState(
        targetValue = if (isPressed) 0.96f else 1.0f,
        animationSpec = ExpressiveMotion.FastSpatialFloat,
        label = "toolbarPressScale"
    )

    val shape = when (position) {
        ToolbarSegmentPosition.START -> RoundedCornerShape(
            topStart = 18.dp,
            bottomStart = 18.dp,
            topEnd = innerCorner,
            bottomEnd = innerCorner
        )
        ToolbarSegmentPosition.MIDDLE -> RoundedCornerShape(innerCorner)
        ToolbarSegmentPosition.END -> RoundedCornerShape(
            topStart = innerCorner,
            bottomStart = innerCorner,
            topEnd = 18.dp,
            bottomEnd = 18.dp
        )
    }

    Surface(
        onClick = onClick,
        enabled = enabled,
        shape = shape,
        color = if (isPressed) pressedContainer else idleContainer,
        contentColor = if (isPressed) pressedContent else idleContent,
        interactionSource = interactionSource,
        modifier = Modifier
            .height(36.dp)
            .defaultMinSize(minWidth = minWidth)
            .graphicsLayer {
                scaleX = pressScale
                scaleY = pressScale
            }
    ) {
        Box(
            contentAlignment = Alignment.Center,
            modifier = Modifier.padding(horizontal = 12.dp)
        ) {
            content()
        }
    }
}

@Composable
private fun StaticCustomBackgroundLayer(
    bitmap: ImageBitmap?,
    blurRadius: Float,
    overlayOpacity: Float,
    overlayTint: Int,
    fillMode: Int,
    alignMode: Int,
    isDarkTheme: Boolean
) {
    val useHardwareBlur = Build.VERSION.SDK_INT >= Build.VERSION_CODES.S

    val contentScale = when (fillMode) {
        1 -> ContentScale.Fit
        2 -> ContentScale.FillBounds
        else -> ContentScale.Crop
    }
    val alignment = when (alignMode) {
        0 -> Alignment.TopCenter
        2 -> Alignment.BottomCenter
        else -> Alignment.Center
    }
    val useLightOverlay = when (overlayTint) {
        1 -> false
        2 -> true
        else -> !isDarkTheme
    }
    val targetOverlayColor = if (useLightOverlay) {
        Color(0xFFF6F8FC).copy(alpha = overlayOpacity.coerceIn(0f, 1f))
    } else {
        Color(0xFF07090E).copy(alpha = overlayOpacity.coerceIn(0f, 1f))
    }
    val overlayColor by animateColorAsState(
        targetValue = targetOverlayColor,
        animationSpec = tween(durationMillis = 260, easing = FastOutSlowInEasing),
        label = "bgOverlayTint"
    )

    Box(modifier = Modifier.fillMaxSize()) {
        if (bitmap != null) {
            val imgModifier = if (useHardwareBlur && blurRadius > 0f) {
                Modifier.fillMaxSize().blur(blurRadius.dp)
            } else {
                Modifier.fillMaxSize()
            }
            Image(
                bitmap = bitmap,
                contentDescription = null,
                contentScale = contentScale,
                alignment = alignment,
                modifier = imgModifier
            )
        }
        if (overlayOpacity > 0f) {
            Box(
                modifier = Modifier
                    .fillMaxSize()
                    .background(overlayColor)
            )
        }
    }
}

private fun DrawScope.drawSkyTouchIndicator(
    x: Float,
    midY: Float,
    trackHeight: Float,
    scale: Float,
    alpha: Float,
    outerColor: Color,
    coreColor: Color,
    isDark: Boolean,
    blendMode: BlendMode
) {
    val center = Offset(x, midY)

    // Short vertical needle (~40% track height) fading smoothly at both ends
    val halfNeedle = (trackHeight * 0.20f).coerceAtLeast(14.dp.toPx()) * scale
    val needleTop = midY - halfNeedle
    val needleBottom = midY + halfNeedle
    drawLine(
        brush = Brush.verticalGradient(
            colors = listOf(
                Color.Transparent,
                outerColor.copy(alpha = 0.92f * alpha),
                coreColor.copy(alpha = 0.95f * alpha),
                outerColor.copy(alpha = 0.92f * alpha),
                Color.Transparent
            ),
            startY = needleTop,
            endY = needleBottom
        ),
        start = Offset(x, needleTop),
        end = Offset(x, needleBottom),
        strokeWidth = (2.2f * scale).dp.toPx(),
        cap = StrokeCap.Round,
        blendMode = blendMode
    )

    // Ambient radial halo
    val haloRadius = (34f * scale).dp.toPx().coerceAtLeast(1f)
    drawCircle(
        brush = Brush.radialGradient(
            colors = listOf(
                outerColor.copy(alpha = (if (isDark) 0.65f else 0.45f) * alpha),
                outerColor.copy(alpha = (if (isDark) 0.18f else 0.12f) * alpha),
                Color.Transparent
            ),
            center = center,
            radius = haloRadius
        ),
        radius = haloRadius,
        center = center,
        blendMode = blendMode
    )

    // Outer ring
    drawCircle(
        color = outerColor.copy(alpha = 0.92f * alpha),
        radius = (17f * scale).dp.toPx(),
        center = center,
        style = Stroke(width = (2.0f * scale).dp.toPx()),
        blendMode = blendMode
    )

    // Inner crisp ring
    drawCircle(
        color = coreColor.copy(alpha = 0.95f * alpha),
        radius = (10.5f * scale).dp.toPx(),
        center = center,
        style = Stroke(width = (1.6f * scale).dp.toPx()),
        blendMode = blendMode
    )

    // Bright center core dot
    drawCircle(
        color = coreColor.copy(alpha = alpha),
        radius = (4.8f * scale).dp.toPx(),
        center = center,
        blendMode = blendMode
    )
}
