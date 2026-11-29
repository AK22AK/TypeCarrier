package org.typecarrier.android.viewmodel

import org.typecarrier.android.copy.CarrierCopy
import org.typecarrier.android.transport.AndroidDiscoveryPrecondition

enum class AndroidSelfCheckSeverity {
    Ok,
    Warning,
    Blocking,
    Unknown,
}

data class AndroidSelfCheckFinding(
    val id: String,
    val severity: AndroidSelfCheckSeverity,
    val title: String,
    val detail: String,
    val actionTitle: String? = null,
    val relatedEventName: String? = null,
)

object AndroidConnectionSelfCheck {
    fun findings(state: AndroidComposerUiState): List<AndroidSelfCheckFinding> {
        // A phone sharing its own hotspot has no Wi-Fi or wired network yet is on a LAN, so a
        // working connection wins over what the network check says.
        val connected = state.connectionStatus == AndroidConnectionStatus.Connected
        when (state.discoveryPrecondition.takeUnless { connected }) {
            AndroidDiscoveryPrecondition.NoNetwork -> return listOf(
                AndroidSelfCheckFinding(
                    id = "network.noNetwork",
                    severity = AndroidSelfCheckSeverity.Blocking,
                    title = "未连接网络",
                    detail = "请确认与接收端处于同一局域网。",
                    actionTitle = "连接网络后重试",
                    relatedEventName = "network.precondition",
                ),
            )
            AndroidDiscoveryPrecondition.NotLocalNetwork -> return listOf(
                AndroidSelfCheckFinding(
                    id = "network.notLocal",
                    severity = AndroidSelfCheckSeverity.Warning,
                    title = "未检测到局域网",
                    detail = "请确认与接收端处于同一局域网。",
                    actionTitle = "连接局域网后重试",
                    relatedEventName = "network.precondition",
                ),
            )
            AndroidDiscoveryPrecondition.Available, null -> Unit
        }

        val latestDiscoveryError = state.diagnostics.lastOrNull { it.name == "discovery.error" }
        if (latestDiscoveryError != null) {
            return listOf(
                AndroidSelfCheckFinding(
                    id = "discovery.error",
                    severity = AndroidSelfCheckSeverity.Warning,
                    title = "设备搜索出错",
                    // The raw discovery error stays in the diagnostics list.
                    detail = "请刷新重试，或使用高级连接。",
                    actionTitle = "刷新查找或使用高级连接",
                    relatedEventName = latestDiscoveryError.name,
                ),
            )
        }

        val pairingInvalidMessage = state.selectedMac?.let { CarrierCopy.Sender.pairingInvalid(it.name) }
        if (pairingInvalidMessage != null && state.connectionFailureMessage == pairingInvalidMessage) {
            return listOf(
                AndroidSelfCheckFinding(
                    id = "connection.invalidPairing",
                    severity = AndroidSelfCheckSeverity.Blocking,
                    title = "配对已失效",
                    detail = state.connectionFailureMessage,
                    actionTitle = "重新配对",
                    relatedEventName = "connection.rejected",
                ),
            )
        }

        if (state.connectionFailureMessage != null) {
            return listOf(
                AndroidSelfCheckFinding(
                    id = "connection.failed",
                    severity = AndroidSelfCheckSeverity.Warning,
                    title = AndroidComposerViewModel.connectionFailureTitle(state.connectionFailureKind),
                    detail = state.connectionFailureMessage,
                    actionTitle = "重试连接",
                    relatedEventName = state.diagnostics.lastOrNull { it.name.startsWith("connection.") }?.name,
                ),
            )
        }

        if (state.connectionStatus == AndroidConnectionStatus.Connected) {
            val macName = state.selectedMac?.name ?: "Mac"
            return listOf(
                AndroidSelfCheckFinding(
                    id = "connection.connected",
                    severity = AndroidSelfCheckSeverity.Ok,
                    title = "连接可用",
                    detail = "已连接到 $macName，可以发送文本。",
                ),
            )
        }

        if (state.connectionStatus == AndroidConnectionStatus.Searching && state.services.isEmpty()) {
            return listOf(
                AndroidSelfCheckFinding(
                    id = "discovery.noMac",
                    severity = AndroidSelfCheckSeverity.Warning,
                    title = "未发现设备",
                    detail = "请确认局域网内有可连接的接收端。",
                    actionTitle = "刷新查找",
                    relatedEventName = "discovery.services",
                ),
            )
        }

        if (state.selectedMac != null && !state.canConnect && state.connectionStatus != AndroidConnectionStatus.Connected) {
            return listOf(
                AndroidSelfCheckFinding(
                    id = "connection.needsPairingCode",
                    severity = AndroidSelfCheckSeverity.Warning,
                    title = "需要配对",
                    detail = "首次连接需要先配对。",
                    actionTitle = "去配对",
                ),
            )
        }

        return listOf(
            AndroidSelfCheckFinding(
                id = "connection.pending",
                severity = AndroidSelfCheckSeverity.Unknown,
                title = "正在确认连接状态",
                detail = "正在查找设备，请稍候。",
            ),
        )
    }
}
