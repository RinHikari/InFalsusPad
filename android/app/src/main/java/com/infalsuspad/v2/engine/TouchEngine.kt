package com.infalsuspad.v2.engine

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.Size
import com.infalsuspad.v2.haptics.PadHaptics
import com.infalsuspad.v2.model.PadSettings
import com.infalsuspad.v2.network.PadTcpServer

enum class PointerRole { SLIDER, KEY }

/** Pure 1D horizontal trail sample (x + timestamp only; ignores Y jitter). */
data class SliderTrailPoint(
    val x: Float,
    val timestampNs: Long
)

data class ActiveSliderFinger(
    val pointerId: Long,
    var x: Float
)

data class FadingSliderIndicator(
    val x: Float,
    val liftTimestampNs: Long
)

/**
 * Raw multi-touch state machine for InFalsusPad v2.027 (Android):
 * - Permanent PointerId ownership lock on PointerDown (SLIDER vs KEY)
 * - Unclamped boundary overflow tracking for SLIDER fingers
 * - Seamless multi-finger slider relay with zero coordinate jump
 * - Per-PointerId independent 1D horizontal trail queues + 120ms lift shrink-fade indicators
 * - 6K per-key reference counting Set + instant retrigger pulse
 */
class TouchEngine(
    private val server: PadTcpServer,
    private val haptics: PadHaptics,
    initialSettings: PadSettings
) {
    companion object {
        const val TRAIL_LIFETIME_NS = 240_000_000L // 240ms horizontal beam decay
        const val INDICATOR_FADE_LIFETIME_NS = 120_000_000L // 120ms lift shrink-fade
        private const val MAX_TRAIL_POINTS_PER_FINGER = 48
    }

    var settings: PadSettings = initialSettings
        private set

    var density: Float = 1f
    var canvasSize: Size = Size.Zero
        private set
    var topBarHeightPx: Float = 0f
        private set

    // Bumped on visual state mutations so Compose Canvas redraws smoothly
    var renderTick by mutableLongStateOf(0L)
        private set

    // Drives VSync animation loop only while touches, trails, fading indicators, or retrigger flashes exist
    var animationActive by mutableStateOf(false)
        private set

    private val pointerRoles = HashMap<Long, PointerRole>()
    private val sliderFingers = LinkedHashMap<Long, ActiveSliderFinger>()
    private val sliderTrailsMap = LinkedHashMap<Long, ArrayDeque<SliderTrailPoint>>()
    private val fadingIndicatorsList = ArrayList<FadingSliderIndicator>()
    private val keyFingerTrack = HashMap<Long, Int>()
    private val trackPointers = Array(6) { HashSet<Long>() }
    private val retriggerFlashNs = LongArray(6)

    private var escPressed = false
    private var rPressed = false

    val isSliderActive: Boolean get() = sliderFingers.isNotEmpty()
    val activeSliders: Collection<ActiveSliderFinger> get() = sliderFingers.values
    val sliderTrails: Collection<ArrayDeque<SliderTrailPoint>> get() = sliderTrailsMap.values
    val fadingIndicators: List<FadingSliderIndicator> get() = fadingIndicatorsList

    fun isTrackPressed(index: Int): Boolean = trackPointers[index].isNotEmpty()
    fun trackPointerCount(index: Int): Int = trackPointers[index].size

    fun retriggerGlowIntensity(index: Int, nowNs: Long): Float {
        val last = retriggerFlashNs[index]
        if (last == 0L) return 0f
        val elapsedMs = (nowNs - last) / 1_000_000f
        if (elapsedMs < 0f || elapsedMs > 140f) return 0f
        return (1f - elapsedMs / 140f).coerceIn(0f, 1f)
    }

    fun hasActiveAnimations(nowNs: Long): Boolean {
        pruneAnimations(nowNs)
        if (sliderFingers.isNotEmpty() || sliderTrailsMap.isNotEmpty() || fadingIndicatorsList.isNotEmpty()) {
            return true
        }
        for (i in 0 until 6) {
            val last = retriggerFlashNs[i]
            if (last != 0L && (nowNs - last) < 150_000_000L) return true
        }
        return false
    }

    fun tickAnimation(nowNs: Long = System.nanoTime()) {
        val stillActive = hasActiveAnimations(nowNs)
        if (!stillActive) {
            animationActive = false
        }
        bumpRender()
    }

    fun updateSettings(next: PadSettings) {
        settings = next
        bumpRender()
    }

    fun updateLayout(size: Size, topBarPx: Float, screenDensity: Float) {
        canvasSize = size
        topBarHeightPx = topBarPx
        density = screenDensity
    }

    val playableRect: Rect
        get() {
            val dzPx = settings.edgeDeadzoneDp * density
            val top = topBarHeightPx + dzPx * 0.35f
            val left = dzPx
            val right = (canvasSize.width - dzPx).coerceAtLeast(left + 60f)
            val bottom = (canvasSize.height - dzPx * 0.5f).coerceAtLeast(top + 60f)
            return Rect(left, top, right, bottom)
        }

    val splitY: Float
        get() {
            val r = playableRect
            return r.top + r.height * settings.skyRatio
        }

    val skyTrackRect: Rect
        get() {
            val r = playableRect
            val gap = 4f * density
            return Rect(r.left, r.top, r.right, (splitY - gap).coerceAtLeast(r.top + 20f))
        }

    fun getKeyRect(index: Int): Rect {
        val r = playableRect
        val gapPx = settings.keyGapDp * density
        val top = splitY + 4f * density
        val bottom = r.bottom
        val totalGaps = gapPx * 5f
        val keyWidth = ((r.width - totalGaps) / 6f).coerceAtLeast(10f)
        val left = r.left + index * (keyWidth + gapPx)
        return Rect(left, top, left + keyWidth, bottom)
    }

    private fun hitTestKeyIndex(x: Float): Int {
        val r = playableRect
        if (x < r.left || x > r.right) return -1
        val relX = x - r.left
        val idx = (relX / (r.width / 6f)).toInt()
        return idx.coerceIn(0, 5)
    }

    private fun computeKeyMask(): Int {
        var mask = 0
        for (i in 0 until 6) {
            if (trackPointers[i].isNotEmpty()) {
                mask = mask or (1 shl i)
            }
        }
        if (escPressed) mask = mask or (1 shl 6)
        if (rPressed) mask = mask or (1 shl 7)
        return mask
    }

    fun setFunctionKey(esc: Boolean? = null, r: Boolean? = null) {
        var changed = false
        var pressedDown = false
        if (esc != null && esc != escPressed) {
            escPressed = esc
            changed = true
            if (esc) pressedDown = true
        }
        if (r != null && r != rPressed) {
            rPressed = r
            changed = true
            if (r) pressedDown = true
        }
        if (changed) {
            server.sendStateFrame(
                keyMask = computeKeyMask(),
                retriggerMask = 0,
                sliderActive = sliderFingers.isNotEmpty(),
                deltaX = 0f
            )
            if (pressedDown && settings.hapticEnabled) {
                haptics.triggerKey(1)
            }
            bumpRender()
        }
    }

    fun handlePointerDown(pointerId: Long, pos: Offset) {
        if (canvasSize.width <= 0f || canvasSize.height <= 0f) return
        val rect = playableRect
        if (pos.x < rect.left || pos.x > rect.right || pos.y < rect.top || pos.y > rect.bottom) {
            return
        }

        if (pos.y < splitY) {
            pointerRoles[pointerId] = PointerRole.SLIDER
            sliderFingers[pointerId] = ActiveSliderFinger(pointerId, pos.x)

            // Send 8-byte TCP frame immediately before mutating trail structures
            server.sendStateFrame(
                keyMask = computeKeyMask(),
                retriggerMask = 0,
                sliderActive = true,
                deltaX = 0f
            )

            appendTrail(pointerId, pos.x)
            animationActive = true
            bumpRender()
        } else {
            val trackIdx = hitTestKeyIndex(pos.x)
            if (trackIdx < 0) return

            pointerRoles[pointerId] = PointerRole.KEY
            keyFingerTrack[pointerId] = trackIdx

            var retriggerMask = 0
            if (trackPointers[trackIdx].isNotEmpty()) {
                retriggerMask = retriggerMask or (1 shl trackIdx)
                retriggerFlashNs[trackIdx] = System.nanoTime()
                animationActive = true
            }
            trackPointers[trackIdx].add(pointerId)

            server.sendStateFrame(
                keyMask = computeKeyMask(),
                retriggerMask = retriggerMask,
                sliderActive = sliderFingers.isNotEmpty(),
                deltaX = 0f
            )
            if (settings.hapticEnabled) {
                haptics.triggerKey(settings.hapticStrength)
            }
            bumpRender()
        }
    }

    fun handlePointerMove(pointerId: Long, pos: Offset) {
        val role = pointerRoles[pointerId] ?: return

        if (role == PointerRole.SLIDER) {
            val finger = sliderFingers[pointerId] ?: return
            val dx = pos.x - finger.x
            finger.x = pos.x

            // Keep unclamped overflow deltaX transmission untouched
            val width = playableRect.width.takeIf { it > 1f } ?: canvasSize.width
            val normalizedDelta = (dx / width) * 1000f
            if (normalizedDelta != 0f) {
                server.sendStateFrame(
                    keyMask = computeKeyMask(),
                    retriggerMask = 0,
                    sliderActive = true,
                    deltaX = normalizedDelta
                )
            }

            appendTrail(pointerId, pos.x)
            animationActive = true
            bumpRender()
            return
        }

        if (!settings.slideAcrossKeys) return
        val oldTrack = keyFingerTrack[pointerId] ?: return
        val newTrack = hitTestKeyIndex(pos.x)
        if (newTrack == oldTrack) return

        trackPointers[oldTrack].remove(pointerId)
        var retriggerMask = 0
        if (newTrack >= 0) {
            if (trackPointers[newTrack].isNotEmpty()) {
                retriggerMask = retriggerMask or (1 shl newTrack)
                retriggerFlashNs[newTrack] = System.nanoTime()
                animationActive = true
            }
            trackPointers[newTrack].add(pointerId)
            keyFingerTrack[pointerId] = newTrack
        } else {
            keyFingerTrack.remove(pointerId)
        }

        server.sendStateFrame(
            keyMask = computeKeyMask(),
            retriggerMask = retriggerMask,
            sliderActive = sliderFingers.isNotEmpty(),
            deltaX = 0f
        )
        if (newTrack >= 0 && settings.hapticEnabled) {
            haptics.triggerKey(settings.hapticStrength)
        }
        bumpRender()
    }

    fun handlePointerUpOrCancel(pointerId: Long) {
        val role = pointerRoles.remove(pointerId) ?: return

        if (role == PointerRole.SLIDER) {
            val lifted = sliderFingers.remove(pointerId)
            server.sendStateFrame(
                keyMask = computeKeyMask(),
                retriggerMask = 0,
                sliderActive = sliderFingers.isNotEmpty(),
                deltaX = 0f
            )
            if (lifted != null) {
                fadingIndicatorsList.add(FadingSliderIndicator(lifted.x, System.nanoTime()))
            }
            animationActive = true
            bumpRender()
            return
        }

        val trackIdx = keyFingerTrack.remove(pointerId)
        if (trackIdx != null && trackIdx in 0..5) {
            trackPointers[trackIdx].remove(pointerId)
        }

        server.sendStateFrame(
            keyMask = computeKeyMask(),
            retriggerMask = 0,
            sliderActive = sliderFingers.isNotEmpty(),
            deltaX = 0f
        )
        bumpRender()
    }

    fun clearAllPointers() {
        pointerRoles.clear()
        sliderFingers.clear()
        sliderTrailsMap.clear()
        fadingIndicatorsList.clear()
        keyFingerTrack.clear()
        for (set in trackPointers) set.clear()
        escPressed = false
        rPressed = false
        animationActive = false

        server.sendStateFrame(
            keyMask = 0,
            retriggerMask = 0,
            sliderActive = false,
            deltaX = 0f
        )
        bumpRender()
    }

    private fun appendTrail(pointerId: Long, x: Float) {
        val now = System.nanoTime()
        val cutoff = now - TRAIL_LIFETIME_NS
        val queue = sliderTrailsMap.getOrPut(pointerId) { ArrayDeque() }
        queue.addLast(SliderTrailPoint(x, now))
        while (queue.isNotEmpty() &&
            (queue.first().timestampNs < cutoff || queue.size > MAX_TRAIL_POINTS_PER_FINGER)
        ) {
            queue.removeFirst()
        }
    }

    private fun pruneAnimations(nowNs: Long) {
        val trailCutoff = nowNs - TRAIL_LIFETIME_NS
        val iter = sliderTrailsMap.entries.iterator()
        while (iter.hasNext()) {
            val entry = iter.next()
            val q = entry.value
            while (q.isNotEmpty() && q.first().timestampNs < trailCutoff) {
                q.removeFirst()
            }
            if (q.isEmpty()) {
                iter.remove()
            }
        }

        val indCutoff = nowNs - INDICATOR_FADE_LIFETIME_NS
        if (fadingIndicatorsList.isNotEmpty()) {
            fadingIndicatorsList.removeAll { it.liftTimestampNs < indCutoff }
        }
    }

    private fun bumpRender() {
        renderTick++
    }
}
