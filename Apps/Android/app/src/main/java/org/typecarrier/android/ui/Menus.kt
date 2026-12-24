package org.typecarrier.android.ui

import androidx.compose.animation.core.LinearOutSlowInEasing
import androidx.compose.animation.core.MutableTransitionState
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.rememberTransition
import androidx.compose.animation.core.tween
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.SegmentedButtonColors
import androidx.compose.material3.SegmentedButtonDefaults
import androidx.compose.material3.Surface
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.IntRect
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Popup
import androidx.compose.ui.window.PopupPositionProvider
import androidx.compose.ui.window.PopupProperties

/** Gap between a menu and what opened it. */
internal val MenuAnchorGap = 8.dp

/** Least distance between a menu and the screen's sides, the same as the page's side margin. */
internal val MenuScreenMargin = 20.dp

/**
 * Every popup menu in the app: a white card with 16dp corners and a soft shadow, closer to the
 * iOS menus than Material's 4dp corners.
 *
 * Placed like Material 3 menus, but with room around it: [MenuAnchorGap] below the anchor (above
 * it when there is no room below), lined up with the anchor as [align] says, and never closer
 * than [MenuScreenMargin] to the screen's sides. Compose's own
 * DropdownMenu touches its anchor and, when neither edge fits, pins itself to the window edge.
 *
 * The anchor is the parent layout, as with DropdownMenu: put the menu in a Box with what opens it.
 */
@Composable
internal fun TypeCarrierMenu(
    expanded: Boolean,
    onDismissRequest: () -> Unit,
    modifier: Modifier = Modifier,
    align: MenuAlign = MenuAlign.Start,
    properties: PopupProperties = PopupProperties(focusable = true),
    content: @Composable ColumnScope.() -> Unit,
) {
    val visibility = remember { MutableTransitionState(false) }
    visibility.targetState = expanded
    if (!visibility.currentState && !visibility.targetState) return

    val density = LocalDensity.current
    var transformOrigin by remember { mutableStateOf(TransformOrigin.Center) }
    val positionProvider = remember(density, align) {
        MenuPositionProvider(
            gap = with(density) { MenuAnchorGap.roundToPx() },
            margin = with(density) { MenuScreenMargin.roundToPx() },
            room = with(density) { MenuShadowRoom.roundToPx() },
            align = align,
            onPositioned = { transformOrigin = it },
        )
    }
    val maxWidth = LocalConfiguration.current.screenWidthDp.dp - MenuScreenMargin * 2

    Popup(popupPositionProvider = positionProvider, onDismissRequest = onDismissRequest, properties = properties) {
        val transition = rememberTransition(visibility, label = "menu")
        val scale by transition.animateFloat(
            transitionSpec = { if (targetState) tween(120, easing = LinearOutSlowInEasing) else tween(75) },
            label = "scale",
        ) { if (it) 1f else 0.8f }
        val alpha by transition.animateFloat(
            transitionSpec = { if (targetState) tween(30) else tween(75) },
            label = "alpha",
        ) { if (it) 1f else 0f }
        Surface(
            shape = RoundedCornerShape(16.dp),
            color = MaterialTheme.colorScheme.surfaceContainer,
            shadowElevation = 8.dp,
            modifier = Modifier
                // Room for the shadow inside the popup, so it is not cut off at the card's edge.
                .padding(MenuShadowRoom)
                .graphicsLayer {
                    scaleX = scale
                    scaleY = scale
                    this.alpha = alpha
                    this.transformOrigin = transformOrigin
                },
        ) {
            Column(
                modifier = modifier
                    .widthIn(max = maxWidth)
                    .width(IntrinsicSize.Max)
                    .verticalScroll(rememberScrollState())
                    .padding(vertical = 8.dp),
                content = content,
            )
        }
    }
}

/** How a menu lines up with what opened it. */
internal enum class MenuAlign {
    /** With the anchor's start edge: the default, for anchors on the leading side. */
    Start,

    /** With the anchor's end edge: for buttons on the trailing side, such as the header pill. */
    End,

    /** Centred under the anchor: for full-width anchors such as the target capsule, as on iOS. */
    Center,
}

/** Space around the card inside the popup for its shadow; the position provider allows for it. */
private val MenuShadowRoom = 8.dp

private class MenuPositionProvider(
    private val gap: Int,
    private val margin: Int,
    /** The shadow room around the card in the popup, which may overhang the margins. */
    private val room: Int,
    private val align: MenuAlign,
    private val onPositioned: (TransformOrigin) -> Unit,
) : PopupPositionProvider {
    override fun calculatePosition(
        anchorBounds: IntRect,
        windowSize: IntSize,
        layoutDirection: LayoutDirection,
        popupContentSize: IntSize,
    ): IntOffset {
        // The popup is the card plus its shadow room on every side; place the card itself.
        val cardWidth = popupContentSize.width - room * 2
        val cardHeight = popupContentSize.height - room * 2

        val rtl = layoutDirection == LayoutDirection.Rtl
        val preferredX = when (align) {
            MenuAlign.Center -> (anchorBounds.left + anchorBounds.right - cardWidth) / 2
            MenuAlign.End -> if (rtl) anchorBounds.left else anchorBounds.right - cardWidth
            MenuAlign.Start -> if (rtl) anchorBounds.right - cardWidth else anchorBounds.left
        }
        val x = preferredX.coerceIn(margin, (windowSize.width - margin - cardWidth).coerceAtLeast(margin))

        val below = anchorBounds.bottom + gap
        val above = anchorBounds.top - gap - cardHeight
        val y = when {
            below + cardHeight <= windowSize.height - margin -> below
            above >= margin -> above
            else -> below.coerceAtMost((windowSize.height - margin - cardHeight).coerceAtLeast(margin))
        }

        // Grow out of the anchor's middle, from the edge nearest it.
        val anchorCenter = (anchorBounds.left + anchorBounds.right) / 2f
        onPositioned(
            TransformOrigin(
                pivotFractionX = if (cardWidth > 0) ((anchorCenter - x) / cardWidth).coerceIn(0f, 1f) else 0.5f,
                pivotFractionY = if (y >= anchorBounds.bottom) 0f else 1f,
            ),
        )
        return IntOffset(x - room, y - room)
    }
}

/**
 * Two-option pickers: the selected option in the accent blue with white text, the other white,
 * so the current choice reads at a glance (Material's default only tints it a light grey).
 */
@Composable
internal fun typeCarrierSegmentedColors(): SegmentedButtonColors =
    SegmentedButtonDefaults.colors(
        activeContainerColor = MaterialTheme.colorScheme.primary,
        activeContentColor = Color.White,
        activeBorderColor = MaterialTheme.colorScheme.primary,
        inactiveContainerColor = MaterialTheme.colorScheme.surface,
        inactiveContentColor = MaterialTheme.colorScheme.onSurface,
        inactiveBorderColor = MaterialTheme.colorScheme.outlineVariant,
    )
