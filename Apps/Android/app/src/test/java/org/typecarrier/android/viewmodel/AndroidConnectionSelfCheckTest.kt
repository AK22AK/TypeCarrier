package org.typecarrier.android.viewmodel

import org.junit.Assert.assertEquals
import org.junit.Test
import org.typecarrier.android.copy.CarrierCopy
import org.typecarrier.android.diagnostics.AndroidDiagnosticEvent
import org.typecarrier.android.transport.AndroidDiscoveryPrecondition
import org.typecarrier.android.transport.MacService

class AndroidConnectionSelfCheckTest {
    @Test
    fun noNetworkBlocksDiscoveryBeforeGenericNoMacGuidance() {
        val findings = AndroidConnectionSelfCheck.findings(
            AndroidComposerUiState(
                connectionStatus = AndroidConnectionStatus.Searching,
                headerStatusText = "未发现设备",
                services = emptyList(),
                discoveryPrecondition = AndroidDiscoveryPrecondition.NoNetwork,
            ),
        )

        assertEquals(AndroidSelfCheckSeverity.Blocking, findings.first().severity)
        assertEquals("未连接网络", findings.first().title)
        assertEquals("连接网络后重试", findings.first().actionTitle)
        assertEquals("network.precondition", findings.first().relatedEventName)
    }

    @Test
    fun nonLocalNetworkAsksForTheSameLanBeforeGenericNoMacGuidance() {
        val findings = AndroidConnectionSelfCheck.findings(
            AndroidComposerUiState(
                connectionStatus = AndroidConnectionStatus.Searching,
                headerStatusText = "未发现设备",
                services = emptyList(),
                discoveryPrecondition = AndroidDiscoveryPrecondition.NotLocalNetwork,
            ),
        )

        // Warning, not blocking: a phone sharing its hotspot is on a LAN without Wi-Fi.
        assertEquals(AndroidSelfCheckSeverity.Warning, findings.first().severity)
        assertEquals("未检测到局域网", findings.first().title)
        assertEquals("连接局域网后重试", findings.first().actionTitle)
        assertEquals("network.precondition", findings.first().relatedEventName)
    }

    @Test
    fun searchingWithoutServicesExplainsDiscoveryPrerequisites() {
        val findings = AndroidConnectionSelfCheck.findings(
            AndroidComposerUiState(
                connectionStatus = AndroidConnectionStatus.Searching,
                headerStatusText = "未发现设备",
                services = emptyList(),
            ),
        )

        assertEquals(AndroidSelfCheckSeverity.Warning, findings.first().severity)
        assertEquals("未发现设备", findings.first().title)
        assertEquals("刷新查找", findings.first().actionTitle)
        assertEquals("discovery.services", findings.first().relatedEventName)
    }

    @Test
    fun discoveryErrorExplainsRefreshAndFallback() {
        val findings = AndroidConnectionSelfCheck.findings(
            AndroidComposerUiState(
                connectionStatus = AndroidConnectionStatus.Searching,
                diagnostics = listOf(
                    AndroidDiagnosticEvent(name = "discovery.error", message = "解析服务失败：3"),
                ),
            ),
        )

        assertEquals(AndroidSelfCheckSeverity.Warning, findings.first().severity)
        assertEquals("设备搜索出错", findings.first().title)
        assertEquals("请刷新重试，或使用高级连接。", findings.first().detail)
        assertEquals("刷新查找或使用高级连接", findings.first().actionTitle)
        assertEquals("discovery.error", findings.first().relatedEventName)
    }

    @Test
    fun invalidPairingRequiresRepairing() {
        val findings = AndroidConnectionSelfCheck.findings(
            AndroidComposerUiState(
                connectionStatus = AndroidConnectionStatus.Idle,
                connectionFailureMessage = CarrierCopy.Sender.pairingInvalid("MacBook Pro"),
                selectedMac = MacService(name = "MacBook Pro", host = "127.0.0.1", port = 17641),
            ),
        )

        assertEquals(AndroidSelfCheckSeverity.Blocking, findings.first().severity)
        assertEquals("配对已失效", findings.first().title)
        assertEquals("重新配对", findings.first().actionTitle)
    }

    @Test
    fun connectedStateReportsReady() {
        val findings = AndroidConnectionSelfCheck.findings(
            AndroidComposerUiState(
                connectionStatus = AndroidConnectionStatus.Connected,
                selectedMac = MacService(name = "MacBook Pro", host = "127.0.0.1", port = 17641),
            ),
        )

        assertEquals(AndroidSelfCheckSeverity.Ok, findings.first().severity)
        assertEquals("连接可用", findings.first().title)
        assertEquals(null, findings.first().actionTitle)
    }

    @Test
    fun connectedOverAHotspotIsNotFlaggedAsMissingLan() {
        val findings = AndroidConnectionSelfCheck.findings(
            AndroidComposerUiState(
                connectionStatus = AndroidConnectionStatus.Connected,
                selectedMac = MacService(name = "MacBook Pro", host = "192.168.43.2", port = 17642),
                discoveryPrecondition = AndroidDiscoveryPrecondition.NotLocalNetwork,
            ),
        )

        assertEquals("连接可用", findings.first().title)
    }
}
