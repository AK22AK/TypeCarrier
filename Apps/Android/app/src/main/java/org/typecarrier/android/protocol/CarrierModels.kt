package org.typecarrier.android.protocol

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json

object CarrierJson {
    private val json = Json {
        encodeDefaults = true
        explicitNulls = false
        ignoreUnknownKeys = true
    }

    fun encode(envelope: CarrierEnvelope): String = json.encodeToString(envelope)
    fun decodeEnvelope(value: String): CarrierEnvelope = json.decodeFromString(value)
}

@Serializable
data class CarrierDeviceIdentity(
    val displayName: String,
    val deviceID: String? = null,
)

@Serializable
data class CarrierPayload(
    val id: String,
    val createdAt: String,
    val text: String,
    val postPasteAction: CarrierPostPasteAction? = null,
)

@Serializable
enum class CarrierPostPasteAction {
    @SerialName("pressReturn")
    PressReturn,
}

@Serializable
data class CarrierDeliveryReceipt(
    val payloadID: String,
    val receivedAt: String,
    val pasteStatus: PasteStatus,
    val detail: String? = null,
) {
    @Serializable
    enum class PasteStatus {
        @SerialName("received")
        Received,

        @SerialName("posted")
        Posted,

        @SerialName("unverifiedPosted")
        UnverifiedPosted,

        @SerialName("failed")
        Failed,
    }
}

@Serializable
data class CarrierEnvelope(
    val version: Int = 1,
    val kind: Kind,
    val payload: CarrierPayload? = null,
    val ackID: String? = null,
    val receipt: CarrierDeliveryReceipt? = null,
    val message: String? = null,
    val sender: CarrierDeviceIdentity? = null,
    val target: CarrierDeliveryTarget? = null,
) {
    @Serializable
    enum class Kind {
        @SerialName("text")
        Text,

        @SerialName("ack")
        Ack,

        @SerialName("receipt")
        Receipt,

        @SerialName("error")
        Error,

        /** The receiver's front app or locked screen; sent only to peers offering [CAPABILITY_TARGET_WATCH]. */
        @SerialName("target")
        Target,
    }

    companion object {
        const val CAPABILITY_SEND_TEXT = "send.text"
        /** Receivers push [Kind.Target] envelopes only to peers that offer this, as on iOS. */
        const val CAPABILITY_TARGET_WATCH = "target.watch"

        fun text(payload: CarrierPayload, sender: CarrierDeviceIdentity? = null): CarrierEnvelope =
            CarrierEnvelope(kind = Kind.Text, payload = payload, sender = sender)
    }
}

/**
 * Where the receiver would paste right now: its front app, or that its screen is locked. Matches
 * the shared `DeliveryTarget`; states other than [State.Locked] only matter for input sensing.
 */
@Serializable
data class CarrierDeliveryTarget(
    val state: State,
    val appName: String? = null,
    val bundleIdentifier: String? = null,
) {
    @Serializable
    enum class State {
        @SerialName("locked")
        Locked,

        @SerialName("secureField")
        SecureField,

        @SerialName("editable")
        Editable,

        @SerialName("notEditable")
        NotEditable,

        @SerialName("unknown")
        Unknown,
    }
}
