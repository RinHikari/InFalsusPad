package com.infalsuspad.v2.ui

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.WindowInsetsSides
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBars
import androidx.compose.foundation.layout.only
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Add
import androidx.compose.material.icons.rounded.Check
import androidx.compose.material.icons.rounded.Close
import androidx.compose.material.icons.rounded.Delete
import androidx.compose.material.icons.rounded.Refresh
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.FilledTonalIconButton
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButtonDefaults
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.SegmentedButton
import androidx.compose.material3.SegmentedButtonDefaults
import androidx.compose.material3.SingleChoiceSegmentedButtonRow
import androidx.compose.material3.Slider
import androidx.compose.material3.Surface
import androidx.compose.material3.Switch
import androidx.compose.material3.SwitchDefaults
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.zIndex
import com.infalsuspad.v2.model.PadSettings
import kotlin.math.roundToInt

/**
 * Material 3 Expressive segmented group item position (Android 15/16 Pixel Settings style):
 * - Outer corners: 20.dp, adjacent inner corners: 6.dp separated by a crisp 2.dp gap.
 */
private enum class ExpressiveGroupPosition {
    SINGLE, FIRST, MIDDLE, LAST
}

private fun expressiveGroupShape(position: ExpressiveGroupPosition): Shape = when (position) {
    ExpressiveGroupPosition.SINGLE -> RoundedCornerShape(20.dp)
    ExpressiveGroupPosition.FIRST -> RoundedCornerShape(
        topStart = 20.dp,
        topEnd = 20.dp,
        bottomStart = 6.dp,
        bottomEnd = 6.dp
    )
    ExpressiveGroupPosition.MIDDLE -> RoundedCornerShape(6.dp)
    ExpressiveGroupPosition.LAST -> RoundedCornerShape(
        topStart = 6.dp,
        topEnd = 6.dp,
        bottomStart = 20.dp,
        bottomEnd = 20.dp
    )
}

/**
 * Official Google Material 3 Docked Modal Side Sheet + Pixel Settings Expressive Grouped List:
 * - Flush right edge with 28.dp left corners, pure `surfaceContainerLow` tonal backdrop.
 * - Pure Monet dynamic color tokens (`primary`, `secondaryContainer`, `surfaceContainerHigh`, `error`).
 * - Lightweight system haptic feedback on UI controls (never interferes with 6K playfield touch).
 */
@Composable
fun SettingsSideSheet(
    settings: PadSettings,
    previewBitmap: ImageBitmap?,
    sheetWidth: Dp,
    canClose: Boolean,
    onChanged: (PadSettings) -> Unit,
    onPickPhoto: () -> Unit,
    onResetBgParams: () -> Unit,
    onClearPhoto: () -> Unit,
    onPreviewHaptic: (Int) -> Unit,
    onResetLayout: () -> Unit,
    onClose: () -> Unit,
    modifier: Modifier = Modifier
) {
    val colorScheme = MaterialTheme.colorScheme
    val haptic = LocalHapticFeedback.current
    val scrollState = rememberScrollState()
    val sheetShape = RoundedCornerShape(topStart = 28.dp, bottomStart = 28.dp)

    Surface(
        color = colorScheme.surfaceContainerLow,
        shape = sheetShape,
        tonalElevation = 1.dp,
        shadowElevation = 8.dp,
        modifier = modifier
            .fillMaxHeight()
            .width(sheetWidth)
            // Pure non-scroll-blocking tap sink so clicks on blank areas never reach the scrim behind,
            // while single-finger verticalScroll & Slider drags pass through untouched.
            .clickable(
                interactionSource = remember { MutableInteractionSource() },
                indication = null,
                onClick = {}
            )
    ) {
        Column(
            modifier = Modifier
                .fillMaxSize()
                .windowInsetsPadding(WindowInsets.safeDrawing.only(WindowInsetsSides.End))
        ) {
            // 1. Opaque Fixed Non-Scrolling Material 3 Side Sheet Header (explicit zIndex above scroll pane)
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .zIndex(1f)
                    .background(colorScheme.surfaceContainerLow)
            ) {
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(start = 22.dp, end = 16.dp, top = 16.dp, bottom = 14.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Column(modifier = Modifier.weight(1f)) {
                        Row(
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(8.dp)
                        ) {
                            Text(
                                text = "面板设置",
                                style = MaterialTheme.typography.titleLarge,
                                fontWeight = FontWeight.SemiBold,
                                color = colorScheme.onSurface
                            )
                            Surface(
                                shape = CircleShape,
                                color = colorScheme.secondaryContainer
                            ) {
                                Text(
                                    text = "v2.027",
                                    style = MaterialTheme.typography.labelSmall,
                                    fontWeight = FontWeight.Medium,
                                    color = colorScheme.onSecondaryContainer,
                                    modifier = Modifier.padding(horizontal = 8.dp, vertical = 3.dp)
                                )
                            }
                        }
                    }

                    FilledTonalIconButton(
                        onClick = {
                            if (canClose) {
                                haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                                onClose()
                            }
                        },
                        enabled = canClose,
                        colors = IconButtonDefaults.filledTonalIconButtonColors(
                            containerColor = colorScheme.surfaceContainerHigh,
                            contentColor = colorScheme.onSurface
                        )
                    ) {
                        Icon(
                            imageVector = Icons.Rounded.Close,
                            contentDescription = "关闭设置",
                            modifier = Modifier.size(20.dp)
                        )
                    }
                }

                HorizontalDivider(
                    color = colorScheme.outlineVariant.copy(
                        alpha = if (scrollState.canScrollBackward) 0.75f else 0.40f
                    ),
                    thickness = 0.75.dp
                )
            }

            // 2. Strictly Clipped Independent Scrollable Settings Area (Pixel Expressive Grouped List)
            Column(
                modifier = Modifier
                    .weight(1f)
                    .fillMaxWidth()
                    .clipToBounds()
                    .verticalScroll(scrollState)
                    .windowInsetsPadding(WindowInsets.navigationBars.only(WindowInsetsSides.Bottom))
                    .padding(start = 16.dp, end = 16.dp, top = 14.dp, bottom = 32.dp)
            ) {
                // ==================== 1. 外观主题 ====================
                ExpressiveSectionHeader("外观主题")
                ExpressiveGroupCard(position = ExpressiveGroupPosition.SINGLE) {
                    M3SegmentedSelector(
                        options = listOf(0 to "跟随系统", 1 to "浅色", 2 to "深色"),
                        selected = settings.themeMode,
                        onSelect = { mode ->
                            if (mode != settings.themeMode) {
                                haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                                onChanged(settings.copy(themeMode = mode))
                            }
                        }
                    )
                }

                Spacer(Modifier.height(20.dp))

                // ==================== 2. 自定义背景（4 项全参数） ====================
                ExpressiveSectionHeader("自定义背景")
                Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
                    // 2.1 照片管理与缩略图预览
                    ExpressiveGroupCard(position = ExpressiveGroupPosition.FIRST) {
                        Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                            Row(
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(12.dp)
                            ) {
                                Box(
                                    contentAlignment = Alignment.Center,
                                    modifier = Modifier
                                        .size(width = 60.dp, height = 42.dp)
                                        .clip(RoundedCornerShape(12.dp))
                                        .background(colorScheme.surfaceContainerHighest)
                                ) {
                                    if (settings.hasCustomBackground && previewBitmap != null) {
                                        Image(
                                            bitmap = previewBitmap,
                                            contentDescription = "背景预览",
                                            contentScale = ContentScale.Crop,
                                            modifier = Modifier.fillMaxSize()
                                        )
                                    } else {
                                        Icon(
                                            imageVector = Icons.Rounded.Add,
                                            contentDescription = null,
                                            tint = colorScheme.onSurfaceVariant,
                                            modifier = Modifier.size(20.dp)
                                        )
                                    }
                                }
                                Column(modifier = Modifier.weight(1f)) {
                                    Text(
                                        text = if (settings.hasCustomBackground) "已启用自定义照片壁纸" else "当前使用 Material You 动态背景",
                                        style = MaterialTheme.typography.titleSmall,
                                        fontWeight = FontWeight.Medium,
                                        color = colorScheme.onSurface,
                                        maxLines = 1,
                                        overflow = TextOverflow.Ellipsis
                                    )
                                    Text(
                                        text = "本地缩放缓存，零触控帧率损耗",
                                        style = MaterialTheme.typography.bodySmall,
                                        color = colorScheme.onSurfaceVariant
                                    )
                                }
                            }

                            Row(
                                modifier = Modifier.fillMaxWidth(),
                                horizontalArrangement = Arrangement.spacedBy(8.dp)
                            ) {
                                Button(
                                    onClick = {
                                        haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                                        onPickPhoto()
                                    },
                                    shape = CircleShape,
                                    contentPadding = PaddingValues(horizontal = 14.dp, vertical = 10.dp),
                                    modifier = Modifier.weight(1f)
                                ) {
                                    Text("选择照片", maxLines = 1)
                                }
                                FilledTonalButton(
                                    onClick = {
                                        haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                                        onResetBgParams()
                                    },
                                    shape = CircleShape,
                                    contentPadding = PaddingValues(horizontal = 14.dp, vertical = 10.dp),
                                    modifier = Modifier.weight(1f)
                                ) {
                                    Text("重置参数", maxLines = 1)
                                }
                            }

                            if (settings.hasCustomBackground) {
                                OutlinedButton(
                                    onClick = {
                                        haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                                        onClearPhoto()
                                    },
                                    shape = CircleShape,
                                    colors = ButtonDefaults.outlinedButtonColors(
                                        contentColor = colorScheme.error
                                    ),
                                    border = BorderStroke(1.dp, colorScheme.error.copy(alpha = 0.55f)),
                                    modifier = Modifier.fillMaxWidth()
                                ) {
                                    Icon(
                                        imageVector = Icons.Rounded.Delete,
                                        contentDescription = null,
                                        modifier = Modifier.size(18.dp)
                                    )
                                    Spacer(Modifier.width(6.dp))
                                    Text("清除照片（恢复原生背景）")
                                }
                            }
                        }
                    }

                    // 2.2 背景遮罩浓度 + 遮罩色调
                    ExpressiveGroupCard(position = ExpressiveGroupPosition.MIDDLE) {
                        Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                            ExpressiveSliderBlock(
                                title = "背景遮罩浓度",
                                valueLabel = "${(settings.bgOverlayOpacity * 100).roundToInt()}%",
                                value = settings.bgOverlayOpacity,
                                valueRange = 0f..1f,
                                onValueChange = { onChanged(settings.copy(bgOverlayOpacity = it)) }
                            )
                            Text(
                                text = "遮罩色调",
                                style = MaterialTheme.typography.labelMedium,
                                color = colorScheme.onSurfaceVariant
                            )
                            M3SegmentedSelector(
                                options = listOf(0 to "跟随主题", 1 to "纯黑压暗", 2 to "柔白提亮"),
                                selected = settings.bgOverlayTint,
                                onSelect = {
                                    haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                                    onChanged(settings.copy(bgOverlayTint = it))
                                }
                            )
                        }
                    }

                    // 2.3 背景模糊强度
                    ExpressiveGroupCard(position = ExpressiveGroupPosition.MIDDLE) {
                        ExpressiveSliderBlock(
                            title = "背景模糊强度",
                            subtitle = "0 为无模糊原图",
                            valueLabel = "${settings.bgBlurRadius.roundToInt()}",
                            value = settings.bgBlurRadius,
                            valueRange = 0f..25f,
                            onValueChange = { onChanged(settings.copy(bgBlurRadius = it)) }
                        )
                    }

                    // 2.4 填充模式 + 裁切对齐焦点
                    ExpressiveGroupCard(position = ExpressiveGroupPosition.LAST) {
                        Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                            Text(
                                text = "填充模式",
                                style = MaterialTheme.typography.labelMedium,
                                color = colorScheme.onSurfaceVariant
                            )
                            M3SegmentedSelector(
                                options = listOf(0 to "裁切 Fill", 1 to "适应 Fit", 2 to "拉伸 Stretch"),
                                selected = settings.bgFillMode,
                                onSelect = {
                                    haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                                    onChanged(settings.copy(bgFillMode = it))
                                }
                            )
                            Spacer(Modifier.height(2.dp))
                            Text(
                                text = "裁切对齐焦点（防人物切头）",
                                style = MaterialTheme.typography.labelMedium,
                                color = colorScheme.onSurfaceVariant
                            )
                            M3SegmentedSelector(
                                options = listOf(0 to "居上 Top", 1 to "居中 Center", 2 to "居下 Bottom"),
                                selected = settings.bgAlignMode,
                                onSelect = {
                                    haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                                    onChanged(settings.copy(bgAlignMode = it))
                                }
                            )
                        }
                    }
                }

                Spacer(Modifier.height(20.dp))

                // ==================== 3. 手台布局与手感 ====================
                ExpressiveSectionHeader("手台布局与手感")
                Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
                    // 3.1 上下区比例
                    ExpressiveGroupCard(position = ExpressiveGroupPosition.FIRST) {
                        val skyPct = (settings.skyRatio * 100).roundToInt()
                        ExpressiveSliderBlock(
                            title = "上下区比例（天空轨 / 6K）",
                            valueLabel = "$skyPct% / ${100 - skyPct}%",
                            value = settings.skyRatio,
                            valueRange = 0.20f..0.55f,
                            onValueChange = { onChanged(settings.copy(skyRatio = it)) }
                        )
                    }

                    // 3.2 防误触死区
                    ExpressiveGroupCard(position = ExpressiveGroupPosition.MIDDLE) {
                        ExpressiveSliderBlock(
                            title = "防误触死区",
                            subtitle = "避开挖孔屏与侧滑手势区",
                            valueLabel = "${settings.edgeDeadzoneDp.roundToInt()} dp",
                            value = settings.edgeDeadzoneDp,
                            valueRange = 0f..72f,
                            onValueChange = { onChanged(settings.copy(edgeDeadzoneDp = it)) }
                        )
                    }

                    // 3.3 按键间距
                    ExpressiveGroupCard(position = ExpressiveGroupPosition.MIDDLE) {
                        ExpressiveSliderBlock(
                            title = "按键间距（6K 轨距）",
                            valueLabel = "${settings.keyGapDp.roundToInt()} dp",
                            value = settings.keyGapDp,
                            valueRange = 0f..24f,
                            onValueChange = { onChanged(settings.copy(keyGapDp = it)) }
                        )
                    }

                    // 3.4 按键震动反馈 + 强度
                    ExpressiveGroupCard(position = ExpressiveGroupPosition.MIDDLE) {
                        Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                            ExpressiveSwitchRow(
                                title = "按键震动反馈",
                                subtitle = "按下 6K 按键或同键重触时即时线性点震",
                                checked = settings.hapticEnabled,
                                onCheckedChange = { enabled ->
                                    haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                                    onChanged(settings.copy(hapticEnabled = enabled))
                                    if (enabled) onPreviewHaptic(settings.hapticStrength)
                                }
                            )
                            if (settings.hapticEnabled) {
                                M3SegmentedSelector(
                                    options = listOf(1 to "轻柔", 2 to "适中", 3 to "强劲"),
                                    selected = settings.hapticStrength,
                                    onSelect = { lvl ->
                                        onChanged(settings.copy(hapticStrength = lvl))
                                        onPreviewHaptic(lvl)
                                    }
                                )
                            }
                        }
                    }

                    // 3.5 滑动跨键触发
                    ExpressiveGroupCard(position = ExpressiveGroupPosition.MIDDLE) {
                        ExpressiveSwitchRow(
                            title = "滑动跨键触发",
                            subtitle = "手指在 6K 区间横滑时平滑切轨触发",
                            checked = settings.slideAcrossKeys,
                            onCheckedChange = { enabled ->
                                haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                                onChanged(settings.copy(slideAcrossKeys = enabled))
                            }
                        )
                    }

                    // 3.6 显示顶部状态栏
                    ExpressiveGroupCard(position = ExpressiveGroupPosition.LAST) {
                        ExpressiveSwitchRow(
                            title = "显示顶部状态栏",
                            subtitle = "隐藏后仍可单击右上角「设置」按钮呼出",
                            checked = settings.showStatusBar,
                            onCheckedChange = { enabled ->
                                haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                                onChanged(settings.copy(showStatusBar = enabled))
                            }
                        )
                    }
                }

                Spacer(Modifier.height(16.dp))

                FilledTonalButton(
                    onClick = {
                        haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                        onResetLayout()
                    },
                    shape = CircleShape,
                    colors = ButtonDefaults.filledTonalButtonColors(
                        containerColor = colorScheme.errorContainer,
                        contentColor = colorScheme.onErrorContainer
                    ),
                    modifier = Modifier.fillMaxWidth()
                ) {
                    Icon(
                        imageVector = Icons.Rounded.Refresh,
                        contentDescription = null,
                        modifier = Modifier.size(18.dp)
                    )
                    Spacer(Modifier.width(8.dp))
                    Text("恢复默认手台布局", fontWeight = FontWeight.Medium)
                }

                Spacer(Modifier.height(10.dp))

                Text(
                    text = "洋红色虚线框外为防误触死区，所有设置均已自动持久化保存。",
                    style = MaterialTheme.typography.bodySmall,
                    color = colorScheme.onSurfaceVariant,
                    modifier = Modifier.padding(horizontal = 6.dp)
                )
            }
        }
    }
}

@Composable
private fun ExpressiveSectionHeader(title: String) {
    Text(
        text = title,
        style = MaterialTheme.typography.titleSmall,
        fontWeight = FontWeight.SemiBold,
        color = MaterialTheme.colorScheme.primary,
        modifier = Modifier.padding(start = 12.dp, bottom = 8.dp)
    )
}

@Composable
private fun ExpressiveGroupCard(
    position: ExpressiveGroupPosition,
    content: @Composable () -> Unit
) {
    Surface(
        shape = expressiveGroupShape(position),
        color = MaterialTheme.colorScheme.surfaceContainerHigh,
        modifier = Modifier.fillMaxWidth()
    ) {
        Box(modifier = Modifier.padding(horizontal = 16.dp, vertical = 14.dp)) {
            content()
        }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun M3SegmentedSelector(
    options: List<Pair<Int, String>>,
    selected: Int,
    onSelect: (Int) -> Unit
) {
    val colorScheme = MaterialTheme.colorScheme
    SingleChoiceSegmentedButtonRow(modifier = Modifier.fillMaxWidth()) {
        options.forEachIndexed { index, (value, label) ->
            val isSelected = selected == value
            SegmentedButton(
                selected = isSelected,
                onClick = { onSelect(value) },
                shape = SegmentedButtonDefaults.itemShape(index = index, count = options.size),
                colors = SegmentedButtonDefaults.colors(
                    activeContainerColor = colorScheme.secondaryContainer,
                    activeContentColor = colorScheme.onSecondaryContainer,
                    inactiveContainerColor = colorScheme.surfaceContainerLow,
                    inactiveContentColor = colorScheme.onSurfaceVariant,
                    activeBorderColor = colorScheme.outlineVariant,
                    inactiveBorderColor = colorScheme.outlineVariant
                ),
                icon = {
                    SegmentedButtonDefaults.Icon(active = isSelected)
                },
                label = {
                    Text(
                        text = label,
                        style = MaterialTheme.typography.labelMedium,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis
                    )
                }
            )
        }
    }
}

@Composable
private fun ExpressiveSliderBlock(
    title: String,
    valueLabel: String,
    value: Float,
    valueRange: ClosedFloatingPointRange<Float>,
    subtitle: String? = null,
    onValueChange: (Float) -> Unit
) {
    val colorScheme = MaterialTheme.colorScheme
    Column(modifier = Modifier.fillMaxWidth()) {
        Row(
            modifier = Modifier.fillMaxWidth(),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(8.dp)
        ) {
            Column(modifier = Modifier.weight(1f)) {
                Text(
                    text = title,
                    style = MaterialTheme.typography.bodyMedium,
                    fontWeight = FontWeight.Medium,
                    color = colorScheme.onSurface
                )
                if (subtitle != null) {
                    Text(
                        text = subtitle,
                        style = MaterialTheme.typography.bodySmall,
                        color = colorScheme.onSurfaceVariant
                    )
                }
            }
            Surface(
                shape = CircleShape,
                color = colorScheme.primaryContainer
            ) {
                Text(
                    text = valueLabel,
                    style = MaterialTheme.typography.labelMedium,
                    fontWeight = FontWeight.SemiBold,
                    color = colorScheme.onPrimaryContainer,
                    modifier = Modifier.padding(horizontal = 10.dp, vertical = 4.dp)
                )
            }
        }
        Spacer(Modifier.height(4.dp))
        // Pure native Jetpack Compose Material 3 Slider (uses Monet primary & surfaceContainerHighest)
        Slider(
            value = value,
            onValueChange = onValueChange,
            valueRange = valueRange,
            modifier = Modifier.fillMaxWidth()
        )
    }
}

@Composable
private fun ExpressiveSwitchRow(
    title: String,
    subtitle: String,
    checked: Boolean,
    onCheckedChange: (Boolean) -> Unit
) {
    val colorScheme = MaterialTheme.colorScheme
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(12.dp))
            .clickable { onCheckedChange(!checked) },
        verticalAlignment = Alignment.CenterVertically
    ) {
        Column(modifier = Modifier.weight(1f)) {
            Text(
                text = title,
                style = MaterialTheme.typography.bodyMedium,
                fontWeight = FontWeight.Medium,
                color = colorScheme.onSurface
            )
            Text(
                text = subtitle,
                style = MaterialTheme.typography.bodySmall,
                color = colorScheme.onSurfaceVariant
            )
        }
        Spacer(Modifier.width(12.dp))
        // Pure Material 3 Expressive Switch with checkmark icon inside thumb when checked
        Switch(
            checked = checked,
            onCheckedChange = onCheckedChange,
            thumbContent = if (checked) {
                {
                    Icon(
                        imageVector = Icons.Rounded.Check,
                        contentDescription = null,
                        modifier = Modifier.size(SwitchDefaults.IconSize)
                    )
                }
            } else {
                null
            }
        )
    }
}
