package org.typecarrier.android.debug

import java.time.Instant
import java.time.temporal.ChronoUnit
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import org.typecarrier.android.protocol.CarrierDeliveryReceipt
import org.typecarrier.android.protocol.CarrierDeliveryTarget
import org.typecarrier.android.protocol.CarrierPostPasteAction
import org.typecarrier.android.transport.AndroidCarrierRepository
import org.typecarrier.android.transport.AndroidConnectResult
import org.typecarrier.android.transport.MacService

/**
 * Debug builds only: pretends three Macs are connected, each with its own front app (one locked),
 * to try switching targets without the hardware. Same receivers as the iOS `targetMultiDevice`
 * scenario. Settings and records still use the real repository; sends never leave the phone.
 *
 * Start it with `adb shell am start -n org.typecarrier.android.debug/org.typecarrier.android.MainActivity
 * --es debugScenario targetMultiDevice`.
 */
class DebugMultiDeviceRepository(private val real: AndroidCarrierRepository) : AndroidCarrierRepository by real {
    private val macs = listOf(
        MacService("工作室 MacBook Pro", "debug-studio", 1, macID = "debug-studio"),
        MacService("家里的 Mac mini", "debug-home", 2, macID = "debug-home"),
        MacService("设计组的 MacBook Pro 16 英寸", "debug-design", 3, macID = "debug-design"),
    )
    private val connected = MutableStateFlow(macs)
    private val targets = MutableStateFlow(
        mapOf(
            macs[0].id to CarrierDeliveryTarget(CarrierDeliveryTarget.State.Editable, "微信", "com.tencent.xinWeChat"),
            macs[1].id to CarrierDeliveryTarget(CarrierDeliveryTarget.State.Locked),
            macs[2].id to CarrierDeliveryTarget(CarrierDeliveryTarget.State.NotEditable, "Visual Studio Code", "com.microsoft.VSCode"),
        ),
    )

    override val connectedServices: StateFlow<List<MacService>> = connected
    override val receiverTargets: StateFlow<Map<String, CarrierDeliveryTarget>> = targets
    override val services: StateFlow<List<MacService>> = connected
    override val trustedMacs: List<MacService> get() = macs

    override fun startDiscovery() = Unit
    override fun stopDiscovery() = Unit
    override fun refreshDiscovery() = Unit
    override fun isPaired(service: MacService): Boolean = macs.any { it.id == service.id }
    override fun forgetTrustedMac(service: MacService) = Unit
    override suspend fun connect(service: MacService, connectTimeoutMillis: Int): AndroidConnectResult =
        AndroidConnectResult.Connected
    override fun closeConnection(service: MacService?) = Unit
    override fun lastHeardFrom(service: MacService): Long = System.currentTimeMillis()

    override suspend fun sendText(
        service: MacService,
        text: String,
        senderDisplayName: String,
        postPasteAction: CarrierPostPasteAction?,
    ): CarrierDeliveryReceipt = CarrierDeliveryReceipt(
        payloadID = "debug",
        receivedAt = Instant.now().truncatedTo(ChronoUnit.SECONDS).toString(),
        pasteStatus = CarrierDeliveryReceipt.PasteStatus.Posted,
    )

    override fun close() = real.close()

    companion object {
        const val SCENARIO = "targetMultiDevice"
    }
}
