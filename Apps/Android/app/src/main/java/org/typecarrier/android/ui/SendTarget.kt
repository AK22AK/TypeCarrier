package org.typecarrier.android.ui

import androidx.compose.animation.animateContentSize
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.AddCircle
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.ChevronRight
import androidx.compose.material.icons.filled.KeyboardArrowDown
import androidx.compose.material.icons.filled.Lock
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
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
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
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
import org.typecarrier.android.viewmodel.AndroidPairingOffer
import org.typecarrier.android.viewmodel.announcesNewReceivers
import org.typecarrier.android.viewmodel.deliveryTarget
import org.typecarrier.android.viewmodel.nearbyUnpairedMacs
import org.typecarrier.android.viewmodel.newNearbyMacs
import org.typecarrier.android.viewmodel.pairingOffer

/**
 * The send target as one full-width capsule, like iOS: the device on the leading edge, the Mac's
 * front app (or 已锁屏) on the trailing edge. With two or more computers connected, tapping it opens
 * the device menu; the app is only information and can't be picked.
 *
 * One box for the whole connection: a new computer nearby adds a line under the target rather than
 * a mark on it, and without a connection the capsule offers the computer to pair with instead.
 */
@Composable
internal fun TargetCapsule(
    state: AndroidComposerUiState,
    pickerOpen: Boolean,
    onOpenPicker: () -> Unit,
    onDismissPicker: () -> Unit,
    onSelectMac: (MacService) -> Unit,
    onAcknowledgeNearby: () -> Unit,
    onOpenPairing: () -> Unit,
    modifier: Modifier = Modifier,
) {
    state.pairingOffer?.let { offer ->
        PairingOfferCapsule(state, offer, onOpenPairing, modifier)
        return
    }
    val showsPicker = state.connectedMacs.size >= 2
    // Tappable whenever a computer is connected, like the folded header button: the menu shows the
    // full device and app names the capsule may shorten, and switches when there are several.
    val opensMenu = state.connectionStatus == AndroidConnectionStatus.Connected
    Box(modifier = modifier.fillMaxWidth()) {
        // White on the grey page with a light shadow, like the editor card and the iOS glass capsule.
        Surface(
            shape = CapsuleShape,
            color = MaterialTheme.colorScheme.surface,
            shadowElevation = 2.dp,
            modifier = Modifier
                .fillMaxWidth()
                .clip(CapsuleShape)
                .then(
                    if (opensMenu) {
                        Modifier.clickable(onClickLabel = if (showsPicker) "切换已连接的设备" else "查看完整的设备名和应用名") { onOpenPicker() }
                    } else {
                        Modifier
                    },
                ),
        ) {
            Column(modifier = Modifier.animateContentSize(tween(250)).padding(horizontal = 14.dp)) {
                Box(modifier = Modifier.height(CapsuleHeight), contentAlignment = Alignment.CenterStart) {
                    TargetCapsuleRow(state, showsChevron = showsPicker)
                }
                if (state.announcesNewReceivers) {
                    HorizontalDivider(color = MaterialTheme.colorScheme.outlineVariant)
                    NewReceiverRow(state)
                }
            }
        }
        TargetPickerMenu(
            state = state,
            expanded = pickerOpen && opensMenu,
            onDismiss = onDismissPicker,
            onSelectMac = onSelectMac,
            onAcknowledgeNearby = onAcknowledgeNearby,
            onOpenPairing = onOpenPairing,
        )
    }
}

private val CapsuleHeight = 40.dp

/** Half the one-line height, so one line is a capsule and two keep the same corners. */
private val CapsuleShape = RoundedCornerShape(CapsuleHeight / 2)

@Composable
private fun NewReceiverRow(state: AndroidComposerUiState) {
    val color = MaterialTheme.colorScheme.onSurfaceVariant
    Row(
        modifier = Modifier.fillMaxWidth().height(36.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        NewReceiverMark()
        Text(
            nearbyTitle(state),
            style = MaterialTheme.typography.bodyMedium,
            color = color,
            maxLines = 1,
            overflow = TextOverflow.MiddleEllipsis,
            modifier = Modifier.weight(1f),
        )
        // Down, like the device picker's: it opens the menu, not a page.
        Icon(Icons.Default.KeyboardArrowDown, contentDescription = null, tint = color, modifier = Modifier.size(18.dp))
    }
}

/** The size of the status mark it sits under. */
@Composable
private fun NewReceiverMark() {
    Icon(Icons.Default.AddCircle, contentDescription = null, tint = StatusLevel.InProgress.color, modifier = Modifier.size(18.dp))
}

private fun nearbyTitle(state: AndroidComposerUiState): String {
    val new = state.newNearbyMacs
    val nearby = state.nearbyUnpairedMacs
    return when {
        new.size == 1 -> CarrierCopy.Sender.nearbyOne(new.single().name)
        new.size > 1 -> CarrierCopy.Sender.nearbyMany("${new.size}")
        nearby.size == 1 -> nearby.single().name
        else -> CarrierCopy.Sender.nearbyKnownMany("${nearby.size}")
    }
}

/**
 * The capsule while nothing is connected and there is something to pair: the computer itself (or
 * how many), or 未找到设备 on a phone that never paired, with the action on the trailing edge.
 */
@Composable
private fun PairingOfferCapsule(state: AndroidComposerUiState, offer: AndroidPairingOffer, onOpen: () -> Unit, modifier: Modifier) {
    val style = MaterialTheme.typography.bodyLarge.copy(fontWeight = FontWeight.Medium)
    val accent = MaterialTheme.colorScheme.primary
    Surface(
        shape = CapsuleShape,
        color = MaterialTheme.colorScheme.surface,
        shadowElevation = 2.dp,
        modifier = modifier
            .fillMaxWidth()
            .height(CapsuleHeight)
            .clip(CapsuleShape)
            .clickable(role = Role.Button, onClick = onOpen),
    ) {
        Row(
            modifier = Modifier.padding(start = 14.dp, end = 10.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            val title = when (offer) {
                is AndroidPairingOffer.Nearby -> {
                    Icon(AppIcons.Device, contentDescription = null, modifier = Modifier.size(18.dp))
                    offer.macs.singleOrNull()?.name ?: CarrierCopy.Sender.nearbyMany("${offer.macs.size}")
                }
                AndroidPairingOffer.ConnectionsPage -> {
                    ConnectionStatusMark(state.connectionStatus, isWarning = showsConnectionWarning(state))
                    connectionDisplayText(state)
                }
            }
            Text(
                title,
                style = style,
                color = MaterialTheme.colorScheme.onSurface,
                maxLines = 1,
                overflow = TextOverflow.MiddleEllipsis,
                modifier = Modifier.weight(1f),
            )
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(
                    if (offer == AndroidPairingOffer.ConnectionsPage) CarrierCopy.Sender.nearbyOpenPairing else CarrierCopy.Sender.nearbyPair,
                    style = style,
                    color = accent,
                    maxLines = 1,
                )
                Icon(Icons.Default.ChevronRight, contentDescription = null, tint = accent, modifier = Modifier.size(20.dp))
            }
        }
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

/**
 * The send confirmation's line under the device: its front app, or that it is locked unless the
 * reason line already says so. Nothing before the receiver reports one.
 */
@Composable
internal fun ConfirmationAppLine(target: CarrierDeliveryTarget?, wontLandReason: CarrierDeliveryTarget.State?, modifier: Modifier = Modifier) {
    if (target == null || target.displayName.isEmpty()) return
    if (target.state == CarrierDeliveryTarget.State.Locked && wontLandReason == target.state) return
    Row(modifier, verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
        TargetAppMark(target, size = 20.dp)
        Text(
            target.displayName,
            style = MaterialTheme.typography.bodyLarge,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
        )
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
    onOpenPicker: () -> Unit,
) {
    val target = state.deliveryTarget
    val ring = MaterialTheme.colorScheme.surface
    Box {
        HeaderActionButton(onClick = onOpenPicker) {
            Icon(AppIcons.Device, contentDescription = "发送目标", modifier = Modifier.size(HeaderIconSize))
        }
        // Outside the button, which clips to its shape: the badge hangs off the icon's bottom-end
        // corner, ringed in the pill's colour: a 1dp gap all round, like iOS, with the corner
        // following the 13dp badge's.
        val iconEnd = (HeaderButtonWidth + HeaderIconSize) / 2
        val iconBottom = (HeaderButtonHeight + HeaderIconSize) / 2
        Box(
            modifier = Modifier
                .offset(x = iconEnd + 4.5.dp - 15.dp, y = iconBottom + 3.5.dp - 15.dp)
                .size(15.dp)
                .background(ring, RoundedCornerShape(13.dp * 0.28f + 1.dp)),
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
        // No room for words here: an 8dp dot on the icon's top-end corner, ringed like the badge.
        if (state.announcesNewReceivers) {
            val iconTop = (HeaderButtonHeight - HeaderIconSize) / 2
            Box(
                modifier = Modifier
                    .offset(x = iconEnd + 2.dp - 8.dp, y = iconTop - 1.dp)
                    .size(10.dp)
                    .background(ring, CircleShape)
                    .padding(1.dp)
                    .background(StatusLevel.InProgress.color, CircleShape)
                    .semantics { contentDescription = nearbyTitle(state) },
            )
        }
    }
}

/**
 * One row per connected computer, the selected one checked and bold with 粘贴到 [badge] app under
 * it. Sized to the longest name so names rarely wrap, as on iOS. Computers that can be paired come
 * last.
 */
@Composable
internal fun TargetPickerMenu(
    state: AndroidComposerUiState,
    expanded: Boolean,
    onDismiss: () -> Unit,
    onSelectMac: (MacService) -> Unit,
    onAcknowledgeNearby: () -> Unit,
    onOpenPairing: () -> Unit,
    align: MenuAlign = MenuAlign.Center,
) {
    val peers = state.connectedMacs.ifEmpty { listOfNotNull(state.selectedMac) }
    // Not focusable, like the 更多 menu: a focusable popup takes focus from the editor, the
    // keyboard drops and the header changes size under the open menu.
    TypeCarrierMenu(
        expanded = expanded && peers.isNotEmpty(),
        onDismissRequest = onDismiss,
        modifier = Modifier.widthIn(min = 220.dp),
        align = align,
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
        if (state.nearbyUnpairedMacs.isNotEmpty()) {
            HorizontalDivider(modifier = Modifier.padding(top = 4.dp), color = MaterialTheme.colorScheme.outlineVariant)
            NearbyMenuRow(
                state = state,
                onAcknowledge = onAcknowledgeNearby,
                onPair = {
                    onDismiss()
                    onOpenPairing()
                },
            )
        }
    }
}

/**
 * New computers are announced until the person says so, which leaves the menu open; afterwards the
 * row is only a quiet way to the connections page.
 */
@Composable
private fun NearbyMenuRow(state: AndroidComposerUiState, onAcknowledge: () -> Unit, onPair: () -> Unit) {
    val style = MaterialTheme.typography.bodyLarge
    val secondary = MaterialTheme.colorScheme.onSurfaceVariant
    val accent = MaterialTheme.colorScheme.primary
    if (state.newNearbyMacs.isEmpty()) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .clickable(role = Role.Button, onClick = onPair)
                .padding(horizontal = 20.dp, vertical = 12.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            Text(
                nearbyTitle(state),
                style = style,
                color = secondary,
                maxLines = 1,
                overflow = TextOverflow.MiddleEllipsis,
                modifier = Modifier.weight(1f),
            )
            Text(CarrierCopy.Sender.nearbyPair, style = style, color = accent)
        }
        return
    }
    Row(
        modifier = Modifier.padding(start = 12.dp, end = 20.dp, top = 12.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Box(modifier = Modifier.size(20.dp), contentAlignment = Alignment.Center) { NewReceiverMark() }
        Text(nearbyTitle(state), style = style, maxLines = 2, overflow = TextOverflow.Ellipsis)
    }
    Row(modifier = Modifier.fillMaxWidth().padding(end = 8.dp)) {
        Spacer(modifier = Modifier.weight(1f))
        NearbyMenuAction(CarrierCopy.Sender.nearbyAcknowledge, secondary, FontWeight.Normal, onAcknowledge)
        NearbyMenuAction(CarrierCopy.Sender.nearbyPair, accent, FontWeight.SemiBold, onPair)
    }
}

/** 48dp tall, so the two actions are easy to hit side by side. */
@Composable
private fun NearbyMenuAction(text: String, color: Color, weight: FontWeight, onClick: () -> Unit) {
    Box(
        modifier = Modifier
            .clip(RoundedCornerShape(12.dp))
            .clickable(role = Role.Button, onClick = onClick)
            .height(48.dp)
            .padding(horizontal = 12.dp),
        contentAlignment = Alignment.Center,
    ) {
        Text(text, style = MaterialTheme.typography.bodyLarge, color = color, fontWeight = weight)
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
