/*
 * Adapted from JUNO's FloatingNavigationToolbar (derived from BitChord GPL-3.0,
 * Kyant0/backdrop optical glass, PrismalAGSL droplet magnification MIT, and tactile haptics)
 * for SYNQ as a stationary floating Liquid Glass navigation bar.
 */
package dev.synq.android.ui.component

import android.os.Build
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.AnimationSpec
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.snap
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.luminance
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.input.pointer.positionChange
import androidx.compose.ui.input.pointer.util.VelocityTracker
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.platform.LocalViewConfiguration
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.onClick
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.DpOffset
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.zIndex
import dev.synq.android.ui.theme.LocalAppBackdrop
import dev.synq.android.ui.theme.LocalLiquidGlassConfig
import dev.synq.android.ui.theme.SYNQLiquidGlass
import dev.synq.android.ui.theme.backdrop.backdrops.layerBackdrop
import dev.synq.android.ui.theme.backdrop.backdrops.rememberCombinedBackdrop
import dev.synq.android.ui.theme.backdrop.backdrops.rememberLayerBackdrop
import dev.synq.android.ui.theme.backdrop.drawBackdrop
import dev.synq.android.ui.theme.backdrop.effects.blur
import dev.synq.android.ui.theme.backdrop.effects.colorControls
import dev.synq.android.ui.theme.backdrop.effects.dropletMagnify
import dev.synq.android.ui.theme.backdrop.effects.lens
import dev.synq.android.ui.theme.backdrop.highlight.Highlight
import dev.synq.android.ui.theme.backdrop.highlight.HighlightStyle
import dev.synq.android.ui.theme.backdrop.shadow.InnerShadow
import dev.synq.android.ui.theme.backdrop.shadow.Shadow
import kotlin.math.abs
import kotlin.math.roundToInt

data class SynqNavTab(
    val id: String,
    val label: String,
    val iconRes: Int,
)

private val FloatingToolbarHeight = 68.dp
private val NavBarGutter = 18.dp
private val FloatingToolbarBottomPadding = 8.dp
private val PillInset = 4.dp
private val TabIconSize = 23.dp
private val TabIconLabelGap = 2.dp
private const val GlassScale = SYNQLiquidGlass.GLASS_RESOLUTION_SCALE
private const val Stretch = 0.16f
private const val Squash = 0.45f
private const val DropletPressScale = 0.28f

private val GlassSpring: AnimationSpec<Float> = spring(
    dampingRatio = 0.70f,
    stiffness = 310f,
)

private val PressSpring: AnimationSpec<Float> = spring(
    dampingRatio = 0.66f,
    stiffness = 360f,
)

/**
 * Stationary Liquid Glass Floating Navigation Pill.
 *
 * Maintains stable dimensions and position at all scroll offsets while providing
 * optical backdrop refraction, resting capsule, press-and-hold ~1.28x magnifying droplet,
 * and continuous drag physics.
 */
@Composable
fun FloatingNavigationToolbar(
    tabs: List<SynqNavTab>,
    selectedId: String,
    modifier: Modifier = Modifier,
    onSelectTab: (SynqNavTab) -> Unit,
) {
    val haptic = LocalHapticFeedback.current
    val density = LocalDensity.current
    val viewConfig = LocalViewConfiguration.current
    val reducedMotion = SYNQLiquidGlass.isReducedMotionEnabled()
    val glassSpec: AnimationSpec<Float> = if (reducedMotion) snap() else GlassSpring
    val pressSpec: AnimationSpec<Float> = if (reducedMotion) snap() else PressSpring
    val isDark = isSystemInDarkTheme() || MaterialTheme.colorScheme.surface.luminance() <= 0.5f

    val pillShape = remember { RoundedCornerShape(percent = 50) }
    val selectedIndex = tabs.indexOfFirst { it.id == selectedId }.coerceAtLeast(0)

    var dragOffset by remember { mutableFloatStateOf(0f) }
    var isDragging by remember { mutableStateOf(false) }
    var isPressed by remember { mutableStateOf(false) }
    var dragVelocityPx by remember { mutableFloatStateOf(0f) }
    var rowSize by remember { mutableStateOf(IntSize.Zero) }
    val gapPx = with(density) { 4.dp.toPx() }
    val n = tabs.size.coerceAtLeast(1)

    val tabWidthPx = if (rowSize.width > 0) (rowSize.width - gapPx * (n - 1)) / n else 0f
    val tabStepPx = if (rowSize.width > 0) (rowSize.width + gapPx) / n else 0f

    val currentSelectedIndex by rememberUpdatedState(selectedIndex)
    val currentTabWidthPx by rememberUpdatedState(tabWidthPx)
    val currentTabStepPx by rememberUpdatedState(tabStepPx)
    val currentLastIndex by rememberUpdatedState(tabs.lastIndex.coerceAtLeast(0))
    val currentTabs by rememberUpdatedState(tabs)
    val currentOnSelectTab by rememberUpdatedState(onSelectTab)

    val pillTargetPx = if (tabStepPx > 0f) {
        (selectedIndex * tabStepPx + dragOffset).coerceIn(0f, (n - 1) * tabStepPx)
    } else 0f

    val animatedPillOffset by animateFloatAsState(
        targetValue = pillTargetPx,
        animationSpec = if (isDragging) snap() else glassSpec,
        label = "synqLiquidPillOffset",
    )

    val pressProgress by animateFloatAsState(
        targetValue = if ((isPressed || isDragging) && !reducedMotion) 1f else 0f,
        animationSpec = pressSpec,
        label = "synqLiquidPress",
    )

    val travelLag = if (tabStepPx > 0f && !reducedMotion) {
        (abs(pillTargetPx - animatedPillOffset) / tabStepPx).coerceIn(0f, 1f)
    } else 0f
    val velocityDeform = if (isDragging && !reducedMotion) {
        (abs(dragVelocityPx) / 2400f).coerceIn(0f, 0.85f)
    } else 0f
    val motionStretch = maxOf(travelLag, velocityDeform)

    var lastHapticTab by remember { mutableIntStateOf(selectedIndex) }
    LaunchedEffect(selectedIndex) {
        if (!isDragging) {
            dragOffset = 0f
            dragVelocityPx = 0f
        }
        lastHapticTab = selectedIndex
    }

    val appBackdrop = LocalAppBackdrop.current
    val glassConfig = LocalLiquidGlassConfig.current
    val useBackdropGlass = glassConfig.enabled &&
        SYNQLiquidGlass.isRealTimeBlurSupported() &&
        !reducedMotion &&
        appBackdrop != null
    val tabsLayerBackdrop = rememberLayerBackdrop()

    val blurScale = glassConfig.blurScale.coerceIn(0.25f, 2.0f)
    val opacityScale = glassConfig.opacityScale.coerceIn(0.4f, 1.8f)
    val outerBlurPx = with(density) { (3.5f * blurScale).dp.toPx() } * GlassScale
    val outerRefractionHeightPx = with(density) { 20.dp.toPx() } * GlassScale
    val outerRefractionAmountPx = with(density) { 22.dp.toPx() } * GlassScale
    val outerTint = if (isDark) {
        Color(0xFF101010).copy(alpha = (0.16f * opacityScale).coerceIn(0.04f, 0.85f))
    } else {
        Color(0xFFFAFAFA).copy(alpha = (0.22f * opacityScale).coerceIn(0.06f, 0.88f))
    }
    val outerHighlight = remember(isDark) {
        Highlight(
            width = 0.75.dp,
            blurRadius = 0.45.dp,
            alpha = if (isDark) 0.85f else 1f,
            style = HighlightStyle.Default(
                color = Color.White.copy(alpha = if (isDark) 0.42f else 0.78f),
                angle = 45f,
                falloff = 1.15f,
            ),
        )
    }
    val outerInnerShadow = remember(isDark) {
        InnerShadow(
            radius = 12.dp,
            offset = DpOffset(0.dp, 2.dp),
            color = if (isDark) Color.White.copy(alpha = 0.05f) else Color.Black.copy(alpha = 0.05f),
            alpha = 1f,
        )
    }

    val restingFill = if (isDark) {
        Color.White.copy(alpha = 0.14f)
    } else {
        Color.White.copy(alpha = 0.50f)
    }
    val indicatorTopRim = if (isDark) {
        Color.White.copy(alpha = 0.48f + 0.32f * pressProgress)
    } else {
        Color.White.copy(alpha = 0.94f)
    }
    val indicatorBottomRim = if (isDark) {
        Color.White.copy(alpha = 0.12f)
    } else {
        Color.Black.copy(alpha = 0.08f)
    }

    val fallbackBg = if (isDark) {
        MaterialTheme.colorScheme.surfaceContainer.copy(alpha = 0.88f)
    } else {
        Color(0xFFFAFAFA).copy(alpha = 0.92f)
    }

    val glassSurfaceModifier: @Composable () -> Modifier = {
        if (useBackdropGlass && appBackdrop != null) {
            Modifier.drawBackdrop(
                backdrop = appBackdrop,
                shape = { pillShape },
                effects = {
                    colorControls(saturation = 1.55f)
                    blur(outerBlurPx)
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU && glassConfig.refractionEnabled) {
                        lens(
                            refractionHeight = outerRefractionHeightPx,
                            refractionAmount = outerRefractionAmountPx,
                            depthEffect = true,
                            chromaticAberration = glassConfig.dispersionEnabled,
                        )
                    }
                },
                highlight = { outerHighlight },
                shadow = { Shadow.Default },
                innerShadow = { outerInnerShadow },
                onDrawSurface = {
                    drawRect(color = outerTint, size = size)
                },
                backdropScale = GlassScale,
            )
        } else {
            Modifier
                .shadow(elevation = 10.dp, shape = pillShape, clip = false)
                .clip(pillShape)
                .background(color = fallbackBg, shape = pillShape)
                .border(
                    width = 0.75.dp,
                    color = if (isDark) Color.White.copy(alpha = 0.16f) else Color.Black.copy(alpha = 0.08f),
                    shape = pillShape,
                )
        }
    }

    val baseContent = if (isDark) Color.White else Color.Black

    BoxWithConstraints(
        modifier = modifier
            .fillMaxWidth()
            .navigationBarsPadding()
            .padding(horizontal = NavBarGutter)
            .padding(bottom = FloatingToolbarBottomPadding),
        contentAlignment = Alignment.Center,
    ) {
        Box(
            modifier = Modifier
                .widthIn(max = 420.dp)
                .fillMaxWidth()
                .height(FloatingToolbarHeight),
        ) {
            // 1. Clipped outer Liquid Glass pill background
            Box(
                modifier = Modifier
                    .matchParentSize()
                    .then(glassSurfaceModifier()),
            )

            // 2. Resting lens + 4-tab row + unclipped magnifying droplet
            if (tabWidthPx > 0f && rowSize.height > 0) {
                val lensWidthDp = with(density) { tabWidthPx.toDp() }
                val lensHeightDp = with(density) { rowSize.height.toDp() }
                val restingAlpha = (1f - pressProgress * 0.85f).coerceIn(0f, 1f)
                val restingScaleX = (1f + motionStretch * Stretch).coerceAtMost(1.16f)
                val restingScaleY = (1f - motionStretch * Stretch * Squash).coerceIn(0.90f, 1f)

                Box(
                    modifier = Modifier
                        .align(Alignment.CenterStart)
                        .padding(PillInset)
                        .width(lensWidthDp)
                        .height(lensHeightDp)
                        .graphicsLayer {
                            translationX = animatedPillOffset
                            scaleX = restingScaleX
                            scaleY = restingScaleY
                            alpha = restingAlpha
                        }
                        .clip(pillShape)
                        .background(color = restingFill, shape = pillShape)
                        .border(
                            width = 0.5.dp,
                            brush = Brush.verticalGradient(listOf(indicatorTopRim, indicatorBottomRim)),
                            shape = pillShape,
                        ),
                )
            }

            Row(
                modifier = Modifier
                    .fillMaxSize()
                    .padding(PillInset)
                    .onSizeChanged { rowSize = it }
                    .then(
                        if (useBackdropGlass && Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                            Modifier.layerBackdrop(tabsLayerBackdrop)
                        } else {
                            Modifier
                        },
                    )
                    .pointerInput(Unit) {
                        val touchSlop = viewConfig.touchSlop
                        awaitEachGesture {
                            val down = awaitFirstDown(requireUnconsumed = false)
                            val step = currentTabStepPx
                            val width = currentTabWidthPx
                            val downIndex = if (step > 0f && width > 0f) {
                                (down.position.x / step)
                                    .toInt()
                                    .coerceIn(0, currentLastIndex)
                            } else currentSelectedIndex
                            val touchOnSelected = downIndex == currentSelectedIndex

                            // Only activate hover/press swelling when touching the currently selected tab.
                            isPressed = touchOnSelected
                            val velocityTracker = VelocityTracker()
                            velocityTracker.addPosition(down.uptimeMillis, down.position)

                            var dragStarted = false
                            var totalDeltaX = 0f
                            val dragStartIndex = currentSelectedIndex
                            val pointerId = down.id

                            while (true) {
                                val event = awaitPointerEvent()
                                val change = event.changes.firstOrNull { it.id == pointerId } ?: break
                                if (!change.pressed) {
                                    if (dragStarted && touchOnSelected && step > 0f) {
                                        val vx = velocityTracker.calculateVelocity().x
                                        val projectedDelta = totalDeltaX + vx * 0.08f
                                        val finalIndex = (dragStartIndex + projectedDelta / step)
                                            .roundToInt()
                                            .coerceIn(0, currentLastIndex)
                                        if (finalIndex != currentSelectedIndex && finalIndex in currentTabs.indices) {
                                            currentOnSelectTab(currentTabs[finalIndex])
                                        }
                                    } else if (!touchOnSelected && step > 0f) {
                                        val releaseInVerticalBounds =
                                            change.position.y in -48f..(rowSize.height.toFloat() + 48f)
                                        val releaseIndex = (change.position.x / step)
                                            .toInt()
                                            .coerceIn(0, currentLastIndex)
                                        if (releaseInVerticalBounds && releaseIndex in currentTabs.indices) {
                                            haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                                            currentOnSelectTab(currentTabs[releaseIndex])
                                        }
                                    } else if (!dragStarted && downIndex in currentTabs.indices) {
                                        haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                                        currentOnSelectTab(currentTabs[downIndex])
                                    }
                                    isPressed = false
                                    isDragging = false
                                    dragOffset = 0f
                                    dragVelocityPx = 0f
                                    break
                                }

                                val delta = change.positionChange()
                                if (touchOnSelected && !dragStarted && abs(change.position.x - down.position.x) > touchSlop) {
                                    dragStarted = true
                                    isDragging = true
                                }

                                if (dragStarted && touchOnSelected && step > 0f) {
                                    change.consume()
                                    totalDeltaX += delta.x
                                    velocityTracker.addPosition(change.uptimeMillis, change.position)
                                    dragVelocityPx = velocityTracker.calculateVelocity().x

                                    val absoluteIndexFloat = (dragStartIndex + totalDeltaX / step)
                                        .coerceIn(0f, currentLastIndex.toFloat())
                                    dragOffset = absoluteIndexFloat * step - currentSelectedIndex * step

                                    val approxTab = absoluteIndexFloat.roundToInt()
                                    if (approxTab != lastHapticTab) {
                                        haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                                        lastHapticTab = approxTab
                                    }
                                }
                            }
                        }
                    },
                horizontalArrangement = Arrangement.spacedBy(4.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                tabs.forEachIndexed { index, tab ->
                    val selected = index == selectedIndex
                    FloatingNavigationToolbarItem(
                        tab = tab,
                        selected = selected,
                        glassSpec = glassSpec,
                        selectedColor = baseContent,
                        unselectedColor = baseContent.copy(alpha = 0.64f),
                        onAccessibilityClick = {
                            haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                            onSelectTab(tab)
                        },
                        modifier = Modifier.weight(1f),
                    )
                }
            }

            if (useBackdropGlass &&
                appBackdrop != null &&
                Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
                pressProgress > 0.01f &&
                tabWidthPx > 0f &&
                rowSize.height > 0
            ) {
                val combinedDropletBackdrop = rememberCombinedBackdrop(appBackdrop, tabsLayerBackdrop)
                val lensWidthDp = with(density) { tabWidthPx.toDp() }
                val lensHeightDp = with(density) { rowSize.height.toDp() }
                val dropletRefractionHeightPx = with(density) { (18f + 10f * pressProgress).dp.toPx() }
                val dropletRefractionAmountPx = with(density) { (20f + 14f * pressProgress).dp.toPx() }
                val dropletBulge = 0.26f * pressProgress

                val dropletScaleX = (1f + pressProgress * DropletPressScale + motionStretch * Stretch)
                    .coerceAtMost(1.36f)
                val dropletScaleY = (1f + pressProgress * DropletPressScale - motionStretch * Stretch * Squash)
                    .coerceIn(0.95f, 1.30f)

                Box(
                    modifier = Modifier
                        .align(Alignment.CenterStart)
                        .padding(PillInset)
                        .zIndex(1f)
                        .width(lensWidthDp)
                        .height(lensHeightDp)
                        .drawBackdrop(
                            backdrop = combinedDropletBackdrop,
                            shape = { pillShape },
                            layerBlock = {
                                translationX = animatedPillOffset
                                scaleX = dropletScaleX
                                scaleY = dropletScaleY
                                alpha = pressProgress.coerceIn(0f, 1f)
                            },
                            effects = {
                                if (glassConfig.magnifyEnabled) {
                                    dropletMagnify(bulge = dropletBulge)
                                }
                                if (glassConfig.refractionEnabled) {
                                    lens(
                                        refractionHeight = dropletRefractionHeightPx,
                                        refractionAmount = dropletRefractionAmountPx,
                                        depthEffect = true,
                                        chromaticAberration = glassConfig.dispersionEnabled,
                                    )
                                }
                            },
                            highlight = {
                                Highlight(
                                    width = (0.85f + 0.35f * pressProgress).dp,
                                    blurRadius = 0.5.dp,
                                    alpha = 0.95f,
                                    style = HighlightStyle.Default(
                                        color = Color.White.copy(alpha = if (isDark) 0.72f else 0.95f),
                                        angle = 45f,
                                        falloff = 1.0f,
                                    ),
                                )
                            },
                            shadow = {
                                Shadow(
                                    radius = 16.dp,
                                    color = Color.Black.copy(alpha = if (isDark) 0.28f else 0.14f),
                                )
                            },
                            innerShadow = {
                                InnerShadow(
                                    radius = 10.dp,
                                    offset = DpOffset(0.dp, 1.5.dp),
                                    color = Color.White.copy(alpha = if (isDark) 0.14f else 0.28f),
                                    alpha = 1f,
                                )
                            },
                            onDrawSurface = {
                                val crystalTint = if (isDark) {
                                    Color.White.copy(alpha = 0.03f)
                                } else {
                                    Color.White.copy(alpha = 0.08f)
                                }
                                drawRect(color = crystalTint, size = size)
                            },
                        ),
                )
            }
        }
    }
}

@Composable
private fun FloatingNavigationToolbarItem(
    tab: SynqNavTab,
    selected: Boolean,
    glassSpec: AnimationSpec<Float>,
    selectedColor: Color,
    unselectedColor: Color,
    onAccessibilityClick: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val tintColor by animateColorAsState(
        targetValue = if (selected) selectedColor else unselectedColor,
        animationSpec = tween(durationMillis = 180),
        label = "synqNavTint",
    )

    val iconScale by animateFloatAsState(
        targetValue = if (selected) 1.07f else 1.0f,
        animationSpec = glassSpec,
        label = "synqNavIconScale",
    )

    Column(
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.Center,
        modifier = modifier
            .fillMaxHeight()
            .clip(RoundedCornerShape(percent = 50))
            .semantics(mergeDescendants = true) {
                role = Role.Tab
                this.selected = selected
                onClick(label = tab.label) {
                    onAccessibilityClick()
                    true
                }
            },
    ) {
        Icon(
            painter = painterResource(tab.iconRes),
            contentDescription = tab.label,
            tint = tintColor,
            modifier = Modifier
                .size(TabIconSize)
                .graphicsLayer {
                    scaleX = iconScale
                    scaleY = iconScale
                },
        )
        Spacer(Modifier.height(TabIconLabelGap))
        Text(
            text = tab.label,
            style = MaterialTheme.typography.labelSmall.copy(
                fontSize = 10.5.sp,
                letterSpacing = 0.35.sp,
                fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Medium,
            ),
            color = tintColor,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
        )
    }
}
