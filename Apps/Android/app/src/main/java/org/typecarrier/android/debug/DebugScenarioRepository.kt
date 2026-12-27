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
 * Debug builds only: pretends some Macs are connected or nearby, to try the home screen without the
 * hardware. Same receivers and scenario names as iOS. Settings and records still use the real
 * repository; sends never leave the phone.
 *
 * Start it with `adb shell am start -n org.typecarrier.android.debug/org.typecarrier.android.MainActivity
 * --es debugScenario targetMultiDevice`.
 */
class DebugScenarioRepository(
    private val real: AndroidCarrierRepository,
    private val scenario: Scenario,
) : AndroidCarrierRepository by real {
    enum class Scenario(val connectedCount: Int, val nearbyCount: Int, val hasPaired: Boolean = true) {
        /** Three Macs connected, each with its own front app (one locked), to try switching targets. */
        TargetMultiDevice(3, 0),
        ConnectedNearbyOne(1, 1),
        ConnectedNearbyMany(1, 3),
        /** Two connected, the target with a long name. */
        TargetLongName(2, 1),
        /** Nothing connected: offered once the search for the phone's own Macs is over. */
        NearbyOne(0, 1),
        NearbyMany(0, 3),
        /** Never paired: offered at once. */
        NearbyNeverPaired(0, 1, hasPaired = false),
        NotFound(0, 0),
        NotFoundNeverPaired(0, 0, hasPaired = false),
        ;

        companion object {
            /** By the iOS name, such as `connectedNearbyOne`. */
            fun named(name: String?): Scenario? = entries.firstOrNull { it.name.equals(name, ignoreCase = true) }
        }
    }

    private val macs = when (scenario) {
        Scenario.TargetMultiDevice -> allMacs
        Scenario.TargetLongName -> allMacs.reversed()
        else -> listOf(MacService("MacBook Pro", "debug-macbook", 1, macID = "debug-macbook"))
    }
    private val connected = MutableStateFlow(macs.take(scenario.connectedCount))
    private val listed = MutableStateFlow(connected.value + nearbyMacs.take(scenario.nearbyCount))
    private val targets = MutableStateFlow(
        mapOf(
            "debug-studio" to CarrierDeliveryTarget(CarrierDeliveryTarget.State.Editable, "微信", "com.tencent.xinWeChat"),
            "debug-home" to CarrierDeliveryTarget(CarrierDeliveryTarget.State.Locked),
            "debug-design" to CarrierDeliveryTarget(CarrierDeliveryTarget.State.Unknown, "Visual Studio Code", "com.microsoft.VSCode"),
            "debug-macbook" to CarrierDeliveryTarget(CarrierDeliveryTarget.State.Unknown, "Claude", "com.anthropic.claudefordesktop"),
        ).mapKeys { "macID=${it.key}" },
    )

    override val connectedServices: StateFlow<List<MacService>> = connected
    override val receiverTargets: StateFlow<Map<String, CarrierDeliveryTarget>> = targets
    override val services: StateFlow<List<MacService>> = listed
    override val trustedMacs: List<MacService> get() = if (scenario.hasPaired) macs else emptyList()

    override fun startDiscovery() = Unit
    override fun stopDiscovery() = Unit
    override fun refreshDiscovery() = Unit
    override fun isPaired(service: MacService): Boolean = trustedMacs.any { it.id == service.id }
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

    private companion object {
        val allMacs = listOf(
            MacService("工作室 MacBook Pro", "debug-studio", 1, macID = "debug-studio"),
            MacService("家里的 Mac mini", "debug-home", 2, macID = "debug-home"),
            MacService("设计组的 MacBook Pro 16 英寸", "debug-design", 3, macID = "debug-design"),
        )
        val nearbyMacs = listOf(
            MacService("客厅的 iMac", "debug-nearby-1", 4, macID = "debug-nearby-1"),
            MacService("设计组的 MacBook Pro 16 英寸", "debug-nearby-2", 5, macID = "debug-nearby-2"),
            MacService("会议室里的那台 Mac mini", "debug-nearby-3", 6, macID = "debug-nearby-3"),
        )
    }
}
