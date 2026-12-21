package org.typecarrier.android.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.KeyboardArrowDown
import androidx.compose.material.icons.filled.Lock
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.Layout
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.PlatformTextStyle
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.LineHeightStyle
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import org.typecarrier.android.copy.CarrierCopy
import org.typecarrier.android.protocol.CarrierDeliveryTarget
import org.typecarrier.android.transport.MacService
import org.typecarrier.android.viewmodel.AndroidComposerUiState
import org.typecarrier.android.viewmodel.AndroidConnectionStatus
import org.typecarrier.android.viewmodel.deliveryTarget

/**
 * The send target as one full-width capsule, like iOS: the device on the leading edge, the Mac's
 * front app (or 已锁屏) on the trailing edge. With two or more computers connected, tapping it opens
 * the device menu; the app is only information and can't be picked.
 */
@Composable
internal fun TargetCapsule(
    state: AndroidComposerUiState,
    pickerOpen: Boolean,
    onOpenPicker: () -> Unit,
    onDismissPicker: () -> Unit,
    onSelectMac: (MacService) -> Unit,
    modifier: Modifier = Modifier,
) {
    val showsPicker = state.connectedMacs.size >= 2
    // Tappable whenever a computer is connected, like the folded header button: the menu shows the
    // full device and app names the capsule may shorten, and switches when there are several.
    val opensMenu = state.connectionStatus == AndroidConnectionStatus.Connected
    Box(modifier = modifier.fillMaxWidth()) {
        // White on the grey page with a light shadow, like the editor card and the iOS glass capsule.
        Surface(
            shape = CircleShape,
            color = MaterialTheme.colorScheme.surface,
            shadowElevation = 2.dp,
            modifier = Modifier
                .fillMaxWidth()
                .height(40.dp)
                .clip(CircleShape)
                .then(
                    if (opensMenu) {
                        Modifier.clickable(onClickLabel = if (showsPicker) "切换已连接的设备" else "查看完整的设备名和应用名") { onOpenPicker() }
                    } else {
                        Modifier
                    },
                ),
        ) {
            Box(contentAlignment = Alignment.CenterStart) {
                TargetCapsuleRow(state, showsChevron = showsPicker, modifier = Modifier.padding(horizontal = 14.dp))
            }
        }
        TargetPickerMenu(
            state = state,
            expanded = pickerOpen && opensMenu,
            onDismiss = onDismissPicker,
            onSelectMac = onSelectMac,
        )
    }
}

@Composable
private fun TargetCapsuleRow(state: AndroidComposerUiState, showsChevron: Boolean, modifier: Modifier = Modifier) {
    val target = state.deliveryTarget
    val style = MaterialTheme.typography.bodyLarge.copy(fontWeight = FontWeight.Medium)
    val color = MaterialTheme.colorScheme.onSurfaceVariant
    TargetSplitLayout(spacing = 12.dp, modifier = modifier.fillMaxWidth()) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            ConnectionStatusMark(state.connectionStatus, isWarning = showsConnectionWarning(state))
            Text(
                connectionDisplayText(state),
                style = style,
                color = MaterialTheme.colorScheme.onSurface,
                maxLines = 1,
                overflow = TextOverflow.MiddleEllipsis,
                modifier = Modifier.weight(1f, fill = false),
            )
            if (showsChevron) {
                Icon(Icons.Default.KeyboardArrowDown, contentDescription = null, tint = color, modifier = Modifier.size(18.dp))
            }
        }
        if (target != null) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                TargetAppMark(target, size = 18.dp)
                Text(
                    target.displayName,
                    style = style,
                    color = color,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.weight(1f, fill = false),
                )
            }
        }
    }
}

/** The app's badge, or a lock while the Mac's screen is locked. */
@Composable
private fun TargetAppMark(target: CarrierDeliveryTarget, size: Dp) {
    if (target.state == CarrierDeliveryTarget.State.Locked) {
        Icon(Icons.Default.Lock, contentDescription = null, tint = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.size(size * 0.8f))
    } else {
        TargetAppBadge(target.appName.orEmpty(), size)
    }
}

private val CarrierDeliveryTarget.displayName: String
    get() = if (state == CarrierDeliveryTarget.State.Locked) CarrierCopy.Sender.targetLocked else appName.orEmpty()

/**
 * The header button the capsule folds into while typing: a computer whose corner shows the app's
 * first letter, a lock, or the connection mark before the Mac has reported an app. Tapping it
 * opens the device menu, which also says where the text will be pasted; the header hangs that
 * menu from its whole button pill.
 */
@Composable
internal fun TargetHeaderButton(
    state: AndroidComposerUiState,
    pickerOpen: Boolean,
    onOpenPicker: () -> Unit,
    onDismissPicker: () -> Unit,
    onSelectMac: (MacService) -> Unit,
) {
    val target = state.deliveryTarget
    val ring = MaterialTheme.colorScheme.background
    Box {
        IconButton(onClick = onOpenPicker, modifier = Modifier.size(44.dp)) {
            Icon(AppIcons.Device, contentDescription = "发送目标")
        }
        // Outside the button, which clips to its circle: the badge hangs off the icon's bottom-end
        // corner (the 24dp icon spans 10..34dp of the 44dp button), ringed in the page colour.
        Box(
            modifier = Modifier
                .offset(x = 34.dp + 5.dp - 16.dp, y = 34.dp + 4.dp - 16.dp)
                .size(16.dp)
                .background(ring, RoundedCornerShape(6.dp)),
            contentAlignment = Alignment.Center,
        ) {
            when {
                target?.state == CarrierDeliveryTarget.State.Locked -> Box(
                    modifier = Modifier
                        .size(13.dp)
                        .clip(CircleShape)
                        .background(MaterialTheme.colorScheme.surfaceContainerHighest),
                    contentAlignment = Alignment.Center,
                ) {
                    Icon(Icons.Default.Lock, contentDescription = null, modifier = Modifier.size(9.dp))
                }
                target != null -> TargetAppBadge(target.appName.orEmpty(), 13.dp)
                else -> ConnectionStatusMark(state.connectionStatus, isWarning = showsConnectionWarning(state))
            }
        }
        TargetPickerMenu(state = state, expanded = pickerOpen, onDismiss = onDismissPicker, onSelectMac = onSelectMac)
    }
}

/**
 * One row per connected computer, the selected one checked and bold with 粘贴到 [badge] app under
 * it. Sized to the longest name so names rarely wrap, as on iOS.
 */
@Composable
private fun TargetPickerMenu(
    state: AndroidComposerUiState,
    expanded: Boolean,
    onDismiss: () -> Unit,
    onSelectMac: (MacService) -> Unit,
) {
    val peers = state.connectedMacs.ifEmpty { listOfNotNull(state.selectedMac) }
    val maxWidth = LocalConfiguration.current.screenWidthDp.dp - 40.dp
    // Not focusable, like the 更多 menu: a focusable popup takes focus from the editor, the
    // keyboard drops and the header changes size under the open menu.
    DropdownMenu(
        expanded = expanded && peers.isNotEmpty(),
        onDismissRequest = onDismiss,
        modifier = Modifier.widthIn(min = 220.dp, max = maxWidth),
        properties = androidx.compose.ui.window.PopupProperties(focusable = false),
    ) {
        peers.forEach { mac ->
            val selected = mac.id == state.selectedMac?.id
            // A plain row rather than DropdownMenuItem, which caps itself at 280dp and would wrap
            // a long device name the menu has room for.
            Row(
                modifier = Modifier
                    .clickable {
                        onDismiss()
                        if (!selected) onSelectMac(mac)
                    }
                    .padding(start = 12.dp, end = 20.dp, top = 10.dp, bottom = 10.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                Icon(
                    Icons.Default.Check,
                    contentDescription = null,
                    tint = MaterialTheme.colorScheme.primary,
                    modifier = Modifier
                        .size(20.dp)
                        .alpha(if (selected) 1f else 0f),
                )
                Column(verticalArrangement = Arrangement.spacedBy(3.dp)) {
                    Text(
                        mac.name,
                        style = MaterialTheme.typography.bodyLarge,
                        fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Normal,
                        maxLines = 2,
                        overflow = TextOverflow.Ellipsis,
                    )
                    val target = state.deliveryTarget
                    if (selected && target != null) TargetPasteLine(target)
                }
            }
        }
    }
}

/** 粘贴到 [badge] app, or the lock and 已锁屏; matches the Mac's own "粘贴到 [图标] 某应用". */
@Composable
private fun TargetPasteLine(target: CarrierDeliveryTarget) {
    val style = MaterialTheme.typography.bodyMedium
    val color = MaterialTheme.colorScheme.onSurfaceVariant
    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
        if (target.state != CarrierDeliveryTarget.State.Locked) Text(CarrierCopy.Sender.targetPasteInto, style = style, color = color)
        TargetAppMark(target, size = 18.dp)
        Text(target.displayName, style = style, color = color, maxLines = 1, overflow = TextOverflow.Ellipsis)
    }
}

/**
 * The app's first letter on a soft tile whose hue comes from the name, until the Mac sends real
 * icons. Same hues and rule as iOS, so one app looks the same on both phones.
 */
@Composable
internal fun TargetAppBadge(name: String, size: Dp) {
    val hues = listOf(0.58f, 0.47f, 0.36f, 0.08f, 0.95f, 0.75f, 0.66f)
    val hue = hues[name.codePoints().sum().mod(hues.size)]
    val letter = if (name.isEmpty()) "" else String(Character.toChars(name.codePointAt(0))).uppercase()
    val fontSize = with(LocalDensity.current) { (size * 0.6f).toSp() }
    Box(
        modifier = Modifier
            .size(size)
            .background(Color.hsv(hue * 360f, 0.42f, 0.78f), RoundedCornerShape(size * 0.28f)),
        contentAlignment = Alignment.Center,
    ) {
        // Without font padding and with the line trimmed to the glyph, so the letter (CJK above
        // all) sits in the middle of the tile rather than low.
        Text(
            letter,
            color = Color.White,
            maxLines = 1,
            style = TextStyle(
                fontSize = fontSize,
                fontWeight = FontWeight.Bold,
                lineHeight = fontSize,
                platformStyle = PlatformTextStyle(includeFontPadding = false),
                lineHeightStyle = LineHeightStyle(alignment = LineHeightStyle.Alignment.Center, trim = LineHeightStyle.Trim.Both),
            ),
        )
    }
}

/**
 * Lays out the capsule: the device on the leading edge, the app on the trailing edge. Whichever
 * name is short keeps its full width and the other takes the rest; when both are long the device
 * gets 55% and the app 45%, so neither collapses to a stub. Same rule as iOS.
 */
@Composable
private fun TargetSplitLayout(spacing: Dp, modifier: Modifier = Modifier, content: @Composable () -> Unit) {
    Layout(content = content, modifier = modifier) { measurables, constraints ->
        val total = constraints.maxWidth
        val loose = Constraints(maxHeight = constraints.maxHeight)
        if (measurables.size < 2) {
            val device = measurables.firstOrNull()?.measure(loose.copy(maxWidth = total))
            val height = device?.height ?: 0
            return@Layout layout(total, height) { device?.place(0, 0) }
        }
        val gap = spacing.roundToPx()
        val available = (total - gap).coerceAtLeast(0)
        val deviceIdeal = measurables[0].maxIntrinsicWidth(constraints.maxHeight)
        val appIdeal = measurables[1].maxIntrinsicWidth(constraints.maxHeight)
        val deviceShare = (available * 0.55f).toInt()
        val (deviceWidth, appWidth) = when {
            deviceIdeal + appIdeal <= available -> deviceIdeal to appIdeal
            appIdeal <= available - deviceShare -> (available - appIdeal) to appIdeal
            deviceIdeal <= deviceShare -> deviceIdeal to (available - deviceIdeal)
            else -> deviceShare to (available - deviceShare)
        }
        val device = measurables[0].measure(loose.copy(maxWidth = deviceWidth))
        val app = measurables[1].measure(loose.copy(maxWidth = appWidth))
        val height = maxOf(device.height, app.height)
        layout(total, height) {
            device.place(0, (height - device.height) / 2)
            app.place(total - app.width, (height - app.height) / 2)
        }
    }
}
