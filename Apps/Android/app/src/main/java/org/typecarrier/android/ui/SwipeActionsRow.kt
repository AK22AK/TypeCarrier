package org.typecarrier.android.ui

import androidx.compose.animation.core.animate
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.Orientation
import androidx.compose.foundation.gestures.draggable
import androidx.compose.foundation.gestures.rememberDraggableState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.layout.layout
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import kotlin.math.roundToInt
import org.typecarrier.android.domain.SwipeActionsTarget

/** One action behind a row. */
internal class SwipeAction(val title: String, val icon: ImageVector, val color: Color, val onClick: () -> Unit)

private val ActionWidth = 84.dp
private val FlingVelocity = 300.dp

/**
 * Same as iOS: swiping toward the start shows [action] and then [last] at the end; pulling the row
 * most of the way runs [last] (see [SwipeActionsTarget]). One row is open at a time: [isOpen]
 * belongs to the list, [onOpenChange] tells it.
 */
@Composable
internal fun SwipeActionsRow(
    action: SwipeAction,
    last: SwipeAction,
    isOpen: Boolean,
    onOpenChange: (Boolean) -> Unit,
    modifier: Modifier = Modifier,
    content: @Composable () -> Unit,
) {
    val density = LocalDensity.current
    val actionsWidth = with(density) { (ActionWidth * 2).toPx() }
    val flingVelocity = with(density) { FlingVelocity.toPx() }
    var rowWidth by remember { mutableFloatStateOf(0f) }
    // How far the row is pulled toward the start.
    var revealed by remember { mutableFloatStateOf(0f) }
    var isDragging by remember { mutableStateOf(false) }
    // Only while moved: at rest the colors would show through at the rounded corners.
    val showsActions by remember { derivedStateOf { revealed > 0f } }
    // Letting go now runs the last action, so it alone is shown.
    val isThrough by remember { derivedStateOf { SwipeActionsTarget.isThrough(revealed, rowWidth) } }
    val currentOnOpenChange by rememberUpdatedState(onOpenChange)
    val currentLast by rememberUpdatedState(last)

    // Another row opened, the list scrolled, or an action ran.
    LaunchedEffect(isOpen) {
        if (!isOpen && !isDragging && revealed > 0f) animate(revealed, 0f) { value, _ -> revealed = value }
    }

    Box(
        modifier = modifier
            .clipToBounds()
            .onSizeChanged { rowWidth = it.width.toFloat() }
            .draggable(
                state = rememberDraggableState { revealed = (revealed - it).coerceIn(0f, rowWidth) },
                orientation = Orientation.Horizontal,
                onDragStarted = { isDragging = true },
                onDragStopped = { velocity ->
                    isDragging = false
                    val target = SwipeActionsTarget.onRelease(revealed, -velocity, rowWidth, actionsWidth, flingVelocity)
                    currentOnOpenChange(target == SwipeActionsTarget.Open)
                    val end = when (target) {
                        SwipeActionsTarget.Closed -> 0f
                        SwipeActionsTarget.Open -> actionsWidth
                        SwipeActionsTarget.Through -> rowWidth
                    }
                    animate(revealed, end) { value, _ -> revealed = value }
                    if (target == SwipeActionsTarget.Through) currentLast.onClick()
                },
            ),
    ) {
        if (showsActions) {
            // The last action sits at the end and grows once the row is pulled past both.
            SwipeActionTile(
                last,
                onClick = last.onClick,
                modifier = Modifier.matchParentSize().placeAtEnd(
                    width = { if (isThrough) revealed else maxOf(actionsWidth / 2, revealed - actionsWidth / 2) },
                    fromEnd = { 0f },
                ),
            )
            if (!isThrough) {
                SwipeActionTile(
                    action,
                    onClick = {
                        onOpenChange(false)
                        action.onClick()
                    },
                    modifier = Modifier.matchParentSize().placeAtEnd(
                        width = { actionsWidth / 2 },
                        fromEnd = { maxOf(actionsWidth / 2, revealed - actionsWidth / 2) },
                    ),
                )
            }
        }
        Box(modifier = Modifier.offset { IntOffset(-revealed.roundToInt(), 0) }) {
            content()
            // A tap on an open row closes it instead of opening the record.
            if (isOpen) {
                Box(
                    Modifier
                        .matchParentSize()
                        .clickable(interactionSource = null, indication = null) { onOpenChange(false) },
                )
            }
        }
    }
}

/** Reads the drag while laying out, so a drag does not recompose the row. */
private fun Modifier.placeAtEnd(width: () -> Float, fromEnd: () -> Float): Modifier = layout { measurable, constraints ->
    val tileWidth = width().roundToInt().coerceIn(0, constraints.maxWidth)
    val placeable = measurable.measure(Constraints.fixed(tileWidth, constraints.maxHeight))
    layout(constraints.maxWidth, constraints.maxHeight) {
        placeable.placeRelative(constraints.maxWidth - tileWidth - fromEnd().roundToInt(), 0)
    }
}

@Composable
private fun SwipeActionTile(action: SwipeAction, onClick: () -> Unit, modifier: Modifier) {
    Box(modifier = modifier.background(action.color).clickable(onClick = onClick), contentAlignment = Alignment.Center) {
        Column(
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(4.dp),
            modifier = Modifier.padding(horizontal = 4.dp),
        ) {
            Icon(action.icon, contentDescription = null, tint = Color.White, modifier = Modifier.size(20.dp))
            Text(action.title, color = Color.White, style = MaterialTheme.typography.labelMedium, maxLines = 1)
        }
    }
}
