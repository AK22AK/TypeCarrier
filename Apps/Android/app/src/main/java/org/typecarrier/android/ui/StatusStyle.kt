package org.typecarrier.android.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Cancel
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.Error
import androidx.compose.material.icons.automirrored.filled.Help
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.foundation.layout.Box
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import org.typecarrier.android.viewmodel.AndroidSelfCheckSeverity

/**
 * The one set of status levels every screen uses, mirroring `StatusStyle.swift` on iOS and macOS
 * (same colors: soft green, blue and orange, and the iOS system red for errors).
 *
 * - Ok: working (connected, check passed). Green check mark.
 * - InProgress: searching, connecting, queued, sending. Blue dot or spinner.
 * - Info: neutral explanation. Secondary text, no color.
 * - Warning: did not work this time but can be retried, or only partly works. Orange mark; the
 *   explanation goes in a [StatusNote] without its own icon or a second retry button.
 * - Error: nothing works until the person deals with it, or the input is not allowed. Red.
 *
 * Orange is only for warnings, never for something still in progress.
 */
enum class StatusLevel(val color: Color) {
    // Soft by default, the same values as StatusStyle.swift; only Error keeps the system red.
    Ok(Color(0xFF52B86E)),
    InProgress(Color(0xFF5B9BE6)),
    Info(Color(0xFF6C6C70)),
    Warning(Color(0xFFED993D)),
    Error(Color(0xFFFF3B30)),
    ;

    /** The filled circle mark next to a status, or null where the level has none. */
    val icon: ImageVector?
        get() = when (this) {
            Ok -> Icons.Default.CheckCircle
            Warning -> Icons.Default.Error
            Error -> Icons.Default.Cancel
            InProgress, Info -> null
        }
}

/** [StatusLevel.color], except that the neutral level follows light and dark like other secondary text. */
val StatusLevel.themedColor: Color
    @Composable get() = if (this == StatusLevel.Info) MaterialTheme.colorScheme.onSurfaceVariant else color

val AndroidSelfCheckSeverity.statusLevel: StatusLevel
    get() = when (this) {
        AndroidSelfCheckSeverity.Ok -> StatusLevel.Ok
        AndroidSelfCheckSeverity.Warning -> StatusLevel.Warning
        AndroidSelfCheckSeverity.Blocking -> StatusLevel.Error
        AndroidSelfCheckSeverity.Unknown -> StatusLevel.Info
    }

val AndroidSelfCheckSeverity.icon: ImageVector
    get() = statusLevel.icon ?: Icons.AutoMirrored.Filled.Help

/**
 * The mark for a status, in its level's color: the filled circle icon, or for in-progress a small
 * dot (as on iOS and macOS). Info has no mark.
 */
@Composable
fun StatusMark(level: StatusLevel, size: Dp = 18.dp, modifier: Modifier = Modifier) {
    val icon = level.icon
    if (icon != null) {
        Icon(icon, contentDescription = null, tint = level.color, modifier = modifier.size(size))
    } else if (level == StatusLevel.InProgress) {
        Box(modifier = modifier.size(size), contentAlignment = Alignment.Center) {
            Box(modifier = Modifier.size(size / 2).background(level.color, CircleShape))
        }
    }
}

/**
 * The explanation under a status that already shows its mark: one line, at most two, left
 * aligned, in the level's color on a light tint of it. No icon and no button: the status above
 * carries the mark and the action.
 */
@Composable
fun StatusNote(text: String, level: StatusLevel = StatusLevel.Warning, modifier: Modifier = Modifier) {
    Text(
        text,
        style = MaterialTheme.typography.bodyMedium,
        color = level.themedColor,
        maxLines = 2,
        overflow = TextOverflow.Ellipsis,
        modifier = modifier
            .fillMaxWidth()
            .background(level.themedColor.copy(alpha = 0.12f), RoundedCornerShape(16.dp))
            .padding(horizontal = 14.dp, vertical = 10.dp),
    )
}
