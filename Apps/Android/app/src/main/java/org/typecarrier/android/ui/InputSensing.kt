package org.typecarrier.android.ui

import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.scaleIn
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Error
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.BlendMode
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.CompositingStrategy
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.unit.dp
import org.typecarrier.android.copy.CarrierCopy
import org.typecarrier.android.protocol.CarrierDeliveryTarget
import org.typecarrier.android.viewmodel.AndroidSendReadiness

val AndroidSendReadiness.color: Color
    get() = when (this) {
        AndroidSendReadiness.WillLand -> StatusLevel.Ok.color
        AndroidSendReadiness.Unsure -> StatusLevel.Warning.color
        AndroidSendReadiness.WontLand -> StatusLevel.Error.color
    }

/** Why a send would not land, as the confirmation dialog says it under its title. */
fun CarrierDeliveryTarget.State.wontLandMessage(): String? = when (this) {
    CarrierDeliveryTarget.State.Locked -> CarrierCopy.Sender.sendHoldLocked
    CarrierDeliveryTarget.State.SecureField -> CarrierCopy.Sender.sendHoldSecureField
    CarrierDeliveryTarget.State.NotEditable -> CarrierCopy.Sender.sendHoldNotEditable
    CarrierDeliveryTarget.State.Editable, CarrierDeliveryTarget.State.Unknown -> null
}

/**
 * The send button's icon, also shown in the settings legend; same as iOS `SendReadinessIcon`. Each
 * state has its own shape, not only its own color: a green paper plane, a plain one with an orange
 * dot, or a red "!" in its place. Unsure is common and the send goes ahead, so it stays the lightest.
 */
@Composable
fun SendReadinessIcon(readiness: AndroidSendReadiness?) {
    AnimatedContent(
        targetState = readiness,
        transitionSpec = { (fadeIn() + scaleIn(initialScale = 0.8f)) togetherWith fadeOut() },
        contentAlignment = Alignment.Center,
        label = "sendReadiness",
    ) { shown ->
        Box(contentAlignment = Alignment.Center, modifier = Modifier.size(24.dp)) {
            when (shown) {
                AndroidSendReadiness.WontLand ->
                    Icon(Icons.Filled.Error, contentDescription = null, tint = shown.color, modifier = Modifier.size(22.dp))
                AndroidSendReadiness.Unsure ->
                    Icon(AppIcons.Send, contentDescription = null, modifier = Modifier.size(20.dp).unsureDot(shown.color))
                AndroidSendReadiness.WillLand ->
                    Icon(AppIcons.Send, contentDescription = null, tint = shown.color, modifier = Modifier.size(20.dp))
                null -> Icon(AppIcons.Send, contentDescription = null, modifier = Modifier.size(20.dp))
            }
        }
    }
}

/** A dot at the lower right, with a gap cut out of the icon around it so the two don't touch. */
private fun Modifier.unsureDot(color: Color): Modifier = this
    .graphicsLayer(compositingStrategy = CompositingStrategy.Offscreen)
    .drawWithContent {
        drawContent()
        val radius = 3.5.dp.toPx()
        val center = Offset(size.width - radius, size.height - radius)
        drawCircle(Color.Black, radius = radius + 1.5.dp.toPx(), center = center, blendMode = BlendMode.Clear)
        drawCircle(color, radius = radius, center = center)
    }

/** The red reason line under the confirmation dialog's title. */
@Composable
fun WontLandReasonLine(message: String) {
    Row(
        horizontalArrangement = Arrangement.spacedBy(6.dp),
        verticalAlignment = Alignment.CenterVertically,
        modifier = Modifier.padding(top = 4.dp),
    ) {
        Icon(Icons.Filled.Error, contentDescription = null, tint = AndroidSendReadiness.WontLand.color, modifier = Modifier.size(18.dp))
        Text(message, style = MaterialTheme.typography.bodyMedium, color = AndroidSendReadiness.WontLand.color)
    }
}

/** One line of the settings legend: the mark as the send button shows it, and what it means. */
@Composable
fun InputSensingLegendRow(readiness: AndroidSendReadiness, text: String) {
    Row(
        horizontalArrangement = Arrangement.spacedBy(12.dp),
        verticalAlignment = Alignment.CenterVertically,
        modifier = Modifier
            .padding(horizontal = 16.dp, vertical = 8.dp)
            .clearAndSetSemantics { contentDescription = text },
    ) {
        SendReadinessIcon(readiness)
        Text(text, style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
    }
}
