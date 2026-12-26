package org.typecarrier.android.viewmodel

import org.typecarrier.android.domain.NearbyReceivers
import org.typecarrier.android.domain.AppAppearance
import org.typecarrier.android.domain.TargetWhileTyping
import org.typecarrier.android.protocol.CarrierDeliveryTarget
import java.io.File
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Assert.assertNotNull
import org.typecarrier.android.transport.CarrierUserFacingException
import org.typecarrier.android.domain.AndroidCarrierRecord
import org.typecarrier.android.domain.AndroidRecordKind
import org.typecarrier.android.domain.AndroidRecordStatus
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.typecarrier.android.copy.CarrierCopy
import org.typecarrier.android.diagnostics.AndroidDiagnosticLogStore
import org.typecarrier.android.protocol.CarrierDeliveryReceipt
import org.typecarrier.android.protocol.CarrierPostPasteAction
import org.typecarrier.android.domain.EditorAutosaveSchedule
import org.typecarrier.android.storage.AndroidEditorAutosaveStore
import org.typecarrier.android.storage.AndroidRecordStore
import org.typecarrier.android.transport.AndroidCarrierRepository
import org.typecarrier.android.transport.AndroidConnectResult
import org.typecarrier.android.transport.AndroidPairingPrompt
import org.typecarrier.android.transport.AndroidV2CarrierClient
import org.typecarrier.android.transport.CarrierConnectionClosedException
import org.typecarrier.android.transport.AndroidDiscoveryPrecondition
import org.typecarrier.android.transport.MacService
import org.typecarrier.android.transport.disconnectKey
import org.typecarrier.android.ui.connectionDisplayText
import uniffi.carrier_core.CoreCloseReason
import org.typecarrier.android.domain.SendWithReturnGesture

class AndroidComposerViewModelTest {
    @get:Rule
    val temporaryFolder = TemporaryFolder()

    @Test
    fun firstConnectionTurnsOnLaunchingIntoInputModeWhenNeverSet() = runBlocking {
        val fresh = FakeAndroidCarrierRepository().apply {
            hasTrustToken = true
            launchesIntoInputMode = false
            hasStoredLaunchesIntoInputMode = false
        }
        val viewModel = makeViewModel(repository = fresh)
        viewModel.selectMac(fresh.mac)
        viewModel.connect().join()
        assertTrue(fresh.launchesIntoInputMode)
        assertTrue(viewModel.uiState.value.launchesIntoInputMode)
    }

    @Test
    fun firstConnectionKeepsLaunchingIntoInputModeOffWhenThePersonChoseIt() = runBlocking {
        val chosen = FakeAndroidCarrierRepository().apply {
            hasTrustToken = true
            launchesIntoInputMode = false
        }
        val other = makeViewModel(repository = chosen)
        other.selectMac(chosen.mac)
        other.connect().join()
        assertFalse(chosen.launchesIntoInputMode)
    }

    @Test
    fun deliveryTargetIsTheSelectedConnectedReceivers() = runBlocking {
        val repository = FakeAndroidCarrierRepository().apply { hasTrustToken = true }
        val viewModel = makeViewModel(repository = repository)
        viewModel.selectMac(repository.mac)
        viewModel.connect().join()
        assertNull(viewModel.uiState.value.deliveryTarget)

        val target = CarrierDeliveryTarget(CarrierDeliveryTarget.State.Unknown, "Claude")
        repository.mutableReceiverTargets.value = mapOf(repository.mac.id to target)
        assertEquals(target, viewModel.uiState.value.deliveryTarget)
    }

    @Test
    fun saveDraftPersistsDraftClearsTextAndUpdatesBadge() = runBlocking {
        val viewModel = makeViewModel()

        viewModel.updateText("draft text")
        viewModel.saveDraft().join()

        assertEquals("", viewModel.uiState.value.text)
        assertEquals(1, viewModel.uiState.value.draftCount)
        assertFalse(viewModel.uiState.value.canSaveDraft)
    }

    @Test
    fun saveDraftConfirmsWithANoticeAndLeavesTheSendButtonIdle() = runBlocking {
        val viewModel = makeViewModel()
        val notices = mutableListOf<AndroidOperationNotice>()
        val collecting = launch(Dispatchers.Unconfined) { viewModel.operationNotices.collect { notices += it } }

        viewModel.updateText("draft text")
        viewModel.saveDraft().join()
        collecting.cancel()

        assertEquals(listOf(AndroidOperationNotice(CarrierCopy.Sender.noticeDraftSaved)), notices)
        assertEquals(AndroidSendState.Idle, viewModel.uiState.value.sendState)
    }

    @Test
    fun successfulSendConfirmsWithANoticeAndLeavesTheSendButtonIdle() = runBlocking {
        val repository = FakeAndroidCarrierRepository().apply { hasTrustToken = true }
        val viewModel = makeViewModel(repository = repository)
        viewModel.selectMac(repository.mac)
        viewModel.connect().join()
        val notices = mutableListOf<AndroidOperationNotice>()
        val collecting = launch(Dispatchers.Unconfined) { viewModel.operationNotices.collect { notices += it } }

        viewModel.updateText("hello")
        viewModel.send().join()
        collecting.cancel()

        assertEquals(
            listOf(AndroidOperationNotice(CarrierCopy.Sender.noticeDelivered(repository.mac.name), highlight = repository.mac.name)),
            notices,
        )
        assertEquals(AndroidSendState.Idle, viewModel.uiState.value.sendState)
    }

    @Test
    fun deliveredNoticeAndRecordNameTheAppUnlessLocked() = runBlocking {
        val states = listOf(
            CarrierDeliveryTarget.State.Editable to "微信",
            CarrierDeliveryTarget.State.Unknown to "微信",
            CarrierDeliveryTarget.State.NotEditable to "微信",
            CarrierDeliveryTarget.State.SecureField to "微信",
            CarrierDeliveryTarget.State.Locked to null,
        )
        val repository = FakeAndroidCarrierRepository().apply { hasTrustToken = true }
        val viewModel = makeViewModel(repository = repository)
        viewModel.selectMac(repository.mac)
        viewModel.connect().join()
        val notices = mutableListOf<AndroidOperationNotice>()
        val collecting = launch(Dispatchers.Unconfined) { viewModel.operationNotices.collect { notices += it } }

        for ((state, _) in states) {
            repository.mutableReceiverTargets.value = mapOf(repository.mac.id to CarrierDeliveryTarget(state, "微信"))
            viewModel.updateText(state.name)
            // Confirmed, as the person does when told that the text may not land.
            viewModel.send(targetConfirmed = true).join()
        }
        collecting.cancel()

        assertEquals(states.map { it.second }, notices.map { it.app })
        val records = viewModel.uiState.value.outgoingHistory.associate { it.text to it.targetAppName }
        assertEquals(states.associate { it.first.name to it.second }, records)
    }

    @Test
    fun failedSendShowsNoSuccessNotice() = runBlocking {
        val repository = FakeAndroidCarrierRepository().apply { hasTrustToken = true }
        val viewModel = makeViewModel(repository = repository)
        viewModel.selectMac(repository.mac)
        viewModel.connect().join()
        repository.sendFailure = IllegalStateException("boom")
        val notices = mutableListOf<AndroidOperationNotice>()
        val collecting = launch(Dispatchers.Unconfined) { viewModel.operationNotices.collect { notices += it } }

        viewModel.updateText("hello")
        viewModel.send().join()
        collecting.cancel()

        assertTrue(notices.isEmpty())
        assertTrue(viewModel.uiState.value.sendState is AndroidSendState.Failed)
    }

    @Test
    fun editorTextSavedBeforeTheAppWasKilledIsRestored() {
        val file = temporaryFolder.newFile("editor.txt").apply { writeText("没发出去的话") }

        val viewModel = makeViewModel(editorAutosaveStore = AndroidEditorAutosaveStore(file))

        assertEquals("没发出去的话", viewModel.uiState.value.text)
        assertTrue(viewModel.uiState.value.canSaveDraft)
        assertFalse(viewModel.uiState.value.canUndo)
    }

    @Test
    fun editorTextIsSavedOnceItStopsChanging() = runBlocking {
        val file = temporaryFolder.newFile("editor.txt").also(File::delete)
        val viewModel = makeViewModel(
            editorAutosaveStore = AndroidEditorAutosaveStore(file),
            editorAutosaveSchedule = EditorAutosaveSchedule(idleMillis = 100, maxIntervalMillis = 10_000),
        )

        viewModel.updateText("正在")
        viewModel.updateText("正在输入")
        assertFalse(file.exists())
        delay(300)

        assertEquals("正在输入", file.readText())
    }

    @Test
    fun goingToTheBackgroundSavesAtOnceAndSavingADraftClearsTheSavedText() = runBlocking {
        val file = temporaryFolder.newFile("editor.txt").also(File::delete)
        val viewModel = makeViewModel(editorAutosaveStore = AndroidEditorAutosaveStore(file))

        viewModel.updateText("hello")
        viewModel.handleAppEnteredBackground()
        assertEquals("hello", file.readText())

        viewModel.saveDraft().join()
        assertFalse(file.exists())
    }

    @Test
    fun successfulSendRecordsHistoryAndClearsText() = runBlocking {
        val repository = FakeAndroidCarrierRepository()
        val viewModel = makeViewModel(repository = repository)
        viewModel.selectMac(repository.mac)
        viewModel.connect().join()

        viewModel.updateText("hello")
        viewModel.send().join()

        assertEquals("", viewModel.uiState.value.text)
        assertEquals(1, viewModel.uiState.value.outgoingHistory.size)
        assertEquals(repository.mac.name, viewModel.uiState.value.headerStatusText)
    }

    @Test
    fun sendWithReturnPassesPostPasteActionToRepository() = runBlocking {
        val repository = FakeAndroidCarrierRepository()
        val viewModel = makeViewModel(repository = repository)
        viewModel.selectMac(repository.mac)
        viewModel.connect().join()

        viewModel.updateText("hello")
        viewModel.send(pressesReturn = true).join()

        assertEquals(CarrierPostPasteAction.PressReturn, repository.lastPostPasteAction)
    }

    @Test
    fun plainSendSendsNoReturn() = runBlocking {
        val repository = FakeAndroidCarrierRepository()
        val viewModel = makeViewModel(repository = repository)
        viewModel.selectMac(repository.mac)
        viewModel.connect().join()

        viewModel.updateText("hello")
        viewModel.send().join()

        assertNull(repository.lastPostPasteAction)
    }

    @Test
    fun longPressSendsReturnIsOffByDefaultAndPersisted() {
        val repository = FakeAndroidCarrierRepository()
        val viewModel = makeViewModel(repository = repository)
        assertFalse(viewModel.uiState.value.longPressSendsReturn)

        viewModel.updateLongPressSendsReturn(true)

        assertTrue(viewModel.uiState.value.longPressSendsReturn)
        assertTrue(repository.longPressSendsReturn)
    }

    @Test
    fun sendWithReturnGestureDefaultsToLongPressAndIsPersisted() {
        val repository = FakeAndroidCarrierRepository()
        val viewModel = makeViewModel(repository = repository)
        assertEquals(SendWithReturnGesture.LongPress, viewModel.uiState.value.sendWithReturnGesture)

        viewModel.updateSendWithReturnGesture(SendWithReturnGesture.SwipeDown)

        assertEquals(SendWithReturnGesture.SwipeDown, viewModel.uiState.value.sendWithReturnGesture)
        assertEquals(SendWithReturnGesture.SwipeDown, repository.sendWithReturnGesture)
    }

    @Test
    fun sendWithReturnGestureIsRestoredOnLaunch() {
        val repository = FakeAndroidCarrierRepository().apply { sendWithReturnGesture = SendWithReturnGesture.SwipeDown }

        assertEquals(SendWithReturnGesture.SwipeDown, makeViewModel(repository = repository).uiState.value.sendWithReturnGesture)
    }

    @Test
    fun longPressSendsReturnIsRestoredOnLaunch() {
        val repository = FakeAndroidCarrierRepository().apply { longPressSendsReturn = true }

        assertTrue(makeViewModel(repository = repository).uiState.value.longPressSendsReturn)
    }

    @Test
    fun keepScreenOnToggleIsHiddenAndOffByDefault() {
        val state = makeViewModel().uiState.value

        assertFalse(state.showsKeepScreenOnToggle)
        assertFalse(state.keepsScreenOn)
        assertFalse(state.screenStaysOn)
    }

    @Test
    fun screenStaysOnOnlyWhileTheToggleIsShownAndOn() {
        val repository = FakeAndroidCarrierRepository()
        val viewModel = makeViewModel(repository = repository)

        viewModel.updateKeepsScreenOn(true)
        assertFalse(viewModel.uiState.value.screenStaysOn)

        viewModel.updateShowsKeepScreenOnToggle(true)
        assertTrue(viewModel.uiState.value.screenStaysOn)
        assertTrue(repository.showsKeepScreenOnToggle)
        assertTrue(repository.keepsScreenOn)

        // Hiding the toggle lets the screen turn off again but remembers its state.
        viewModel.updateShowsKeepScreenOnToggle(false)
        assertFalse(viewModel.uiState.value.screenStaysOn)
        assertTrue(viewModel.uiState.value.keepsScreenOn)
    }

    @Test
    fun keepScreenOnStateIsRestoredOnLaunch() {
        val repository = FakeAndroidCarrierRepository().apply {
            showsKeepScreenOnToggle = true
            keepsScreenOn = true
        }

        assertTrue(makeViewModel(repository = repository).uiState.value.screenStaysOn)
    }

    @Test
    fun sendingWhileConnectedUsesTheLiveConnectionAndKeepsTheStatus() = runBlocking {
        val repository = FakeAndroidCarrierRepository().apply { hasTrustToken = true }
        val viewModel = makeViewModel(repository = repository)
        viewModel.selectMac(repository.mac)
        viewModel.connect().join()
        val statuses = recordStatuses(viewModel)

        viewModel.updateText("hello")
        viewModel.send().join()

        assertEquals(1, repository.connectAttempts)
        assertEquals(1, repository.sendAttempts)
        assertEquals("", viewModel.uiState.value.text)
        assertEquals(listOf(AndroidConnectionStatus.Connected), statuses.distinct())
    }

    @Test
    fun sendThatFindsTheConnectionClosedReconnectsQuietlyAndSendsAgain() = runBlocking {
        val repository = FakeAndroidCarrierRepository().apply {
            hasTrustToken = true
            closedSendsBeforeSuccess = 1
        }
        val viewModel = makeViewModel(repository = repository)
        viewModel.selectMac(repository.mac)
        viewModel.connect().join()
        val statuses = recordStatuses(viewModel)

        viewModel.updateText("hello")
        viewModel.send().join()

        assertEquals(2, repository.connectAttempts)
        assertEquals(2, repository.sendAttempts)
        assertEquals("", viewModel.uiState.value.text)
        assertEquals(listOf(AndroidConnectionStatus.Connected), statuses.distinct())
    }

    @Test
    fun droppedConnectionIsRepairedWithoutLeavingConnected() = runBlocking {
        val repository = FakeAndroidCarrierRepository().apply { hasTrustToken = true }
        val viewModel = makeViewModel(repository = repository)
        viewModel.selectMac(repository.mac)
        viewModel.connect().join()
        val statuses = recordStatuses(viewModel)

        repository.publishConnectedServices(emptyList())

        assertEquals(2, repository.connectAttempts)
        assertEquals(listOf(AndroidConnectionStatus.Connected), statuses.distinct())
        assertEquals(repository.mac.name, connectionDisplayText(viewModel.uiState.value))
    }

    @Test
    fun slowRepairShowsReconnectingOnlyAfterTheGraceAndFailureShowsDisconnected() = runBlocking {
        val repository = FakeAndroidCarrierRepository().apply { hasTrustToken = true }
        val viewModel = makeViewModel(repository = repository, silentReconnectGraceMillis = 20)
        viewModel.selectMac(repository.mac)
        viewModel.connect().join()
        val gate = CompletableDeferred<Unit>()
        repository.connectGateBeforeResponse = gate

        repository.publishConnectedServices(emptyList())
        assertEquals(AndroidConnectionStatus.Connected, viewModel.uiState.value.connectionStatus)
        delay(200)
        assertEquals(AndroidConnectionStatus.Connecting, viewModel.uiState.value.connectionStatus)
        assertEquals(CarrierCopy.Sender.connectReconnecting("Test Mac"), viewModel.uiState.value.headerStatusText)

        repository.unreachableAttempts = Int.MAX_VALUE
        gate.complete(Unit)
        delay(200)
        assertEquals(AndroidConnectionStatus.Idle, viewModel.uiState.value.connectionStatus)
        assertEquals(CarrierCopy.Sender.connectUnreachable("Test Mac"), viewModel.uiState.value.connectionFailureMessage)
    }

    @Test
    fun disconnectingOnPurposeIsNotRepaired() = runBlocking {
        val repository = FakeAndroidCarrierRepository().apply { hasTrustToken = true }
        val viewModel = makeViewModel(repository = repository)
        viewModel.selectMac(repository.mac)
        viewModel.connect().join()

        viewModel.disconnectSelectedMac()

        assertEquals(1, repository.connectAttempts)
        assertEquals(AndroidConnectionStatus.Idle, viewModel.uiState.value.connectionStatus)
    }

    @Test
    fun renamingReconnectsQuietlyWithoutPairingAgain() = runBlocking {
        val repository = FakeAndroidCarrierRepository().apply { hasTrustToken = true }
        val viewModel = makeViewModel(repository = repository)
        viewModel.selectMac(repository.mac)
        viewModel.connect().join()
        val statuses = recordStatuses(viewModel)

        viewModel.updateSenderDisplayName(" 书房手机 ")
        withTimeout(2_000) { while (repository.connectAttempts < 2) delay(10) }

        assertEquals("书房手机", repository.senderDisplayName)
        assertEquals(false, repository.lastConnectWasPairing)
        assertEquals(listOf(AndroidConnectionStatus.Connected), statuses.distinct())
    }

    @Test
    fun savingTheNameAlreadyInUseKeepsTheConnection() = runBlocking {
        val repository = FakeAndroidCarrierRepository().apply { hasTrustToken = true }
        val viewModel = makeViewModel(repository = repository)
        viewModel.selectMac(repository.mac)
        viewModel.connect().join()

        viewModel.updateSenderDisplayName(repository.deviceName)

        assertEquals(1, repository.connectAttempts)
        assertEquals(listOf(repository.mac.id), repository.connectedServices.value.map { it.id })
    }

    @Test
    fun dropInTheBackgroundIsRepairedQuietlyOnReturn() = runBlocking {
        val repository = FakeAndroidCarrierRepository().apply { hasTrustToken = true }
        val viewModel = makeViewModel(repository = repository)
        viewModel.selectMac(repository.mac)
        viewModel.connect().join()
        viewModel.handleAppEnteredBackground()

        repository.publishConnectedServices(emptyList())
        assertEquals(1, repository.connectAttempts)
        assertEquals(AndroidConnectionStatus.Connected, viewModel.uiState.value.connectionStatus)

        val statuses = recordStatuses(viewModel)
        viewModel.handleAppBecameActive()

        assertEquals(2, repository.connectAttempts)
        assertEquals(listOf(AndroidConnectionStatus.Connected), statuses.distinct())
    }

    @Test
    fun returningWithAStaleConnectionRepairsItAndAFreshOneIsLeftAlone() = runBlocking {
        val repository = FakeAndroidCarrierRepository().apply { hasTrustToken = true }
        val viewModel = makeViewModel(repository = repository)
        viewModel.selectMac(repository.mac)
        viewModel.connect().join()

        repository.lastHeard = System.currentTimeMillis()
        viewModel.handleAppEnteredBackground()
        viewModel.handleAppBecameActive()
        assertEquals(1, repository.connectAttempts)

        repository.lastHeard = System.currentTimeMillis() - 60_000
        viewModel.handleAppEnteredBackground()
        val statuses = recordStatuses(viewModel)
        viewModel.handleAppBecameActive()
        assertEquals(2, repository.connectAttempts)
        assertEquals(listOf(AndroidConnectionStatus.Connected), statuses.distinct())
    }

    /** Every connection status shown from now on, starting with the current one. */
    private fun recordStatuses(viewModel: AndroidComposerViewModel): List<AndroidConnectionStatus> {
        val statuses = mutableListOf<AndroidConnectionStatus>()
        // A scope of its own, so runBlocking does not wait for this endless collector.
        CoroutineScope(Dispatchers.Unconfined).launch { viewModel.uiState.collect { statuses += it.connectionStatus } }
        return statuses
    }

    @Test
    fun failedSendKeepsTextAndMarksFailure() = runBlocking {
        val repository = FakeAndroidCarrierRepository().apply {
            sendFailure = IllegalStateException("offline")
        }
        val viewModel = makeViewModel(repository = repository)
        viewModel.selectMac(repository.mac)
        viewModel.connect().join()

        viewModel.updateText("keep me")
        viewModel.send().join()

        assertEquals("keep me", viewModel.uiState.value.text)
        assertTrue(viewModel.uiState.value.sendState is AndroidSendState.Failed)
        assertEquals(CarrierCopy.Sender.sendFailed, viewModel.uiState.value.connectionFailureMessage)
        assertTrue(viewModel.exportDiagnosticsText().contains("offline"))
    }

    @Test
    fun selectingAnAlreadyConnectedTrustedMacKeepsConnection() {
        val repository = FakeAndroidCarrierRepository().apply {
            hasTrustToken = true
        }
        val viewModel = makeViewModel(repository = repository)

        viewModel.selectMac(repository.mac)

        assertFalse(viewModel.uiState.value.canConnect)
        assertEquals(AndroidConnectionStatus.Connected, viewModel.uiState.value.connectionStatus)
    }

    @Test
    fun connectingStateNamesSelectedMacBeforeConnectionCompletes() = runBlocking {
        val connectGate = CompletableDeferred<Unit>()
        val repository = FakeAndroidCarrierRepository().apply {
            connectGateBeforeResponse = connectGate
        }
        val viewModel = makeViewModel(repository = repository)
        viewModel.selectMac(repository.mac)

        val connectJob = viewModel.connect()

        assertEquals(AndroidConnectionStatus.Connecting, viewModel.uiState.value.connectionStatus)
        assertEquals("正在连接到 Test Mac", viewModel.uiState.value.headerStatusText)

        connectGate.complete(Unit)
        connectJob.join()
    }

    @Test
    fun connectingStateNamesManualHostBeforeConnectionCompletes() = runBlocking {
        val connectGate = CompletableDeferred<Unit>()
        val repository = FakeAndroidCarrierRepository(emptyList()).apply {
            hasTrustToken = true
            manualHost = "10.116.251.181"
            connectGateBeforeResponse = connectGate
        }
        val viewModel = makeViewModel(repository = repository)

        val connectJob = viewModel.connect()

        assertEquals(AndroidConnectionStatus.Connecting, viewModel.uiState.value.connectionStatus)
        assertEquals("正在连接到手动输入的设备", viewModel.uiState.value.headerStatusText)

        connectGate.complete(Unit)
        connectJob.join()
    }

    @Test
    fun manualConnectionFailureShowsUserFacingMessageAndKeepsRawDiagnostic() = runBlocking {
        val rawFailure = "failed to connect to /10.116.251.181 (port 17641) after 5000ms"
        val repository = FakeAndroidCarrierRepository(emptyList()).apply {
            hasTrustToken = true
            manualHost = "10.116.251.181"
            connectFailure = IllegalStateException(rawFailure)
        }
        val viewModel = makeViewModel(repository = repository)

        viewModel.connect().join()

        assertEquals("连接失败", viewModel.uiState.value.headerStatusText)
        assertEquals(
            CarrierCopy.Sender.connectManualUnreachable,
            viewModel.uiState.value.connectionFailureMessage,
        )
        assertTrue(viewModel.exportDiagnosticsText().contains(rawFailure))
    }

    @Test
    fun discoveredComputerConnectionFailureHidesTheRawNetworkError() = runBlocking {
        val rawFailure = "failed to connect to /192.0.2.10 (port 54331) from /198.51.100.20 (port 41044) after 5000ms"
        val repository = FakeAndroidCarrierRepository(emptyList()).apply {
            hasTrustToken = true
            connectFailure = IllegalStateException(rawFailure)
            servicesAfterRefresh = listOf(mac)
        }
        val viewModel = makeViewModel(repository = repository)
        viewModel.selectMac(repository.mac)

        viewModel.connect().join()

        val message = viewModel.uiState.value.connectionFailureMessage.orEmpty()
        assertEquals(CarrierCopy.Sender.connectUnreachable("Test Mac"), message)
        assertFalse(message.contains("port"))
        assertTrue(viewModel.exportDiagnosticsText().contains(rawFailure))
    }

    @Test
    fun unreachableComputerShowsAReadableMessageAfterRetries() = runBlocking {
        val rawFailure = "failed to connect to /192.168.31.183 (port 64795) from /192.168.31.55 (port 60064) after 5000ms: isConnected failed: ECONNREFUSED (Connection refused)"
        val repository = FakeAndroidCarrierRepository(emptyList()).apply {
            hasTrustToken = true
            unreachableAttempts = Int.MAX_VALUE
            unreachableDetail = rawFailure
            // Discovery still finds it: on the network, but not accepting connections.
            servicesAfterRefresh = listOf(mac)
        }
        val viewModel = makeViewModel(repository = repository, reconnectWindowMillis = 200)
        viewModel.selectMac(repository.mac)

        viewModel.connect().join()

        val state = viewModel.uiState.value
        // Dialed again after every backoff pause until the window ran out, re-searching only once.
        assertTrue("attempts=${repository.connectAttempts}", repository.connectAttempts in 3..25)
        assertEquals(1, repository.refreshDiscoveryAttempts)
        assertEquals("连接失败", state.headerStatusText)
        assertEquals(CarrierCopy.Sender.connectUnreachable("Test Mac"), state.connectionFailureMessage)
        assertFalse(state.connectionFailureMessage.orEmpty().contains("port"))
        assertTrue(viewModel.exportDiagnosticsText().contains(rawFailure))
    }

    @Test
    fun receiverClosingTheSessionShowsCopyForItsReason() = runBlocking {
        val cases = mapOf(
            CoreCloseReason.PAIRING_REJECTED to CarrierCopy.Sender.pairingRejected("Test Mac"),
            CoreCloseReason.PAIRING_NOT_OPEN to CarrierCopy.Sender.pairingBusy("Test Mac"),
            CoreCloseReason.UNSUPPORTED_VERSION to CarrierCopy.Sender.pairingVersionIncompatible,
            CoreCloseReason.HEARTBEAT_TIMEOUT to CarrierCopy.Sender.connectUnreachable("Test Mac"),
        )
        for ((reason, expected) in cases) {
            val repository = FakeAndroidCarrierRepository(emptyList()).apply {
                nextConnectResult = AndroidConnectResult.Rejected(reason)
            }
            val viewModel = makeViewModel(repository = repository)
            viewModel.selectMac(repository.mac)

            viewModel.connect().join()

            assertEquals(expected, viewModel.uiState.value.connectionFailureMessage)
            assertTrue(viewModel.exportDiagnosticsText().contains("reason=$reason"))
            viewModel.close()
            // makeViewModel creates these files by name; clear them for the next case.
            listOf("records.json", "diagnostics.jsonl").forEach { File(temporaryFolder.root, it).delete() }
        }
    }

    @Test
    fun pairingThatTimesOutAfterTheCodeShowsPairingUnfinished() = runBlocking {
        val repository = FakeAndroidCarrierRepository(emptyList()).apply {
            nextConnectResult = AndroidConnectResult.PairingUnfinished("Handshake timed out after 70000 ms")
        }
        val viewModel = makeViewModel(repository = repository)
        viewModel.selectMac(repository.mac)

        viewModel.connect().join()

        assertEquals(CarrierCopy.Sender.pairingUnfinished, viewModel.uiState.value.connectionFailureMessage)
        assertTrue(viewModel.exportDiagnosticsText().contains("Handshake timed out"))
    }

    @Test
    fun deliveryRecordShowsCopyRatherThanTheReceiverDetail() = runBlocking {
        val repository = FakeAndroidCarrierRepository().apply { hasTrustToken = true }
        val viewModel = makeViewModel(repository = repository)
        viewModel.selectMac(repository.mac)
        viewModel.connect().join()

        viewModel.updateText("hello")
        viewModel.send().join()

        assertEquals(CarrierCopy.Sender.deliveryReceived, viewModel.uiState.value.outgoingHistory.first().detail)
        assertTrue(viewModel.exportDiagnosticsText().contains("设备已插入"))
    }

    @Test
    fun receiverMissingFromTheNetworkShowsNotFoundRatherThanUnreachable() = runBlocking {
        val repository = FakeAndroidCarrierRepository(emptyList()).apply {
            hasTrustToken = true
            unreachableAttempts = Int.MAX_VALUE
            servicesAfterRefresh = emptyList()
        }
        val viewModel = makeViewModel(repository = repository)
        viewModel.selectMac(repository.mac)

        viewModel.connect().join()

        val state = viewModel.uiState.value
        assertEquals(AndroidConnectionFailureKind.NotFound, state.connectionFailureKind)
        assertEquals(CarrierCopy.Sender.connectNotFound("Test Mac"), state.connectionFailureMessage)
        assertEquals(CarrierCopy.Sender.searchTimedOutTitle, connectionDisplayText(state))
    }

    @Test
    fun repairOffTheLanSaysSearchingNotReconnectingAndStopsEarly() = runBlocking {
        val repository = FakeAndroidCarrierRepository().apply { hasTrustToken = true }
        val viewModel = makeViewModel(
            repository = repository,
            reconnectWindowMillis = 300,
            silentReconnectGraceMillis = 20,
        )
        viewModel.selectMac(repository.mac)
        viewModel.connect().join()

        repository.unreachableAttempts = Int.MAX_VALUE
        repository.servicesAfterRefresh = emptyList()
        repository.publishDiscoveryPrecondition(AndroidDiscoveryPrecondition.NotLocalNetwork)
        repository.publishConnectedServices(emptyList())
        delay(100)

        // Past the grace period, but the Mac cannot be seen: the phone is looking for it.
        assertEquals(AndroidConnectionStatus.Connecting, viewModel.uiState.value.connectionStatus)
        assertEquals(CarrierCopy.Sender.searchSearching, viewModel.uiState.value.headerStatusText)

        delay(400)
        // One failed attempt, a re-search, then no more dialing the old address off the LAN.
        assertEquals(2, repository.connectAttempts)
        assertEquals(AndroidConnectionFailureKind.NotFound, viewModel.uiState.value.connectionFailureKind)
    }

    @Test
    fun losingTheLanShowsNotFoundAndReconnectsWhenTheNetworkReturns() = runBlocking {
        val repository = FakeAndroidCarrierRepository().apply { hasTrustToken = true }
        val viewModel = makeViewModel(repository = repository)
        viewModel.selectMac(repository.mac)
        viewModel.connect().join()

        repository.unreachableAttempts = Int.MAX_VALUE
        repository.servicesAfterRefresh = emptyList()
        repository.publishDiscoveryPrecondition(AndroidDiscoveryPrecondition.NotLocalNetwork)
        repository.publishConnectedServices(emptyList())
        delay(200)

        val offline = viewModel.uiState.value
        assertEquals(AndroidConnectionStatus.Idle, offline.connectionStatus)
        assertEquals(AndroidConnectionFailureKind.NotFound, offline.connectionFailureKind)
        assertEquals(CarrierCopy.Sender.connectNotFound("Test Mac"), offline.connectionFailureMessage)
        assertEquals(CarrierCopy.Sender.searchTimedOutTitle, connectionDisplayText(offline))

        repository.unreachableAttempts = repository.connectAttempts
        repository.servicesAfterRefresh = listOf(repository.mac)
        repository.publishDiscoveryPrecondition(AndroidDiscoveryPrecondition.Available)
        delay(200)

        assertEquals(AndroidConnectionStatus.Connected, viewModel.uiState.value.connectionStatus)
        assertEquals(null, viewModel.uiState.value.connectionFailureKind)
    }

    @Test
    fun reconnectAfterTheComputerMovedPortsReResolvesAndRetriesAtTheNewAddress() = runBlocking {
        // Discovery still lists the old port: Android does not re-resolve a receiver that
        // re-advertised on a new port until discovery restarts.
        val stale = MacService(name = "Test Mac", host = "192.0.2.10", port = 64861, macID = "mac-1")
        val moved = stale.copy(port = 64862)
        val repository = FakeAndroidCarrierRepository(emptyList()).apply {
            hasTrustToken = true
            unreachableAttempts = 1
            servicesAfterRefresh = listOf(moved)
        }
        val viewModel = makeViewModel(repository = repository, reconnectWindowMillis = 5_000)
        viewModel.selectMac(stale)

        viewModel.connect().join()

        assertEquals(2, repository.connectAttempts)
        assertEquals(1, repository.refreshDiscoveryAttempts)
        assertEquals(64862, repository.lastConnectedService?.port)
        assertEquals(AndroidConnectionStatus.Connected, viewModel.uiState.value.connectionStatus)
        assertEquals(null, viewModel.uiState.value.connectionFailureMessage)
    }

    @Test
    fun firstAttemptAtAPairedReceiverUsesTheShortTimeout() = runBlocking {
        val repository = FakeAndroidCarrierRepository(emptyList()).apply {
            hasTrustToken = true
            unreachableAttempts = 1
        }
        val viewModel = makeViewModel(repository = repository)
        viewModel.selectMac(repository.mac)

        viewModel.connect().join()

        assertEquals(
            listOf(AndroidComposerViewModel.CACHED_ADDRESS_CONNECT_TIMEOUT_MILLIS, AndroidV2CarrierClient.CONNECT_TIMEOUT_MS),
            repository.connectTimeouts,
        )
        assertEquals(AndroidConnectionStatus.Connected, viewModel.uiState.value.connectionStatus)
    }

    @Test
    fun rejectedConnectionIsNotRetried() = runBlocking {
        val repository = FakeAndroidCarrierRepository(emptyList()).apply {
            hasTrustToken = true
            nextConnectResult = AndroidConnectResult.Rejected(CoreCloseReason.PAIRING_REJECTED)
        }
        val viewModel = makeViewModel(repository = repository)
        viewModel.selectMac(repository.mac)

        viewModel.connect().join()

        assertEquals(1, repository.connectAttempts)
        assertEquals(0, repository.refreshDiscoveryAttempts)
    }

    @Test
    fun acceptedPairingMarksMacTrusted() = runBlocking {
        val repository = FakeAndroidCarrierRepository()
        val viewModel = makeViewModel(repository = repository)
        viewModel.selectMac(repository.mac)

        viewModel.connect().join()

        assertTrue(repository.hasTrustToken)
        assertFalse(viewModel.uiState.value.canConnect)
    }

    @Test
    fun invalidSavedTrustTokenClearsTrustedMacAndAllowsRepairing() = runBlocking {
        val repository = FakeAndroidCarrierRepository(emptyList()).apply {
            hasTrustToken = true
            nextConnectResult = AndroidConnectResult.Rejected(CoreCloseReason.NOT_PAIRED, pairingRemoved = true)
        }
        val viewModel = makeViewModel(repository = repository)
        viewModel.selectMac(repository.mac)

        viewModel.connect().join()

        val rejectedState = viewModel.uiState.value
        assertFalse(repository.hasTrustToken)
        assertFalse(rejectedState.trustedMacs.any { it.id == repository.mac.id })
        assertTrue(rejectedState.canConnect)
        assertEquals(CarrierCopy.Sender.pairingInvalid("Test Mac"), rejectedState.connectionFailureMessage)

        repository.nextConnectResult = AndroidConnectResult.Connected
        viewModel.connect().join()

        assertEquals(true, repository.lastConnectWasPairing)
        assertTrue(repository.hasTrustToken)
    }

    @Test
    fun serviceDiscoveryChangesAreRecordedInDiagnostics() {
        val repository = FakeAndroidCarrierRepository(emptyList())
        val viewModel = makeViewModel(repository = repository)

        repository.publishServices(listOf(repository.mac))

        assertTrue(viewModel.exportDiagnosticsText().contains("discovery.services"))
        assertTrue(viewModel.exportDiagnosticsText().contains("Test Mac@127.0.0.1:17641"))
    }

    @Test
    fun discoveryErrorsAreRecordedInDiagnostics() {
        val repository = FakeAndroidCarrierRepository(emptyList())
        val viewModel = makeViewModel(repository = repository)

        repository.publishDiscoveryError("解析服务失败：3")

        assertTrue(viewModel.exportDiagnosticsText().contains("discovery.error"))
        assertTrue(viewModel.exportDiagnosticsText().contains("解析服务失败：3"))
    }

    @Test
    fun singleDiscoveredTrustedMacConnectsAutomatically() = runBlocking {
        val repository = FakeAndroidCarrierRepository(emptyList()).apply {
            hasTrustToken = true
        }
        val viewModel = makeViewModel(repository = repository)

        repository.publishServices(listOf(repository.mac))

        assertEquals(1, repository.connectAttempts)
        assertEquals(false, repository.lastConnectWasPairing)
        assertEquals(AndroidConnectionStatus.Connected, viewModel.uiState.value.connectionStatus)
        assertEquals(repository.mac, viewModel.uiState.value.selectedMac)
    }

    @Test
    fun singleDiscoveredUntrustedMacBecomesCurrentPairingTarget() = runBlocking {
        val repository = FakeAndroidCarrierRepository(emptyList())
        val viewModel = makeViewModel(repository = repository)

        repository.publishServices(listOf(repository.mac))

        assertEquals(repository.mac, viewModel.uiState.value.selectedMac)
        assertEquals(0, repository.connectAttempts)
        assertEquals(AndroidConnectionStatus.Idle, viewModel.uiState.value.connectionStatus)
        assertEquals(repository.mac.name, viewModel.uiState.value.headerStatusText)
        // Pairing happens on connect, so an unpaired Mac can be connected right away.
        assertTrue(viewModel.uiState.value.canConnect)

        viewModel.connect().join()

        assertEquals(1, repository.connectAttempts)
        assertEquals(true, repository.lastConnectWasPairing)
        assertEquals(AndroidConnectionStatus.Connected, viewModel.uiState.value.connectionStatus)
        assertTrue(viewModel.exportDiagnosticsText().contains("discovery.autoSelected"))
    }

    @Test
    fun everyDiscoveredTrustedMacConnectsAndTheFirstBecomesTheTarget() {
        val secondMac = MacService(name = "Other Mac", host = "127.0.0.2", port = 17641, macID = "mac-2")
        val repository = FakeAndroidCarrierRepository(emptyList()).apply {
            hasTrustToken = true
        }
        val viewModel = makeViewModel(repository = repository)

        repository.publishServices(listOf(repository.mac, secondMac))

        assertEquals(2, repository.connectAttempts)
        assertEquals(2, viewModel.uiState.value.connectedMacs.size)
        assertEquals(repository.mac.id, viewModel.uiState.value.selectedMac?.id)
        assertEquals(AndroidConnectionStatus.Connected, viewModel.uiState.value.connectionStatus)
    }

    @Test
    fun firstConnectedMacInTheOrderBecomesTheTargetAfterRestart() {
        val firstMac = MacService(name = "First Mac", host = "127.0.0.3", port = 17641, macID = "mac-1")
        val secondMac = MacService(name = "Other Mac", host = "127.0.0.2", port = 17641, macID = "mac-2")
        val repository = FakeAndroidCarrierRepository(emptyList()).apply {
            hasTrustToken = true
            receiverOrder = listOf("mac-2", "mac-1")
        }
        val viewModel = makeViewModel(repository = repository)

        repository.publishServices(listOf(firstMac, secondMac))

        assertEquals(2, viewModel.uiState.value.connectedMacs.size)
        assertEquals(secondMac.id, viewModel.uiState.value.selectedMac?.id)
    }

    @Test
    fun pickedMacIsTheTargetAgainAfterReconnectingLast() = runBlocking {
        val firstMac = MacService(name = "First Mac", host = "127.0.0.3", port = 17641, macID = "mac-1")
        val secondMac = MacService(name = "Other Mac", host = "127.0.0.2", port = 17641, macID = "mac-2")
        val repository = FakeAndroidCarrierRepository(emptyList()).apply { hasTrustToken = true }
        val viewModel = makeViewModel(repository = repository)
        repository.publishServices(listOf(firstMac, secondMac))
        viewModel.selectMac(secondMac)
        assertEquals(listOf("mac-2", "mac-1"), repository.receiverOrder)
        viewModel.updateText("hello")
        viewModel.send().join()
        assertEquals(1, repository.sendAttempts)

        repository.publishConnectedServices(emptyList())
        repository.publishConnectedServices(listOf(firstMac))
        repository.publishConnectedServices(listOf(firstMac, secondMac))

        assertEquals(secondMac.id, viewModel.uiState.value.selectedMac?.id)
        viewModel.updateText("again")
        viewModel.send().join()
        assertNull(viewModel.uiState.value.targetConfirmation)
        assertEquals(secondMac.id, repository.lastSendTarget?.id)
    }

    @Test
    fun onlyConnectedMacStandingInForTheConfirmedOneAsks() = runBlocking {
        val firstMac = MacService(name = "First Mac", host = "127.0.0.3", port = 17641, macID = "mac-1")
        val secondMac = MacService(name = "Other Mac", host = "127.0.0.2", port = 17641, macID = "mac-2")
        val repository = FakeAndroidCarrierRepository(emptyList()).apply { hasTrustToken = true }
        val viewModel = makeViewModel(repository = repository)
        repository.publishServices(listOf(firstMac, secondMac))
        viewModel.selectMac(secondMac)
        viewModel.disconnect(secondMac)
        assertEquals(firstMac.id, viewModel.uiState.value.selectedMac?.id)

        viewModel.updateText("hello")
        viewModel.send().join()

        assertEquals(0, repository.sendAttempts)
        assertEquals(AndroidTargetConfirmation(pressesReturn = false), viewModel.uiState.value.targetConfirmation)
        assertEquals(listOf("mac-2", "mac-1"), repository.receiverOrder)
    }

    @Test
    fun unreachableTargetFallsBackToAComputerThatIsStillConnected() = runBlocking {
        val missingMac = MacService(name = "Missing Mac", host = "127.0.0.4", port = 17641, macID = "mac-1")
        val liveMac = MacService(name = "Live Mac", host = "127.0.0.2", port = 17641, macID = "mac-2")
        val repository = FakeAndroidCarrierRepository(emptyList()).apply {
            hasTrustToken = true
            unreachableAttempts = Int.MAX_VALUE
            servicesAfterRefresh = emptyList()
        }
        val viewModel = makeViewModel(repository = repository)
        repository.publishConnectedServices(listOf(liveMac))
        viewModel.selectMac(missingMac)

        viewModel.connect().join()

        val state = viewModel.uiState.value
        assertEquals(liveMac.id, state.selectedMac?.id)
        assertEquals(AndroidConnectionStatus.Connected, state.connectionStatus)
        assertEquals(null, state.connectionFailureMessage)
    }

    @Test
    fun computerConnectingAfterTheTargetWasNotFoundBecomesTheTarget() = runBlocking {
        val missingMac = MacService(name = "Missing Mac", host = "127.0.0.4", port = 17641, macID = "mac-1")
        val liveMac = MacService(name = "Live Mac", host = "127.0.0.2", port = 17641, macID = "mac-2")
        val repository = FakeAndroidCarrierRepository(emptyList()).apply {
            hasTrustToken = true
            unreachableAttempts = Int.MAX_VALUE
            servicesAfterRefresh = emptyList()
        }
        val viewModel = makeViewModel(repository = repository)
        viewModel.selectMac(missingMac)
        viewModel.connect().join()
        assertEquals(AndroidConnectionFailureKind.NotFound, viewModel.uiState.value.connectionFailureKind)

        repository.publishConnectedServices(listOf(liveMac))

        assertEquals(liveMac.id, viewModel.uiState.value.selectedMac?.id)
        assertEquals(AndroidConnectionStatus.Connected, viewModel.uiState.value.connectionStatus)
    }

    @Test
    fun firstSendWithTwoConnectedMacsAsksWhichOneThenSendsThere() = runBlocking {
        val firstMac = MacService(name = "First Mac", host = "127.0.0.3", port = 17641, macID = "mac-1")
        val secondMac = MacService(name = "Other Mac", host = "127.0.0.2", port = 17641, macID = "mac-2")
        val repository = FakeAndroidCarrierRepository(emptyList()).apply { hasTrustToken = true }
        val viewModel = makeViewModel(repository = repository)
        repository.publishServices(listOf(firstMac, secondMac))

        viewModel.updateText("hello")
        viewModel.send(pressesReturn = true).join()

        assertEquals(0, repository.sendAttempts)
        assertEquals(AndroidTargetConfirmation(pressesReturn = true), viewModel.uiState.value.targetConfirmation)

        viewModel.confirmSend(secondMac)?.join()

        assertNull(viewModel.uiState.value.targetConfirmation)
        assertEquals(secondMac.id, repository.lastSendTarget?.id)
        assertEquals(CarrierPostPasteAction.PressReturn, repository.lastPostPasteAction)

        viewModel.updateText("again")
        viewModel.send().join()
        assertNull(viewModel.uiState.value.targetConfirmation)
        assertEquals(2, repository.sendAttempts)
    }

    @Test
    fun sendAfterIdleAsksAgainAndCancelKeepsText() = runBlocking {
        var now = 0L
        val firstMac = MacService(name = "First Mac", host = "127.0.0.3", port = 17641, macID = "mac-1")
        val secondMac = MacService(name = "Other Mac", host = "127.0.0.2", port = 17641, macID = "mac-2")
        val repository = FakeAndroidCarrierRepository(emptyList()).apply { hasTrustToken = true }
        val viewModel = makeViewModel(repository = repository, nowMillis = { now }, sendTargetConfirmationIdleMillis = 100)
        repository.publishServices(listOf(firstMac, secondMac))
        viewModel.selectMac(firstMac)

        viewModel.updateText("hello")
        viewModel.send().join()
        assertEquals(1, repository.sendAttempts)

        now = 250
        viewModel.updateText("later")
        viewModel.send().join()
        assertEquals(AndroidTargetConfirmation(pressesReturn = false), viewModel.uiState.value.targetConfirmation)
        viewModel.dismissTargetConfirmation()
        assertNull(viewModel.uiState.value.targetConfirmation)
        assertEquals(1, repository.sendAttempts)
        assertEquals("later", viewModel.uiState.value.text)
    }

    @Test
    fun disconnectedMacStaysDisconnectedUntilReconnected() {
        val secondMac = MacService(name = "Other Mac", host = "127.0.0.2", port = 17641, macID = "mac-2")
        val repository = FakeAndroidCarrierRepository(emptyList()).apply { hasTrustToken = true }
        val viewModel = makeViewModel(repository = repository)
        repository.publishServices(listOf(repository.mac, secondMac))

        viewModel.disconnect(secondMac)
        repository.publishServices(listOf(repository.mac, secondMac.copy(port = 17650)))
        viewModel.beginSearchHold()

        assertEquals(setOf("mac-2"), repository.disconnectedMacIDs)
        assertEquals(listOf(repository.mac.id), viewModel.uiState.value.connectedMacs.map { it.id })
        assertEquals(repository.mac.id, viewModel.uiState.value.selectedMac?.id)

        viewModel.reconnect(secondMac)

        assertEquals(emptySet<String>(), repository.disconnectedMacIDs)
        assertEquals(2, viewModel.uiState.value.connectedMacs.size)
        // Connecting it again does not take over the target.
        assertEquals(repository.mac.id, viewModel.uiState.value.selectedMac?.id)
    }

    @Test
    fun disconnectingTheTargetSwitchesToAnotherConnectedMac() {
        val secondMac = MacService(name = "Other Mac", host = "127.0.0.2", port = 17641, macID = "mac-2")
        val firstMac = MacService(name = "First Mac", host = "127.0.0.3", port = 17641, macID = "mac-1")
        val repository = FakeAndroidCarrierRepository(emptyList()).apply { hasTrustToken = true }
        val viewModel = makeViewModel(repository = repository)
        repository.publishServices(listOf(firstMac, secondMac))
        assertEquals(firstMac.id, viewModel.uiState.value.selectedMac?.id)

        viewModel.disconnect(firstMac)

        assertEquals(secondMac.id, viewModel.uiState.value.selectedMac?.id)
        assertEquals(AndroidConnectionStatus.Connected, viewModel.uiState.value.connectionStatus)
        assertEquals(listOf(secondMac.id), viewModel.uiState.value.connectedMacs.map { it.id })
    }

    @Test
    fun forgettingAPairedEntryClosesTheConnectionOfTheDiscoveredVariant() {
        // A paired entry carries no app variant, so its ID differs from the discovered service's.
        val discovered = MacService(name = "Debug Mac", host = "127.0.0.2", port = 17641, macID = "mac-2", appVariant = "debug")
        val pairedEntry = MacService(name = "Debug Mac", host = "127.0.0.2", port = 17641, macID = "mac-2")
        val repository = FakeAndroidCarrierRepository(emptyList()).apply { hasTrustToken = true }
        val viewModel = makeViewModel(repository = repository)
        repository.publishServices(listOf(discovered))
        assertEquals(listOf(discovered.id), viewModel.uiState.value.connectedMacs.map { it.id })

        viewModel.forgetMac(pairedEntry)

        assertEquals(emptyList<MacService>(), viewModel.uiState.value.connectedMacs)
        assertEquals(null, viewModel.uiState.value.selectedMac)
    }

    @Test
    fun trustedMacCanAutoConnectAfterUntrustedMacWasAutoSelected() {
        val trustedMac = MacService(name = "Trusted Mac", host = "127.0.0.2", port = 17641, macID = "mac-2")
        val repository = FakeAndroidCarrierRepository(emptyList()).apply {
            trustedServices = listOf(trustedMac)
        }
        val viewModel = makeViewModel(repository = repository)

        repository.publishServices(listOf(repository.mac))

        assertEquals(repository.mac, viewModel.uiState.value.selectedMac)
        assertEquals(0, repository.connectAttempts)

        repository.publishServices(listOf(repository.mac, trustedMac))

        assertEquals(1, repository.connectAttempts)
        assertEquals(trustedMac, repository.lastConnectedService)
        assertEquals(AndroidConnectionStatus.Connected, viewModel.uiState.value.connectionStatus)
        assertEquals(trustedMac, viewModel.uiState.value.selectedMac)
    }

    @Test
    fun startDoesNotExposeRememberedMacAsCurrentTargetWhenItIsNotDiscovered() {
        val repository = FakeAndroidCarrierRepository(emptyList()).apply {
            hasTrustToken = true
        }
        val viewModel = makeViewModel(repository = repository)

        viewModel.start()

        assertEquals(0, repository.connectAttempts)
        assertEquals(null, repository.lastConnectWasPairing)
        assertEquals(listOf(repository.mac), viewModel.uiState.value.trustedMacs)
        assertEquals(emptyList<MacService>(), viewModel.uiState.value.services)
        assertEquals(null, viewModel.uiState.value.selectedMac)
        assertEquals(AndroidConnectionStatus.Searching, viewModel.uiState.value.connectionStatus)
        assertEquals("未发现设备", viewModel.uiState.value.headerStatusText)
        assertFalse(viewModel.uiState.value.canConnect)
    }

    @Test
    fun becomingActiveRefreshesDiscoveryWhenDisconnected() {
        val repository = FakeAndroidCarrierRepository(emptyList())
        val viewModel = makeViewModel(repository = repository)

        viewModel.handleAppBecameActive()

        assertEquals(1, repository.refreshDiscoveryAttempts)
        assertEquals(AndroidConnectionStatus.Searching, viewModel.uiState.value.connectionStatus)
        assertEquals("正在查找设备", viewModel.uiState.value.headerStatusText)
        assertTrue(viewModel.exportDiagnosticsText().contains("app.foregroundDiscoveryRefresh"))
    }

    @Test
    fun becomingActiveReconnectsSelectedTrustedMac() = runBlocking {
        val repository = FakeAndroidCarrierRepository(emptyList()).apply {
            hasTrustToken = true
        }
        val viewModel = makeViewModel(repository = repository)

        viewModel.selectMac(repository.mac)
        viewModel.handleAppBecameActive()

        assertEquals(1, repository.connectAttempts)
        assertEquals(false, repository.lastConnectWasPairing)
        assertEquals(AndroidConnectionStatus.Connected, viewModel.uiState.value.connectionStatus)
        assertEquals(repository.mac.name, viewModel.uiState.value.headerStatusText)
        assertTrue(viewModel.exportDiagnosticsText().contains("app.foregroundTrustedReconnect"))
    }

    @Test
    fun becomingActiveKeepsConnectedMacWithoutRefreshingDiscovery() = runBlocking {
        val repository = FakeAndroidCarrierRepository().apply {
            hasTrustToken = true
        }
        val viewModel = makeViewModel(repository = repository)

        viewModel.selectMac(repository.mac)
        viewModel.connect().join()
        viewModel.handleAppBecameActive()

        assertEquals(0, repository.refreshDiscoveryAttempts)
        assertEquals(AndroidConnectionStatus.Connected, viewModel.uiState.value.connectionStatus)
        assertEquals(repository.mac.name, viewModel.uiState.value.headerStatusText)
    }

    @Test
    fun automaticInvalidSavedTrustTokenShowsRepairingState() = runBlocking {
        val repository = FakeAndroidCarrierRepository(emptyList()).apply {
            hasTrustToken = true
            nextConnectResult = AndroidConnectResult.Rejected(CoreCloseReason.NOT_PAIRED, pairingRemoved = true)
        }
        val viewModel = makeViewModel(repository = repository)

        viewModel.start()
        repository.publishServices(listOf(repository.mac))

        assertFalse(repository.hasTrustToken)
        assertEquals(AndroidConnectionStatus.Idle, viewModel.uiState.value.connectionStatus)
        assertEquals("连接失败", viewModel.uiState.value.headerStatusText)
        assertEquals(CarrierCopy.Sender.pairingInvalid("Test Mac"), viewModel.uiState.value.connectionFailureMessage)
    }

    @Test
    fun selectedTargetStaysSelectedWithoutSendingWhenDiscoveryDisappears() {
        val repository = FakeAndroidCarrierRepository(emptyList())
        val viewModel = makeViewModel(repository = repository)

        viewModel.start()
        repository.publishServices(listOf(repository.mac))
        viewModel.selectMac(repository.mac)

        assertEquals(repository.mac, viewModel.uiState.value.selectedMac)
        assertTrue(viewModel.uiState.value.canConnect)

        repository.publishServices(emptyList())

        assertEquals(repository.mac, viewModel.uiState.value.selectedMac)
        assertFalse(viewModel.uiState.value.canSend)
        assertEquals(repository.mac.name, viewModel.uiState.value.headerStatusText)
    }

    @Test
    fun discoveryPreconditionUpdatesUiSelfCheck() {
        val repository = FakeAndroidCarrierRepository(emptyList())
        val viewModel = makeViewModel(repository = repository)

        repository.publishDiscoveryPrecondition(AndroidDiscoveryPrecondition.NotLocalNetwork)

        assertEquals(AndroidDiscoveryPrecondition.NotLocalNetwork, viewModel.uiState.value.discoveryPrecondition)
        assertEquals(
            "未检测到局域网",
            AndroidConnectionSelfCheck.findings(viewModel.uiState.value).first().title,
        )
    }

    @Test
    fun connectedTargetStaysVisibleWhenDiscoveryListClears() = runBlocking {
        val repository = FakeAndroidCarrierRepository().apply {
            hasTrustToken = true
        }
        val viewModel = makeViewModel(repository = repository)

        viewModel.selectMac(repository.mac)
        viewModel.connect().join()
        repository.publishServices(emptyList())

        assertEquals(AndroidConnectionStatus.Connected, viewModel.uiState.value.connectionStatus)
        assertEquals(repository.mac, viewModel.uiState.value.selectedMac)
        assertEquals(repository.mac.name, viewModel.uiState.value.headerStatusText)
        assertFalse(viewModel.uiState.value.canConnect)
    }

    @Test
    fun multipleConnectedMacsCanBeSelectedAndOneDisconnectDoesNotSwitchTarget() = runBlocking {
        val repository = FakeAndroidCarrierRepository(emptyList())
        val viewModel = makeViewModel(repository = repository)
        val second = MacService("Test Mac", "127.0.0.2", 17641, macID = "second")
        viewModel.selectMac(repository.mac)
        viewModel.connect().join()
        viewModel.selectMac(second)
        viewModel.connect().join()
        assertEquals(2, viewModel.uiState.value.connectedMacs.size)
        viewModel.updateText("to second")
        viewModel.send().join()
        assertEquals(second.id, repository.lastSendTarget?.id)
        viewModel.disconnectSelectedMac()
        viewModel.updateText("offline")
        assertEquals(second.id, viewModel.uiState.value.selectedMac?.id)
        assertFalse(viewModel.uiState.value.canSend)
        assertEquals(listOf(repository.mac), viewModel.uiState.value.connectedMacs)
        viewModel.selectMac(repository.mac)
        assertTrue(viewModel.uiState.value.canSend)
    }

    @Test
    fun secondReceiverAuthenticationFailureLeavesFirstConnectionUsable() = runBlocking {
        val repository = FakeAndroidCarrierRepository(emptyList())
        val viewModel = makeViewModel(repository = repository)
        viewModel.selectMac(repository.mac)
        viewModel.connect().join()
        viewModel.updateText("hello")
        viewModel.refreshDiscovery()
        assertTrue(viewModel.uiState.value.canSend)
        val second = MacService("Other Mac", "127.0.0.2", 17641, macID = "second")
        viewModel.selectMac(second)
        repository.nextConnectResult = AndroidConnectResult.Rejected(CoreCloseReason.PAIRING_REJECTED)
        viewModel.connect().join()
        assertEquals(listOf(repository.mac), viewModel.uiState.value.connectedMacs)
        assertEquals(second, viewModel.uiState.value.selectedMac)
        assertFalse(viewModel.uiState.value.canSend)
        viewModel.selectMac(repository.mac)
        assertTrue(viewModel.uiState.value.canSend)
    }

    @Test
    fun connectedReceiverRenameUpdatesHeaderWithoutSwitchingTarget() = runBlocking {
        val repository = FakeAndroidCarrierRepository(emptyList())
        val old = MacService("Old Mac", "host", 17641, macID = "stable")
        val viewModel = makeViewModel(repository)
        viewModel.selectMac(old)
        viewModel.connect().join()
        repository.publishConnectedServices(listOf(old.copy(name = "书房设备")))
        assertEquals(old.id, viewModel.uiState.value.selectedMac?.id)
        assertEquals("书房设备", viewModel.uiState.value.headerStatusText)
        assertEquals(AndroidConnectionStatus.Connected, viewModel.uiState.value.connectionStatus)
    }

    @Test
    fun searchStopsAfterTimeoutWhenNothingConnects() = runBlocking {
        val repository = FakeAndroidCarrierRepository(emptyList())
        val viewModel = makeViewModel(repository = repository, searchTimeoutMillis = 50)

        viewModel.start()
        delay(200)

        val state = viewModel.uiState.value
        assertTrue(state.searchTimedOut)
        assertEquals(1, repository.stopDiscoveryAttempts)
        assertEquals(AndroidComposerViewModel.SEARCH_TIMED_OUT_TITLE, connectionDisplayText(state))
        assertEquals(AndroidComposerViewModel.SEARCH_TIMED_OUT_MESSAGE, state.connectionFailureMessage)
        assertTrue(viewModel.exportDiagnosticsText().contains("discovery.timeout"))
    }

    @Test
    fun searchKeepsRunningWhileConnected() = runBlocking {
        val repository = FakeAndroidCarrierRepository()
        val viewModel = makeViewModel(repository = repository, searchTimeoutMillis = 50)
        viewModel.selectMac(repository.mac)
        viewModel.connect().join()

        viewModel.start()
        delay(200)

        assertFalse(viewModel.uiState.value.searchTimedOut)
        assertEquals(0, repository.stopDiscoveryAttempts)
        viewModel.close()
    }

    @Test
    fun searchDoesNotReportNotFoundWhileComputersAreListed() = runBlocking {
        val repository = FakeAndroidCarrierRepository()
        val viewModel = makeViewModel(repository = repository, searchTimeoutMillis = 50)

        viewModel.start()
        delay(200)

        assertFalse(viewModel.uiState.value.searchTimedOut)
        assertEquals(0, repository.stopDiscoveryAttempts)
        viewModel.close()
    }

    @Test
    fun headerRetryNeverStartsPairingWithAnUnpairedComputer() {
        val repository = FakeAndroidCarrierRepository()
        val viewModel = makeViewModel(repository = repository)
        assertEquals(repository.mac.id, viewModel.uiState.value.selectedMac?.id)
        assertEquals("未连接", connectionDisplayText(viewModel.uiState.value))

        viewModel.retryFromHeader()

        assertEquals(0, repository.connectAttempts)
        assertEquals(1, repository.refreshDiscoveryAttempts)
    }

    @Test
    fun headerRetryReconnectsToAPairedComputer() = runBlocking {
        val repository = FakeAndroidCarrierRepository().apply { hasTrustToken = true }
        val viewModel = makeViewModel(repository = repository)
        repository.closeConnection(repository.mac)
        viewModel.disconnectSelectedMac()
        val attemptsBefore = repository.connectAttempts

        viewModel.retryFromHeader()

        assertEquals(attemptsBefore + 1, repository.connectAttempts)
    }

    @Test
    fun refreshAfterTimeoutSearchesAgain() = runBlocking {
        val repository = FakeAndroidCarrierRepository(emptyList())
        val viewModel = makeViewModel(repository = repository, searchTimeoutMillis = 50)
        viewModel.start()
        delay(200)

        viewModel.refreshDiscovery()

        assertFalse(viewModel.uiState.value.searchTimedOut)
        assertEquals(AndroidConnectionStatus.Searching, viewModel.uiState.value.connectionStatus)
        assertEquals(1, repository.refreshDiscoveryAttempts)
    }

    @Test
    fun macPickerHoldsTheSearchOpenAndRestartsATimedOutSearch() = runBlocking {
        val repository = FakeAndroidCarrierRepository(emptyList())
        val viewModel = makeViewModel(repository = repository, searchTimeoutMillis = 50)
        viewModel.start()
        delay(200)
        assertTrue(viewModel.uiState.value.searchTimedOut)

        viewModel.beginSearchHold()
        assertFalse(viewModel.uiState.value.searchTimedOut)
        delay(200)
        assertFalse(viewModel.uiState.value.searchTimedOut)

        viewModel.endSearchHold()
        delay(200)
        assertTrue(viewModel.uiState.value.searchTimedOut)
        viewModel.close()
    }

    @Test
    fun backgroundStopsDiscoveryAndForegroundStartsItAgain() = runBlocking {
        val repository = FakeAndroidCarrierRepository(emptyList())
        val viewModel = makeViewModel(repository = repository, searchTimeoutMillis = 50)
        viewModel.start()

        viewModel.handleAppEnteredBackground()
        delay(200)
        assertEquals(1, repository.stopDiscoveryAttempts)
        assertFalse("No timeout fires in background", viewModel.uiState.value.searchTimedOut)

        viewModel.handleAppBecameActive()
        assertEquals(2, repository.startDiscoveryAttempts)
        assertEquals(AndroidConnectionStatus.Searching, viewModel.uiState.value.connectionStatus)
        viewModel.close()
    }

    @Test
    fun reconnectWaitsTheSharedBackoffBetweenAttempts() = runBlocking {
        val repository = FakeAndroidCarrierRepository(emptyList()).apply {
            hasTrustToken = true
            unreachableAttempts = 3
        }
        val viewModel = makeViewModel(
            repository = repository,
            reconnectWindowMillis = 5_000,
            reconnectBackoffMillis = listOf(50, 150),
        )
        viewModel.selectMac(repository.mac)

        val started = System.nanoTime()
        viewModel.connect().join()
        val elapsedMillis = (System.nanoTime() - started) / 1_000_000

        // Three failures, then pauses of 50, 150 and 150 ms (the last value repeats).
        assertEquals(4, repository.connectAttempts)
        assertTrue("elapsed=$elapsedMillis", elapsedMillis >= 350)
        assertEquals(AndroidConnectionStatus.Connected, viewModel.uiState.value.connectionStatus)
    }

    @Test
    fun anotherPairedComputerThatDropsIsRedialedOnTheBackoff() = runBlocking {
        val secondMac = MacService(name = "Other Mac", host = "127.0.0.2", port = 17641, macID = "mac-2")
        val repository = FakeAndroidCarrierRepository(emptyList()).apply { hasTrustToken = true }
        val viewModel = makeViewModel(repository = repository, reconnectWindowMillis = 2_000, reconnectBackoffMillis = listOf(30))
        repository.publishServices(listOf(repository.mac, secondMac))
        assertEquals(2, viewModel.uiState.value.connectedMacs.size)

        repository.unreachableAttempts = repository.connectAttempts + 2
        repository.publishConnectedServices(listOf(repository.mac))
        delay(400)

        assertEquals(5, repository.connectAttempts)
        assertEquals(2, viewModel.uiState.value.connectedMacs.size)
    }

    @Test
    fun connectionsCloseAfterTheBackgroundGraceAndReconnectQuietlyOnReturn() = runBlocking {
        val repository = FakeAndroidCarrierRepository().apply { hasTrustToken = true }
        val viewModel = makeViewModel(repository = repository, backgroundDisconnectGraceMillis = 50)
        viewModel.selectMac(repository.mac)
        viewModel.connect().join()

        viewModel.handleAppEnteredBackground()
        delay(150)
        assertTrue(repository.connectedServices.value.isEmpty())
        assertEquals(AndroidConnectionStatus.Connected, viewModel.uiState.value.connectionStatus)

        val statuses = recordStatuses(viewModel)
        viewModel.handleAppBecameActive()

        assertEquals(2, repository.connectAttempts)
        assertEquals(listOf(AndroidConnectionStatus.Connected), statuses.distinct())
    }

    @Test
    fun returningWithinTheBackgroundGraceKeepsTheConnection() = runBlocking {
        val repository = FakeAndroidCarrierRepository().apply { hasTrustToken = true }
        val viewModel = makeViewModel(repository = repository, backgroundDisconnectGraceMillis = 300)
        viewModel.selectMac(repository.mac)
        viewModel.connect().join()
        repository.lastHeard = System.currentTimeMillis()

        viewModel.handleAppEnteredBackground()
        delay(50)
        viewModel.handleAppBecameActive()
        delay(400)

        assertEquals(1, repository.connectAttempts)
        assertEquals(listOf(repository.mac.id), repository.connectedServices.value.map { it.id })
    }

    private val newMac = MacService(name = "New Mac", host = "127.0.0.9", port = 17641, macID = "new-mac")

    @Test
    fun phoneWithPairedMacsOffersOthersOnlyAfterItsOwnSearchEnded() = runBlocking {
        val repository = FakeAndroidCarrierRepository(emptyList()).apply { trustedServices = listOf(mac); hasTrustToken = true }
        val viewModel = makeViewModel(repository = repository, searchTimeoutMillis = 100)
        viewModel.start()

        repository.publishServices(listOf(newMac))
        assertEquals(AndroidConnectionStatus.Searching, viewModel.uiState.value.connectionStatus)
        assertEquals(CarrierCopy.Sender.searchSearching, connectionDisplayText(viewModel.uiState.value))
        assertNull(viewModel.uiState.value.selectedMac)
        assertNull(viewModel.uiState.value.pairingOffer)

        delay(200)
        assertEquals(AndroidPairingOffer.Nearby(listOf(newMac)), viewModel.uiState.value.pairingOffer)
        assertFalse(viewModel.uiState.value.searchTimedOut)

        viewModel.refreshDiscovery()
        assertNull(viewModel.uiState.value.pairingOffer)
        viewModel.close()
    }

    @Test
    fun phoneThatNeverPairedOffersNearbyAtOnceAndTheConnectionsPageWhenNothingIsFound() = runBlocking {
        val repository = FakeAndroidCarrierRepository(emptyList())
        val viewModel = makeViewModel(repository = repository, searchTimeoutMillis = 100)
        viewModel.start()

        repository.publishServices(listOf(newMac))
        assertEquals(AndroidPairingOffer.Nearby(listOf(newMac)), viewModel.uiState.value.pairingOffer)

        repository.publishServices(emptyList())
        delay(300)
        assertTrue(viewModel.uiState.value.searchTimedOut)
        assertEquals(AndroidPairingOffer.ConnectionsPage, viewModel.uiState.value.pairingOffer)
        viewModel.close()
    }

    @Test
    fun newMacIsAnnouncedWhileConnectedUntilAcknowledged() = runBlocking {
        val repository = FakeAndroidCarrierRepository().apply { hasTrustToken = true }
        val viewModel = makeViewModel(repository = repository)
        viewModel.selectMac(repository.mac)
        viewModel.connect().join()
        assertFalse(viewModel.uiState.value.announcesNewReceivers)

        repository.publishServices(listOf(repository.mac, newMac))
        assertTrue(viewModel.uiState.value.announcesNewReceivers)
        assertNull(viewModel.uiState.value.pairingOffer)

        viewModel.acknowledgeNearbyMacs()
        assertFalse(viewModel.uiState.value.announcesNewReceivers)
        assertEquals(listOf(newMac), viewModel.uiState.value.nearbyUnpairedMacs)
        assertTrue("new-mac" in repository.nearbyReceivers.acknowledged)
    }

    @Test
    fun hiddenMacIsNeitherOfferedNorKeepsTheSearchFromEnding() = runBlocking {
        val repository = FakeAndroidCarrierRepository(emptyList())
        val viewModel = makeViewModel(repository = repository, searchTimeoutMillis = 100)
        viewModel.start()
        repository.publishServices(listOf(newMac))
        assertEquals(newMac, viewModel.uiState.value.selectedMac)

        viewModel.hideNearbyMac(newMac)
        assertNull(viewModel.uiState.value.selectedMac)
        assertNull(viewModel.uiState.value.pairingOffer)
        assertEquals(listOf("new-mac" to "New Mac"), viewModel.uiState.value.hiddenNearbyMacs)

        delay(300)
        assertTrue(viewModel.uiState.value.searchTimedOut)

        viewModel.unhideNearbyMac("new-mac")
        assertEquals(listOf(newMac), viewModel.uiState.value.nearbyUnpairedMacs)
        assertTrue(viewModel.uiState.value.newNearbyMacs.isEmpty())
        viewModel.close()
    }

    @Test
    fun sendingWithoutAConnectionKeepsTheTextAndShowsANoticeOnceHomeIsBack() = runBlocking {
        var now = 0L
        val viewModel = makeViewModel(repository = FakeAndroidCarrierRepository(emptyList()), nowMillis = { now })
        viewModel.updateText("hello")
        viewModel.send().join()

        val state = viewModel.uiState.value
        assertEquals("hello", state.text)
        assertEquals(AndroidSendState.Idle, state.sendState)
        assertNull(state.connectionFailureMessage)
        assertTrue(state.outgoingHistory.isEmpty())

        // The home screen starts collecting only after the notice was made.
        val notices = mutableListOf<AndroidOperationNotice>()
        val collecting = launch(Dispatchers.Unconfined) { viewModel.operationNotices.collect { notices += it } }
        assertEquals(listOf(AndroidOperationNotice(CarrierCopy.Sender.sendNoConnection)), notices)
        collecting.cancel()

        // Much later it would be about something the person has moved on from.
        viewModel.send().join()
        now = 10_000
        val late = launch(Dispatchers.Unconfined) { viewModel.operationNotices.collect { notices += it } }
        assertEquals(1, notices.size)
        late.cancel()
    }

    @Test
    fun failedSendKeepsItsWarningAfterTyping() = runBlocking {
        val repository = FakeAndroidCarrierRepository().apply { hasTrustToken = true }
        val viewModel = makeViewModel(repository = repository)
        viewModel.selectMac(repository.mac)
        viewModel.connect().join()
        repository.sendFailure = CarrierUserFacingException("failed")
        viewModel.updateText("hello")
        viewModel.send().join()
        viewModel.updateText("hello again")
        assertTrue(viewModel.uiState.value.showsSendFailure)
    }

    @Test
    fun connectionFailureIsNotShownAsAFailedSend() = runBlocking {
        val offline = FakeAndroidCarrierRepository(emptyList()).apply {
            hasTrustToken = true
            unreachableAttempts = Int.MAX_VALUE
            servicesAfterRefresh = emptyList()
        }
        val disconnected = makeViewModel(repository = offline)
        disconnected.selectMac(offline.mac)
        disconnected.connect().join()
        assertNotNull(disconnected.uiState.value.connectionFailureMessage)
        assertFalse(disconnected.uiState.value.showsSendFailure)
    }

    private fun record(text: String, kind: AndroidRecordKind = AndroidRecordKind.Outgoing) = AndroidCarrierRecord(
        id = text, kind = kind,
        status = if (kind == AndroidRecordKind.Draft) AndroidRecordStatus.Draft else AndroidRecordStatus.Received,
        text = text, createdAt = "2026-06-01T01:00:00Z", updatedAt = "2026-06-01T01:00:00Z",
    )

    @Test
    fun loadingARecordAsksWheneverTheEditorHasOtherText() = runBlocking {
        val viewModel = makeViewModel()
        assertTrue(viewModel.loadIntoEditor(record("sent")))
        assertEquals("sent", viewModel.uiState.value.text)

        // Also when that text was only loaded and not changed.
        assertFalse(viewModel.loadIntoEditor(record("other")))
        assertEquals("sent", viewModel.uiState.value.text)
        assertEquals("sent", viewModel.uiState.value.recordToLoad?.editorText)

        viewModel.cancelLoading()
        assertNull(viewModel.uiState.value.recordToLoad)
        assertTrue(viewModel.loadIntoEditor(record("sent")))
    }

    @Test
    fun aDraftLeavesTheListWhenLoadedAndGoesBackUntouched() = runBlocking {
        val viewModel = makeViewModel()
        viewModel.updateText("one")
        viewModel.saveDraft().join()
        viewModel.updateText("two")
        viewModel.saveDraft().join()
        val (two, one) = viewModel.uiState.value.drafts

        assertTrue(viewModel.loadIntoEditor(one))
        assertEquals(listOf(two), viewModel.uiState.value.drafts)

        assertFalse(viewModel.loadIntoEditor(two))
        assertTrue(viewModel.saveDraftAndLoad(two))
        assertEquals("two", viewModel.uiState.value.text)
        assertEquals(listOf(one), viewModel.uiState.value.drafts)
    }

    @Test
    fun appendingAndReplacingCanBeUndone() = runBlocking {
        val viewModel = makeViewModel()
        viewModel.updateText("mine")
        assertTrue(viewModel.appendToEditor(record("sent")))
        assertEquals("mine\nsent", viewModel.uiState.value.text)
        viewModel.undoTextChange()
        assertEquals("mine", viewModel.uiState.value.text)

        assertTrue(viewModel.replaceEditorText(record("sent")))
        assertEquals("sent", viewModel.uiState.value.text)
        assertEquals(0, viewModel.uiState.value.draftCount)
        viewModel.undoTextChange()
        assertEquals("mine", viewModel.uiState.value.text)
    }

    @Test
    fun fullDraftsKeepTheEditorButStillAllowASwap() = runBlocking {
        val viewModel = makeViewModel()
        repeat(99) {
            viewModel.updateText("draft $it")
            viewModel.saveDraft().join()
        }
        viewModel.updateText("mine")
        assertFalse(viewModel.saveDraftAndLoad(record("sent")))
        assertEquals("mine", viewModel.uiState.value.text)
        assertTrue(viewModel.uiState.value.showsDraftsFull)

        assertTrue(viewModel.saveDraftAndLoad(viewModel.uiState.value.drafts.last()))
        assertEquals("draft 0", viewModel.uiState.value.text)
        assertEquals(99, viewModel.uiState.value.draftCount)
    }

    @Test
    fun aReceiptDoesNotClearTextLoadedDuringTheSendAndTheRecordKnowsItsTarget() = runBlocking {
        val repository = FakeAndroidCarrierRepository().apply { hasTrustToken = true }
        val viewModel = makeViewModel(repository = repository)
        viewModel.selectMac(repository.mac)
        viewModel.connect().join()
        repository.mutableReceiverTargets.value =
            mapOf(repository.mac.id to CarrierDeliveryTarget(CarrierDeliveryTarget.State.Editable, "Notes", "notes"))
        repository.sendGate = CompletableDeferred()
        viewModel.updateText("first")
        val sending = viewModel.send(targetConfirmed = true)
        while (viewModel.uiState.value.sendState != AndroidSendState.Sending) delay(1)

        assertTrue(viewModel.loadIntoEditor(record("second")))
        repository.sendGate?.complete(Unit)
        sending.join()

        assertEquals("second", viewModel.uiState.value.text)
        val sent = viewModel.uiState.value.outgoingHistory.first { it.text == "first" }
        assertEquals(repository.mac.name, sent.targetDeviceName)
        assertEquals("Notes", sent.targetAppName)
    }

    private fun makeViewModel(
        repository: FakeAndroidCarrierRepository = FakeAndroidCarrierRepository(),
        searchTimeoutMillis: Long = AndroidComposerViewModel.SEARCH_TIMEOUT_MILLIS,
        reconnectWindowMillis: Long = 10,
        reconnectBackoffMillis: List<Long> = listOf(10),
        silentReconnectGraceMillis: Long = AndroidComposerViewModel.SILENT_RECONNECT_GRACE_MILLIS,
        backgroundDisconnectGraceMillis: Long = AndroidComposerViewModel.BACKGROUND_DISCONNECT_GRACE_MILLIS,
        editorAutosaveStore: AndroidEditorAutosaveStore? = null,
        editorAutosaveSchedule: EditorAutosaveSchedule = EditorAutosaveSchedule(),
        nowMillis: () -> Long = { System.nanoTime() / 1_000_000 },
        sendTargetConfirmationIdleMillis: Long = AndroidComposerViewModel.SEND_TARGET_CONFIRMATION_IDLE_MILLIS,
    ): AndroidComposerViewModel {
        val recordsFile = temporaryFolder.newFile("records.json").also(File::delete)
        val diagnosticsFile = temporaryFolder.newFile("diagnostics.jsonl").also(File::delete)
        return AndroidComposerViewModel(
            repository = repository,
            recordStore = AndroidRecordStore(file = recordsFile),
            diagnosticLogStore = AndroidDiagnosticLogStore(file = diagnosticsFile),
            scope = CoroutineScope(Dispatchers.Unconfined),
            searchTimeoutMillis = searchTimeoutMillis,
            reconnectWindowMillis = reconnectWindowMillis,
            reconnectBackoffMillis = reconnectBackoffMillis,
            silentReconnectGraceMillis = silentReconnectGraceMillis,
            backgroundDisconnectGraceMillis = backgroundDisconnectGraceMillis,
            editorAutosaveStore = editorAutosaveStore,
            editorAutosaveSchedule = editorAutosaveSchedule,
            nowMillis = nowMillis,
            sendTargetConfirmationIdleMillis = sendTargetConfirmationIdleMillis,
        )
    }
}

private class FakeAndroidCarrierRepository(
    initialServices: List<MacService>? = null,
) : AndroidCarrierRepository {
    val mac = MacService(name = "Test Mac", host = "127.0.0.1", port = 17641)
    private val mutableServices = MutableStateFlow(initialServices ?: listOf(mac))
    private val mutableDiscoveryErrors = MutableStateFlow<String?>(null)
    private val mutableDiscoveryPrecondition = MutableStateFlow(AndroidDiscoveryPrecondition.Available)
    private val mutableConnectedServices = MutableStateFlow<List<MacService>>(emptyList())
    override val connectedServices: StateFlow<List<MacService>> = mutableConnectedServices
    val mutableReceiverTargets = MutableStateFlow<Map<String, CarrierDeliveryTarget>>(emptyMap())
    override val receiverTargets: StateFlow<Map<String, CarrierDeliveryTarget>> = mutableReceiverTargets
    override val services: StateFlow<List<MacService>> = mutableServices
    override val discoveryError: StateFlow<String?> = mutableDiscoveryErrors
    override val discoveryPrecondition: StateFlow<AndroidDiscoveryPrecondition> = mutableDiscoveryPrecondition
    override val deviceName: String = "Android Test"
    override val trustedMacs: List<MacService>
        get() = if (hasTrustToken) listOf(mac) else emptyList()
    override var manualHost: String = ""
    override var manualPort: String = "17641"
    override var senderDisplayName: String = ""
    override var launchesIntoInputMode: Boolean = true
        set(value) {
            field = value
            hasStoredLaunchesIntoInputMode = true
        }
    override var hasStoredLaunchesIntoInputMode: Boolean = true
    override var appearance: AppAppearance = AppAppearance.System
    override var targetWhileTyping: TargetWhileTyping = TargetWhileTyping.Button
    override var showsHideKeyboardButton: Boolean = false
    override var longPressSendsReturn: Boolean = false
    override var sendWithReturnGesture: SendWithReturnGesture = SendWithReturnGesture.LongPress
    override var showsKeepScreenOnToggle: Boolean = false
    override var keepsScreenOn: Boolean = false
    override var disconnectedMacIDs: Set<String> = emptySet()
    override var receiverOrder: List<String> = emptyList()
    override var nearbyReceivers: NearbyReceivers = NearbyReceivers()
    var hasTrustToken = false
    var trustedServices: List<MacService>? = null
    var sendFailure: Throwable? = null
    /** Holds a send until completed. */
    var sendGate: CompletableDeferred<Unit>? = null
    var connectFailure: Throwable? = null
    /** The first this-many sends find the connection already closed, before writing anything. */
    var closedSendsBeforeSuccess = 0
    var lastHeard: Long? = null
    var lastPostPasteAction: CarrierPostPasteAction? = null
    var lastSendTarget: MacService? = null
    var lastConnectedService: MacService? = null
    var lastConnectWasPairing: Boolean? = null
    val mutablePairingPrompt = MutableStateFlow<AndroidPairingPrompt?>(null)
    override val pairingPrompt: StateFlow<AndroidPairingPrompt?> = mutablePairingPrompt
    var connectAttempts = 0
    var sendAttempts = 0
    var refreshDiscoveryAttempts = 0
    var connectGateBeforeResponse: CompletableDeferred<Unit>? = null
    var nextConnectResult: AndroidConnectResult = AndroidConnectResult.Connected
    /** The first this-many connects fail as if the network refused them. */
    var unreachableAttempts = 0
    var unreachableDetail = "failed to connect"
    var onUnreachable: () -> Unit = {}
    /** What discovery lists once it is restarted, as if every receiver was resolved again. */
    var servicesAfterRefresh: List<MacService>? = null
    val connectTimeouts = mutableListOf<Int>()

    fun publishServices(services: List<MacService>) {
        mutableServices.value = services
    }

    fun publishConnectedServices(services: List<MacService>) { mutableConnectedServices.value = services }

    fun publishDiscoveryError(message: String) {
        mutableDiscoveryErrors.value = message
    }

    fun publishDiscoveryPrecondition(precondition: AndroidDiscoveryPrecondition) {
        mutableDiscoveryPrecondition.value = precondition
    }

    var startDiscoveryAttempts = 0
    var stopDiscoveryAttempts = 0
    override fun startDiscovery() {
        startDiscoveryAttempts += 1
    }
    override fun stopDiscovery() {
        stopDiscoveryAttempts += 1
    }
    override fun refreshDiscovery() {
        refreshDiscoveryAttempts += 1
        servicesAfterRefresh?.let { mutableServices.value = it }
    }
    override fun isPaired(service: MacService): Boolean =
        trustedServices?.any { it.id == service.id } ?: hasTrustToken
    override fun forgetTrustedMac(service: MacService) {
        hasTrustToken = false
    }

    override suspend fun connect(service: MacService, connectTimeoutMillis: Int): AndroidConnectResult {
        connectFailure?.let { throw it }
        connectAttempts += 1
        connectTimeouts += connectTimeoutMillis
        lastConnectedService = service
        lastConnectWasPairing = !isPaired(service)
        connectGateBeforeResponse?.await()
        if (connectAttempts <= unreachableAttempts) {
            onUnreachable()
            return AndroidConnectResult.Unreachable(unreachableDetail)
        }
        when (val result = nextConnectResult) {
            AndroidConnectResult.Connected -> {
                hasTrustToken = true
                mutableConnectedServices.value = (mutableConnectedServices.value + service).distinctBy { it.id }
            }
            is AndroidConnectResult.Rejected -> if (result.pairingRemoved) hasTrustToken = false
            is AndroidConnectResult.Unreachable, is AndroidConnectResult.PairingUnfinished -> Unit
        }
        return nextConnectResult
    }

    override suspend fun sendText(
        service: MacService,
        text: String,
        senderDisplayName: String,
        postPasteAction: CarrierPostPasteAction?,
    ): CarrierDeliveryReceipt {
        sendAttempts += 1
        lastSendTarget = service
        lastPostPasteAction = postPasteAction
        if (sendAttempts <= closedSendsBeforeSuccess) {
            throw CarrierConnectionClosedException()
        }
        sendGate?.await()
        sendFailure?.let { throw it }
        return CarrierDeliveryReceipt(
            payloadID = "payload",
            receivedAt = "2026-06-01T00:00:00Z",
            pasteStatus = CarrierDeliveryReceipt.PasteStatus.Posted,
            detail = "设备已插入",
        )
    }

    override fun lastHeardFrom(service: MacService): Long? =
        lastHeard?.takeIf { mutableConnectedServices.value.any { it.id == service.id } }

    override fun closeConnection(service: MacService?) {
        mutableConnectedServices.value = if (service == null) emptyList() else mutableConnectedServices.value.filter { it.id != service.id }
    }
    override fun close() = Unit
}
