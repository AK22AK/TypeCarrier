@file:Suppress("DEPRECATION")

package org.typecarrier.android.ui

import androidx.compose.foundation.layout.asPaddingValues
import androidx.compose.foundation.layout.navigationBars
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.material3.LargeTopAppBar
import androidx.compose.material3.rememberTopAppBarState
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.key
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.draw.drawBehind
import org.typecarrier.android.domain.RecordSearch
import org.typecarrier.android.domain.RecordTimeGroup
import org.typecarrier.android.domain.RecordTimeText
import org.typecarrier.android.domain.SendWithReturnGesture
import org.typecarrier.android.domain.AppAppearance
import org.typecarrier.android.domain.TargetWhileTyping
import kotlin.math.hypot
import androidx.compose.ui.geometry.Offset
import androidx.compose.material3.SingleChoiceSegmentedButtonRow
import androidx.compose.material3.SegmentedButtonDefaults
import androidx.compose.material3.SegmentedButton
import org.typecarrier.android.domain.CarrierPayloadPolicy
import org.typecarrier.android.domain.CarrierTextLengthIndicator

import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.view.HapticFeedbackConstants
import android.widget.Toast
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInHorizontally
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.tween
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.layout
import androidx.compose.ui.semantics.CustomAccessibilityAction
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.customActions
import androidx.compose.ui.semantics.onClick
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.text.TextStyle
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material.icons.filled.ChevronRight
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.layout.Arrangement
import androidx.activity.compose.BackHandler
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.semantics.heading
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.ime
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.ui.draw.rotate
import androidx.compose.material.icons.outlined.VisibilityOff
import androidx.compose.material.icons.filled.MoreHoriz
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.automirrored.filled.KeyboardReturn
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.UnfoldMore
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.Cancel
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Refresh
import androidx.compose.material.icons.filled.PhoneAndroid
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Badge
import androidx.compose.material3.BadgedBox
import androidx.compose.material3.Button
import androidx.compose.ui.window.DialogProperties
import androidx.compose.material3.ButtonDefaults
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.MenuDefaults
import androidx.compose.material3.ElevatedCard
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FilledTonalIconButton
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.ListItem
import androidx.compose.material3.ListItemDefaults
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Surface
import androidx.compose.material3.FilledTonalIconToggleButton
import androidx.compose.material3.IconButtonDefaults
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.TopAppBarDefaults
import androidx.compose.material3.TopAppBarScrollBehavior
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.MutableState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.luminance
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.input.nestedscroll.nestedScroll
import androidx.compose.ui.platform.LocalClipboardManager
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.TextRange
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.TextFieldValue
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.PopupProperties
import androidx.core.content.FileProvider
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.navigation.NavType
import androidx.navigation.compose.NavHost
import androidx.navigation.compose.composable
import androidx.navigation.compose.rememberNavController
import androidx.navigation.navArgument
import java.io.File
import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.launch
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.foundation.text.KeyboardActions
import org.typecarrier.android.copy.CarrierCopy
import org.typecarrier.android.domain.DeviceNameEdit
import org.typecarrier.android.domain.DeviceNameLimit
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.ui.text.rememberTextMeasurer
import org.typecarrier.android.BuildConfig
import org.typecarrier.android.R
import org.typecarrier.android.domain.AndroidCarrierRecord
import org.typecarrier.android.domain.AndroidRecordKind
import org.typecarrier.android.domain.AndroidRecordStatus
import org.typecarrier.android.domain.listDate
import org.typecarrier.android.transport.MacService
import org.typecarrier.android.transport.disconnectKey
import org.typecarrier.android.transport.matchesReceiver
import org.typecarrier.android.viewmodel.AndroidPairingOffer
import org.typecarrier.android.viewmodel.hiddenNearbyMacs
import org.typecarrier.android.viewmodel.nearbyUnpairedMacs
import org.typecarrier.android.viewmodel.newNearbyMacs
import org.typecarrier.android.viewmodel.pairingOffer
import org.typecarrier.android.viewmodel.showsSendFailure
import org.typecarrier.android.viewmodel.AndroidComposerUiState
import org.typecarrier.android.viewmodel.AndroidConnectionSelfCheck
import org.typecarrier.android.viewmodel.AndroidConnectionStatus
import org.typecarrier.android.viewmodel.canRetryFromHeader
import org.typecarrier.android.viewmodel.AndroidSelfCheckFinding
import org.typecarrier.android.viewmodel.AndroidSelfCheckSeverity
import org.typecarrier.android.viewmodel.AndroidOperationNotice
import org.typecarrier.android.viewmodel.AndroidRecordLoad
import org.typecarrier.android.viewmodel.AndroidSendState
import org.typecarrier.android.viewmodel.AndroidTargetConfirmation
import org.typecarrier.android.viewmodel.wontLandReason
import org.typecarrier.android.viewmodel.deliveryTarget
import org.typecarrier.android.viewmodel.AndroidSendReadiness
import org.typecarrier.android.viewmodel.sendReadiness
import org.typecarrier.android.viewmodel.screenStaysOn
import org.typecarrier.android.viewmodel.AndroidComposerViewModel

private object AppRoutes {
    const val Home = "home"
    const val History = "history"
    const val Settings = "settings"
    const val About = "about"
    const val Debug = "debug"
    const val Devices = "devices"
    const val Detail = "detail/{recordId}"

    fun detail(recordId: String): String = "detail/$recordId"
}

private const val NavigationEnterDurationMillis = 320
private const val NavigationExitDurationMillis = 160
private const val TypeCarrierAppStorePlaceholderUrl = "https://apps.apple.com/app/typecarrier"
private const val TypeCarrierLatestReleaseUrl = "https://github.com/AK22AK/TypeCarrier/releases/latest"

@Composable
fun TypeCarrierApp(viewModel: AndroidComposerViewModel) {
    val state by viewModel.uiState.collectAsState()
    val context = LocalContext.current
    val lifecycleOwner = LocalLifecycleOwner.current
    val clipboard = LocalClipboardManager.current
    val navController = rememberNavController()
    var shouldApplyLaunchFocus by remember { mutableStateOf(true) }
    // A record was put into the editor: the home screen comes back with the keyboard open.
    var focusesEditorOnReturn by remember { mutableStateOf(false) }
    val showEditor = {
        focusesEditorOnReturn = true
        navController.popBackStack(AppRoutes.Home, inclusive = false)
        Unit
    }
    /** Puts a draft or a sent text into the editor to work on it there. */
    val edit = { record: AndroidCarrierRecord -> if (viewModel.loadIntoEditor(record)) showEditor() }
    // Read once: the first connection turns the setting on for later launches, not this one.
    val launchesIntoInputMode = remember { viewModel.uiState.value.launchesIntoInputMode }

    DisposableEffect(lifecycleOwner, viewModel) {
        val observer = LifecycleEventObserver { _, event ->
            when (event) {
                Lifecycle.Event.ON_START -> viewModel.handleAppBecameActive()
                // A call, the notification shade or recent apps: the app may be closed from there.
                Lifecycle.Event.ON_PAUSE -> viewModel.saveEditorTextNow()
                Lifecycle.Event.ON_STOP -> viewModel.handleAppEnteredBackground()
                else -> Unit
            }
        }
        lifecycleOwner.lifecycle.addObserver(observer)
        onDispose {
            lifecycleOwner.lifecycle.removeObserver(observer)
        }
    }

    KeepScreenOn(enabled = state.screenStaysOn)

    Surface(modifier = Modifier.fillMaxSize(), color = MaterialTheme.colorScheme.background) {
        NavHost(
            navController = navController,
            startDestination = AppRoutes.Home,
            enterTransition = {
                fadeIn(
                    animationSpec = tween(
                        durationMillis = NavigationEnterDurationMillis,
                        easing = FastOutSlowInEasing,
                    ),
                ) + slideInHorizontally(
                    animationSpec = tween(
                        durationMillis = NavigationEnterDurationMillis,
                        easing = FastOutSlowInEasing,
                    ),
                    initialOffsetX = { it / 12 },
                )
            },
            exitTransition = {
                fadeOut(animationSpec = tween(durationMillis = NavigationExitDurationMillis))
            },
            popEnterTransition = {
                fadeIn(
                    animationSpec = tween(
                        durationMillis = NavigationEnterDurationMillis,
                        easing = FastOutSlowInEasing,
                    ),
                ) + slideInHorizontally(
                    animationSpec = tween(
                        durationMillis = NavigationEnterDurationMillis,
                        easing = FastOutSlowInEasing,
                    ),
                    initialOffsetX = { -it / 12 },
                )
            },
            popExitTransition = {
                fadeOut(animationSpec = tween(durationMillis = NavigationExitDurationMillis))
            },
        ) {
            composable(AppRoutes.Home) {
                HomeScreen(
                state = state,
                    shouldAutoFocusEditor = focusesEditorOnReturn || (launchesIntoInputMode && shouldApplyLaunchFocus),
                    onEditorAutoFocusConsumed = {
                        shouldApplyLaunchFocus = false
                        focusesEditorOnReturn = false
                    },
                onRefresh = viewModel::retryFromHeader,
                    onOpenDevices = { navController.navigate(AppRoutes.Devices) },
                    onOpenHistory = { navController.navigate(AppRoutes.History) },
                    onOpenSettings = { navController.navigate(AppRoutes.Settings) },
                    onOpenAbout = { navController.navigate(AppRoutes.About) },
                    onOpenDebug = { navController.navigate(AppRoutes.Debug) },
                onSelectMac = viewModel::selectMac,
                onAcknowledgeNearby = viewModel::acknowledgeNearbyMacs,
                onTextChange = viewModel::updateText,
                onEditorFocusLost = viewModel::saveEditorTextNow,
                onUndo = viewModel::undoTextChange,
                onRedo = viewModel::redoTextChange,
                onCopy = {
                    if (state.text.isNotBlank()) {
                        clipboard.setText(AnnotatedString(state.text))
                        viewModel.copyText()
                    }
                },
                onClear = { viewModel.clearText() },
                onSaveDraft = { viewModel.saveDraft() },
                onSend = { pressesReturn -> viewModel.send(pressesReturn) },
                onKeepsScreenOnChange = viewModel::updateKeepsScreenOn,
                operationNotices = viewModel.operationNotices,
                )
            }

            composable(AppRoutes.History) {
                HistoryScreen(
                state = state,
                    onBack = { navController.popBackStack() },
                onOpenRecord = {
                        navController.navigate(AppRoutes.detail(it.id))
                },
                onEdit = edit,
                onDelete = viewModel::delete,
                operationNotices = viewModel.operationNotices,
                onClearDrafts = viewModel::deleteAllDrafts,
                onClearHistory = viewModel::deleteAllOutgoingHistory,
                )
            }

            composable(AppRoutes.Settings) {
                SettingsScreen(
                state = state,
                    onBack = { navController.popBackStack() },
                onLaunchesIntoInputModeChange = viewModel::updateLaunchesIntoInputMode,
                onLongPressSendsReturnChange = viewModel::updateLongPressSendsReturn,
                onSendWithReturnGestureChange = viewModel::updateSendWithReturnGesture,
                onShowsKeepScreenOnToggleChange = viewModel::updateShowsKeepScreenOnToggle,
                onAppearanceChange = viewModel::updateAppearance,
                onTargetWhileTypingChange = viewModel::updateTargetWhileTyping,
                onShowsHideKeyboardButtonChange = viewModel::updateShowsHideKeyboardButton,
                onInputSensingChange = viewModel::updateInputSensingEnabled,
                )
            }

            composable(AppRoutes.Devices) {
                DevicesScreen(
                    state = state,
                    onBack = { navController.popBackStack() },
                    onShown = viewModel::beginSearchHold,
                    onHidden = viewModel::endSearchHold,
                    onPair = viewModel::pair,
                    onReconnect = viewModel::reconnect,
                    onDisconnect = viewModel::disconnect,
                    onForget = viewModel::forgetMac,
                    onManualHostChange = viewModel::updateManualHost,
                    onManualPortChange = viewModel::updateManualPort,
                    onConnectManual = viewModel::connectManualAddress,
                    onSenderDisplayNameChange = viewModel::updateSenderDisplayName,
                    onAcknowledgeNearby = viewModel::acknowledgeNearbyMacs,
                    onHideNearby = viewModel::hideNearbyMac,
                    onUnhideNearby = viewModel::unhideNearbyMac,
                )
            }

            composable(AppRoutes.About) {
                AboutScreen(
                    onBack = { navController.popBackStack() },
                )
            }

            composable(AppRoutes.Debug) {
                DebugScreen(
                state = state,
                diagnosticsText = viewModel.exportDiagnosticsText(),
                    onBack = { navController.popBackStack() },
                onExportDiagnostics = {
                    shareDiagnosticsFile(context, viewModel.exportDiagnosticsFile(File(context.cacheDir, "diagnostics")))
                },
                )
            }

            composable(
                route = AppRoutes.Detail,
                arguments = listOf(navArgument("recordId") { type = NavType.StringType }),
            ) { backStackEntry ->
                val recordID = backStackEntry.arguments?.getString("recordId")
                // The live record: a receipt may arrive while it is open. The last one stays while the
                // page closes after it left the list.
                val live = state.records.firstOrNull { it.id == recordID }
                var lastShown by remember(recordID) { mutableStateOf(live) }
                SideEffect { if (live != null) lastShown = live }
                val record = live ?: lastShown
                if (record == null) {
                    LaunchedEffect(recordID) {
                        navController.popBackStack()
                    }
                } else {
                    RecordDetailScreen(
                        record = record,
                        onBack = { navController.popBackStack() },
                        onEdit = { edit(record) },
                        onCopy = {
                            clipboard.setText(AnnotatedString(record.text))
                            viewModel.noticeCopied()
                        },
                        onDelete = {
                            navController.popBackStack()
                            viewModel.delete(record)
                        },
                        operationNotices = viewModel.operationNotices,
                    )
                }
            }
        }
    }

    state.recordToLoad?.let { load ->
        EditorNotEmptyDialog(
            load = load,
            onSaveAndReplace = { if (viewModel.saveDraftAndLoad(load.record)) showEditor() },
            onAppend = { if (viewModel.appendToEditor(load.record)) showEditor() },
            onReplace = { if (viewModel.replaceEditorText(load.record)) showEditor() },
            onDismiss = viewModel::cancelLoading,
        )
    }

    if (state.showsDraftsFull) {
        AlertDialog(
            onDismissRequest = viewModel::dismissDraftsFull,
            confirmButton = { TextButton(onClick = viewModel::dismissDraftsFull) { Text("好") } },
            title = { Text("草稿箱已满") },
            text = { Text("请先处理或删除一些草稿，再保存新的草稿。") },
        )
    }

    state.targetConfirmation?.let { request ->
        SendTargetConfirmationDialog(
            state = state,
            request = request,
            onPick = { viewModel.confirmSend(it) },
            onDismiss = viewModel::dismissTargetConfirmation,
        )
    }
}

/**
 * Same as iOS: which connected receiver this send goes to, as a small card in the middle of the
 * screen. Only the device name is emphasized: on a line of its own, in bold, with its front app
 * below. The buttons are alike. The app and the reason a send would not land follow the receiver
 * while the card is open: the text goes to whatever is in front once it arrives.
 */
@Composable
private fun SendTargetConfirmationDialog(
    state: AndroidComposerUiState,
    request: AndroidTargetConfirmation,
    onPick: (MacService) -> Unit,
    onDismiss: () -> Unit,
) {
    val current = state.connectedMacs.firstOrNull { it.id == state.selectedMac?.id }
    val others = state.connectedMacs.filter { it.id != current?.id }
    val wontLandReason = state.wontLandReason
    val marker = "\u0000"
    val parts = (
        if (request.pressesReturn) {
            CarrierCopy.Sender.sendConfirmTargetWithReturn(marker)
        } else {
            CarrierCopy.Sender.sendConfirmTarget(marker)
        }
    ).split(marker)
    Dialog(onDismissRequest = onDismiss, properties = DialogProperties(usePlatformDefaultWidth = false)) {
        // Wider than a system dialog so long device names have room, with 24dp to each edge.
        Surface(
            shape = RoundedCornerShape(28.dp),
            color = MaterialTheme.colorScheme.surfaceContainerHigh,
            modifier = Modifier.padding(horizontal = 24.dp).widthIn(max = 340.dp).fillMaxWidth(),
        ) {
            Column(
                modifier = Modifier.padding(start = 20.dp, end = 20.dp, top = 22.dp, bottom = 20.dp),
                horizontalAlignment = Alignment.CenterHorizontally,
            ) {
                Text(parts.first().trim(), style = MaterialTheme.typography.bodyLarge, textAlign = TextAlign.Center)
                HeadAndTailText(
                    current?.name.orEmpty(),
                    style = MaterialTheme.typography.titleLarge.copy(fontWeight = FontWeight.Bold),
                    modifier = Modifier.padding(vertical = 6.dp),
                )
                ConfirmationAppLine(state.deliveryTarget, wontLandReason, Modifier.padding(bottom = 6.dp))
                // What follows the device (“并回车”) gets a line of its own too.
                parts.drop(1).joinToString("").trim().takeIf { it.isNotEmpty() }?.let { tail ->
                    Text(tail, style = MaterialTheme.typography.bodyLarge, textAlign = TextAlign.Center)
                }
                wontLandReason?.wontLandMessage()?.let { WontLandReasonLine(it) }
                Spacer(Modifier.height(16.dp))
                current?.let { mac ->
                    val sendTitle = if (wontLandReason == null) {
                        CarrierCopy.Sender.sendConfirmTargetSend
                    } else {
                        CarrierCopy.Sender.sendConfirmTargetSendAnyway
                    }
                    ConfirmationChoice(sendTitle) { onPick(mac) }
                }
                others.forEach { mac ->
                    Spacer(Modifier.height(8.dp))
                    ConfirmationChoice(CarrierCopy.Sender.sendConfirmTargetSwitch(mac.name)) { onPick(mac) }
                }
                Spacer(Modifier.height(8.dp))
                ConfirmationChoice(CarrierCopy.Sender.sendConfirmTargetCancel, onClick = onDismiss)
            }
        }
    }
}

/**
 * Same as iOS: the editor already holds other text when a record is put into it. Shows that text in
 * at most two lines and lets the person choose what happens to it.
 */
@Composable
private fun EditorNotEmptyDialog(
    load: AndroidRecordLoad,
    onSaveAndReplace: () -> Unit,
    onAppend: () -> Unit,
    onReplace: () -> Unit,
    onDismiss: () -> Unit,
) {
    Dialog(onDismissRequest = onDismiss, properties = DialogProperties(usePlatformDefaultWidth = false)) {
        Surface(
            shape = RoundedCornerShape(28.dp),
            color = MaterialTheme.colorScheme.surfaceContainerHigh,
            modifier = Modifier.padding(horizontal = 24.dp).widthIn(max = 340.dp).fillMaxWidth(),
        ) {
            Column(
                verticalArrangement = Arrangement.spacedBy(8.dp),
                modifier = Modifier.padding(start = 20.dp, end = 20.dp, top = 22.dp, bottom = 20.dp),
            ) {
                Column(
                    verticalArrangement = Arrangement.spacedBy(4.dp),
                    modifier = Modifier.padding(start = 12.dp, end = 12.dp, bottom = 8.dp),
                ) {
                    Text(CarrierCopy.Sender.reuseTitle, style = MaterialTheme.typography.titleMedium)
                    Text(
                        // Line breaks would use up the two lines.
                        remember(load) { load.editorText.take(300).trim().replace(Regex("\\s+"), " ") },
                        style = MaterialTheme.typography.bodyMedium,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                        maxLines = 2,
                        overflow = TextOverflow.Ellipsis,
                    )
                }
                ConfirmationChoice(CarrierCopy.Sender.reuseSaveAndReplace, onClick = onSaveAndReplace)
                ConfirmationChoice(CarrierCopy.Sender.reuseAppend, onClick = onAppend)
                ConfirmationChoice(CarrierCopy.Sender.reuseReplace, color = StatusLevel.Error.color, onClick = onReplace)
                ConfirmationChoice("取消", onClick = onDismiss)
            }
        }
    }
}

@Composable
private fun ConfirmationChoice(text: String, color: Color = MaterialTheme.colorScheme.onSurface, onClick: () -> Unit) {
    FilledTonalButton(
        onClick = onClick,
        colors = ButtonDefaults.filledTonalButtonColors(
            containerColor = MaterialTheme.colorScheme.surfaceContainerHighest,
            contentColor = color,
        ),
        contentPadding = PaddingValues(horizontal = 16.dp, vertical = 10.dp),
        modifier = Modifier.fillMaxWidth().heightIn(min = 44.dp),
    ) {
        HeadAndTailText(text, style = MaterialTheme.typography.bodyLarge)
    }
}

/**
 * Centered text of at most two lines. When it does not fit, line one keeps the start and line two
 * starts with "…" and keeps the end, so both ends of a device name stay readable.
 */
@Composable
private fun HeadAndTailText(text: String, style: TextStyle, modifier: Modifier = Modifier) {
    val measurer = rememberTextMeasurer()
    BoxWithConstraints(modifier, contentAlignment = Alignment.Center) {
        val width = constraints.maxWidth
        val shown = remember(text, style, width) {
            DeviceNameLimit.twoLineHeadAndTail(
                text,
                fitsTwoLines = { !measurer.measure(it, style, maxLines = 2, constraints = Constraints(maxWidth = width)).hasVisualOverflow },
                fitsOneLine = { measurer.measure(it, style, maxLines = 1, softWrap = false).size.width <= width },
            )
        }
        Text(shown, style = style, textAlign = TextAlign.Center, maxLines = 2, overflow = TextOverflow.Ellipsis)
    }
}

@Composable
private fun HomeScreen(
    state: AndroidComposerUiState,
    shouldAutoFocusEditor: Boolean,
    onEditorAutoFocusConsumed: () -> Unit,
    onRefresh: () -> Unit,
    onOpenDevices: () -> Unit,
    onOpenHistory: () -> Unit,
    onOpenSettings: () -> Unit,
    onOpenAbout: () -> Unit,
    onOpenDebug: () -> Unit,
    onSelectMac: (MacService) -> Unit,
    onAcknowledgeNearby: () -> Unit,
    onTextChange: (String) -> Unit,
    onEditorFocusLost: () -> Unit,
    onUndo: () -> Unit,
    onRedo: () -> Unit,
    onCopy: () -> Unit,
    onClear: () -> Unit,
    onSaveDraft: () -> Unit,
    onSend: (pressesReturn: Boolean) -> Unit,
    onKeepsScreenOnChange: (Boolean) -> Unit,
    operationNotices: Flow<AndroidOperationNotice>,
) {
    val density = LocalDensity.current
    val focusManager = LocalFocusManager.current
    val isKeyboardVisible = WindowInsets.ime.getBottom(density) > 0
    val leaveInputMode = {
        focusManager.clearFocus(force = true)
    }

    Column(
        modifier = Modifier
            .fillMaxSize()
            .statusBarsPadding()
            .navigationBarsPadding()
            .imePadding()
            .padding(horizontal = 20.dp)
            .padding(top = 14.dp, bottom = 18.dp),
        verticalArrangement = Arrangement.spacedBy(14.dp),
    ) {
        Header(
            state = state,
            isCompact = isKeyboardVisible,
            onRetry = onRefresh,
            onSelectMac = onSelectMac,
            onAcknowledgeNearby = onAcknowledgeNearby,
            onOpenHistory = {
                leaveInputMode()
                onOpenHistory()
            },
            onOpenConnection = {
                leaveInputMode()
                onOpenDevices()
            },
            onOpenSettings = {
                leaveInputMode()
                onOpenSettings()
            },
            onOpenAbout = {
                leaveInputMode()
                onOpenAbout()
            },
            onOpenDebug = {
                leaveInputMode()
                onOpenDebug()
            },
        )

        ConnectionFailureNotice(state)

        EditorPanel(
            state = state,
            onTextChange = onTextChange,
            onUndo = onUndo,
            onRedo = onRedo,
            onCopy = onCopy,
            onClear = onClear,
            shouldAutoFocus = shouldAutoFocusEditor,
            onAutoFocusConsumed = onEditorAutoFocusConsumed,
            onFocusChanged = { focused -> if (!focused) onEditorFocusLost() },
            modifier = Modifier
                .fillMaxWidth()
                .weight(1f),
        )

        Footer(
            state = state,
            showsHideKeyboard = state.showsHideKeyboardButton && isKeyboardVisible,
            onHideKeyboard = leaveInputMode,
            onSaveDraft = onSaveDraft,
            onSend = onSend,
            onKeepsScreenOnChange = onKeepsScreenOnChange,
            operationNotices = operationNotices,
        )
    }
}

@Composable
private fun Header(
    state: AndroidComposerUiState,
    isCompact: Boolean,
    onRetry: () -> Unit,
    onSelectMac: (MacService) -> Unit,
    onAcknowledgeNearby: () -> Unit,
    onOpenHistory: () -> Unit,
    onOpenConnection: () -> Unit,
    onOpenSettings: () -> Unit,
    onOpenAbout: () -> Unit,
    onOpenDebug: () -> Unit,
) {
    var menuOpen by remember { mutableStateOf(false) }
    var pickerOpen by remember { mutableStateOf(false) }
    // While a header menu is open the layout stays as it was: switching between the compact and
    // full header recreates the row the menu hangs from, which would close the menu again.
    var keepCompactForMenu by remember { mutableStateOf(false) }
    val effectiveCompact = isCompact || keepCompactForMenu
    val openMenu = {
        keepCompactForMenu = isCompact
        menuOpen = true
    }
    val dismissMenu = {
        menuOpen = false
        keepCompactForMenu = false
    }
    val openPicker = {
        keepCompactForMenu = isCompact
        pickerOpen = true
    }
    val dismissPicker = {
        pickerOpen = false
        keepCompactForMenu = false
    }

    val headerActions = @Composable { showsTargetButton: Boolean ->
        HeaderActions(
            state = state,
            menuOpen = menuOpen,
            onOpenMenu = openMenu,
            onDismissMenu = dismissMenu,
            onRetry = onRetry,
            onOpenHistory = onOpenHistory,
            onOpenConnection = onOpenConnection,
            onOpenSettings = onOpenSettings,
            onOpenAbout = onOpenAbout,
            onOpenDebug = onOpenDebug,
            targetButton = if (showsTargetButton) {
                { TargetHeaderButton(state = state, onOpenPicker = openPicker) }
            } else {
                null
            },
            targetMenu = if (showsTargetButton) {
                {
                    TargetPickerMenu(
                        state = state,
                        expanded = pickerOpen,
                        onDismiss = dismissPicker,
                        onSelectMac = onSelectMac,
                        onAcknowledgeNearby = onAcknowledgeNearby,
                        onOpenPairing = onOpenConnection,
                        align = MenuAlign.End,
                    )
                }
            } else {
                null
            },
        )
    }
    val capsule = @Composable {
        TargetCapsule(
            state = state,
            pickerOpen = pickerOpen,
            onOpenPicker = openPicker,
            onDismissPicker = dismissPicker,
            onSelectMac = onSelectMac,
            onAcknowledgeNearby = onAcknowledgeNearby,
            onOpenPairing = onOpenConnection,
        )
    }

    if (!effectiveCompact) {
        Column(modifier = Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.End) {
                headerActions(false)
            }

            Row(
                modifier = Modifier.fillMaxWidth(),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(14.dp),
            ) {
                LogoMark(size = 58.dp, iconSize = 42.dp)
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                    modifier = Modifier.weight(1f),
                ) {
                    Text(
                        "TypeCarrier",
                        style = MaterialTheme.typography.headlineLarge,
                        fontWeight = FontWeight.Bold,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                        modifier = Modifier.weight(1f, fill = false),
                    )
                    DebugBuildTag()
                }
            }

            capsule()
        }
        return
    }

    // While typing: the title alone on the leading side; the target folds into a header button
    // (retry takes its place while nothing is connected), or stays as the whole capsule below. A
    // computer to pair with has no other way in, so its capsule stays.
    val keepsCapsule = state.targetWhileTyping == TargetWhileTyping.Bar || state.pairingOffer is AndroidPairingOffer.Nearby
    Column(modifier = Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(10.dp)) {
        Row(
            modifier = Modifier.fillMaxWidth(),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            Row(
                modifier = Modifier.weight(1f),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(6.dp),
            ) {
                Text(
                    "TypeCarrier",
                    style = MaterialTheme.typography.headlineSmall,
                    fontWeight = FontWeight.Bold,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.weight(1f, fill = false),
                )
                DebugBuildTag()
            }
            headerActions(!keepsCapsule && !state.canRetryFromHeader)
        }
        if (keepsCapsule) capsule()
    }
}

@Composable
private fun HeaderActions(
    state: AndroidComposerUiState,
    menuOpen: Boolean,
    onOpenMenu: () -> Unit,
    onDismissMenu: () -> Unit,
    onRetry: () -> Unit,
    onOpenHistory: () -> Unit,
    onOpenConnection: () -> Unit,
    onOpenSettings: () -> Unit,
    onOpenAbout: () -> Unit,
    onOpenDebug: () -> Unit,
    targetButton: (@Composable () -> Unit)? = null,
    targetMenu: (@Composable () -> Unit)? = null,
) {
    // The menus hang from the whole pill, end-aligned with it, rather than from a single button.
    Box {
        // One white pill, like the target capsule and the iOS glass button group, so the buttons
        // read as a group apart from the title instead of running into it.
        Surface(
            shape = CircleShape,
            color = MaterialTheme.colorScheme.surface,
            shadowElevation = 2.dp,
        ) {
            Row(modifier = Modifier.padding(horizontal = 2.dp), verticalAlignment = Alignment.CenterVertically) {
                targetButton?.invoke()
                // Same rule as iOS: retry only while not connected and not sending.
                if (state.canRetryFromHeader) {
                    HeaderActionButton(onClick = onRetry) {
                        Icon(Icons.Default.Refresh, contentDescription = "重试连接", modifier = Modifier.size(HeaderIconSize))
                    }
                }

                HeaderActionButton(onClick = onOpenHistory) {
                    BadgedBox(
                        badge = {
                            if (state.draftCount > 0) {
                                // Ringed in the pill's colour with a 1dp gap, like the send target
                                // badge and iOS, so it doesn't run into the clock.
                                Badge(
                                    modifier = Modifier
                                        .background(MaterialTheme.colorScheme.surface, CircleShape)
                                        .padding(1.dp),
                                ) { Text(state.draftCount.coerceAtMost(99).toString()) }
                            }
                        },
                    ) {
                        Icon(AppIcons.History, contentDescription = "历史和草稿", modifier = Modifier.size(HeaderIconSize))
                    }
                }

                HeaderActionButton(onClick = onOpenMenu) {
                    Icon(AppIcons.More, contentDescription = "更多", modifier = Modifier.size(HeaderIconSize))
                }
            }
        }

        TypeCarrierMenu(
            expanded = menuOpen,
            onDismissRequest = onDismissMenu,
            modifier = Modifier.widthIn(min = 164.dp),
            align = MenuAlign.End,
            properties = PopupProperties(focusable = false),
        ) {
            CompactMenuItem(
                icon = AppIcons.Device,
                text = "连接",
                onClick = {
                    onDismissMenu()
                    onOpenConnection()
                },
            )
            // Same order as iOS.
            CompactMenuItem(
                icon = AppIcons.Settings,
                text = "设置",
                onClick = {
                    onDismissMenu()
                    onOpenSettings()
                },
            )
            CompactMenuItem(
                icon = AppIcons.About,
                text = "关于",
                onClick = {
                    onDismissMenu()
                    onOpenAbout()
                },
            )
            CompactMenuItem(
                icon = AppIcons.Debug,
                text = "调试功能",
                onClick = {
                    onDismissMenu()
                    onOpenDebug()
                },
            )
        }
        targetMenu?.invoke()
    }
}

@Composable
private fun CompactMenuItem(
    icon: androidx.compose.ui.graphics.vector.ImageVector,
    text: String,
    onClick: () -> Unit,
) {
    DropdownMenuItem(
        text = { Text(text, style = MaterialTheme.typography.bodyLarge) },
        leadingIcon = { Icon(icon, contentDescription = null, modifier = Modifier.size(22.dp)) },
        onClick = onClick,
    )
}

@Composable
private fun LogoMark(size: Dp, iconSize: Dp) {
    Surface(
        shape = CircleShape,
        color = MaterialTheme.colorScheme.surface,
        tonalElevation = 4.dp,
        shadowElevation = 8.dp,
        modifier = Modifier.size(size),
    ) {
        Box(contentAlignment = Alignment.Center) {
            Image(
                painter = painterResource(
                    // The theme, not a night resource: before Android 12 a chosen appearance does not reach resources.
                    if (MaterialTheme.colorScheme.background.luminance() < 0.5f) R.drawable.typecarrier_logo_mark_dark else R.drawable.typecarrier_logo_mark,
                ),
                contentDescription = null,
                modifier = Modifier.size(iconSize),
            )
        }
    }
}

internal fun connectionDisplayText(state: AndroidComposerUiState): String =
    when (state.connectionStatus) {
        AndroidConnectionStatus.Connected -> state.selectedMac?.name ?: "设备已连接"
        AndroidConnectionStatus.Connecting -> state.headerStatusText
        AndroidConnectionStatus.Searching -> state.headerStatusText
        AndroidConnectionStatus.Idle -> when {
            state.searchTimedOut -> AndroidComposerViewModel.SEARCH_TIMED_OUT_TITLE
            state.connectionFailureMessage != null -> AndroidComposerViewModel.connectionFailureTitle(state.connectionFailureKind)
            // A computer that is only selected, not paired, is not a target yet.
            state.selectedMac?.let { selected -> state.trustedMacs.none { it.matchesReceiver(selected) } } != false -> "未连接"
            else -> state.selectedMac?.name ?: "未连接"
        }
    }

internal val HeaderButtonWidth = 44.dp
internal val HeaderButtonHeight = 40.dp
internal val HeaderIconSize = 22.dp

/**
 * A button inside the header pill: 44 × 40, the pill's height, with a 22dp icon. Not an
 * IconButton, which pads itself to 48dp and would make the pill taller than the target capsule.
 */
@Composable
internal fun HeaderActionButton(onClick: () -> Unit, content: @Composable () -> Unit) {
    Box(
        modifier = Modifier
            .size(HeaderButtonWidth, HeaderButtonHeight)
            .clip(CircleShape)
            .clickable(role = Role.Button, onClick = onClick),
        contentAlignment = Alignment.Center,
    ) {
        content()
    }
}

/**
 * The header's status mark, the same as iOS: blue while searching or connecting, a green check
 * when connected, an orange warning mark when nothing was found or the connection failed.
 */
@Composable
internal fun ConnectionStatusMark(status: AndroidConnectionStatus, isWarning: Boolean = false) {
    when {
        status == AndroidConnectionStatus.Connected -> StatusMark(StatusLevel.Ok)
        isWarning && status == AndroidConnectionStatus.Idle -> StatusMark(StatusLevel.Warning)
        else -> {
            val color = when (status) {
                AndroidConnectionStatus.Connecting, AndroidConnectionStatus.Searching -> StatusLevel.InProgress.color
                else -> MaterialTheme.colorScheme.onSurfaceVariant
            }
            Box(
                modifier = Modifier
                    .size(9.dp)
                    .clip(CircleShape)
                    .background(color),
            )
        }
    }
}

/** The header shows a failure title ("未找到设备", "连接失败"), so its mark is a warning. */
internal fun showsConnectionWarning(state: AndroidComposerUiState): Boolean =
    state.connectionStatus == AndroidConnectionStatus.Idle &&
        (state.searchTimedOut || state.connectionFailureMessage != null)

/**
 * One short explanation under the capsule, which already shows the status with its mark. Why there
 * is no connection is a plain line that belongs to the capsule, so the connection never takes a
 * second box; a failed send is a result of its own and keeps the warning note. Same as iOS.
 */
@Composable
private fun ConnectionFailureNotice(state: AndroidComposerUiState) {
    val message = state.connectionFailureMessage ?: return
    if (state.showsSendFailure) {
        StatusNote(message, StatusLevel.Warning)
        return
    }
    Text(
        message,
        style = MaterialTheme.typography.bodySmall,
        color = MaterialTheme.colorScheme.onSurfaceVariant,
        maxLines = 2,
        overflow = TextOverflow.Ellipsis,
        // Closer to the capsule than the page's 14dp spacing.
        modifier = Modifier.offset(y = (-6).dp).padding(horizontal = 14.dp),
    )
}

/**
 * The connections page, the same on iOS: paired computers with their connection status;
 * computers nearby that can be paired, only while there are any; adding a computer by address;
 * and this phone's name, in a "本机" section like the Mac's connections page.
 */
@Composable
private fun DevicesScreen(
    state: AndroidComposerUiState,
    onBack: () -> Unit,
    onShown: () -> Unit,
    onHidden: () -> Unit,
    onPair: (MacService) -> Unit,
    onReconnect: (MacService) -> Unit,
    onDisconnect: (MacService) -> Unit,
    onForget: (MacService) -> Unit,
    onManualHostChange: (String) -> Unit,
    onManualPortChange: (String) -> Unit,
    onConnectManual: () -> Unit,
    onSenderDisplayNameChange: (String) -> Unit,
    onAcknowledgeNearby: () -> Unit,
    onHideNearby: (MacService) -> Unit,
    onUnhideNearby: (String) -> Unit,
) {
    // Keep searching while the list is open, and search again if the last search timed out.
    DisposableEffect(Unit) {
        onShown()
        onDispose { onHidden() }
    }
    var showsManualAdd by remember { mutableStateOf(false) }
    var editingName by remember { mutableStateOf(false) }
    val effectiveName = state.senderDisplayName.ifBlank { state.deviceName }
    val nearby = state.nearbyUnpairedMacs
    val hidden = state.hiddenNearbyMacs
    var showsHidden by remember { mutableStateOf(false) }
    // Listed here, so the person has seen them.
    val new = state.newNearbyMacs
    LaunchedEffect(new) {
        if (new.isNotEmpty()) onAcknowledgeNearby()
    }
    val pairingInProgress = state.pairingPrompt != null ||
        (state.isBusy && state.selectedMac?.let { selected -> state.trustedMacs.none { it.matchesReceiver(selected) } } == true)

    ScreenScaffold(title = "连接", onBack = onBack) {
        PairingStatus(state)

        if (state.trustedMacs.isNotEmpty()) {
            DeviceSection(header = "我的设备") {
                state.trustedMacs.forEachIndexed { index, trusted ->
                    if (index > 0) DeviceRowDivider()
                    PairedDeviceRow(
                        state = state,
                        trusted = trusted,
                        onReconnect = onReconnect,
                        onDisconnect = onDisconnect,
                        onForget = onForget,
                    )
                }
            }
        }

        // New computers only matter when there are some, or when nothing is paired yet.
        if (nearby.isNotEmpty() || state.trustedMacs.isEmpty()) {
            DeviceSection(
                header = "可配对的设备",
                footer = "确保设备上的 TypeCarrier 已打开。点“配对”后，设备上会弹出请求，核对数字后点“允许”。",
            ) {
                if (nearby.isEmpty()) {
                    Row(
                        modifier = Modifier.padding(16.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(10.dp),
                    ) {
                        CircularProgressIndicator(modifier = Modifier.size(18.dp), strokeWidth = 2.dp)
                        Text("正在查找附近的设备…", color = MaterialTheme.colorScheme.onSurfaceVariant)
                    }
                } else {
                    nearby.forEachIndexed { index, service ->
                        if (index > 0) DeviceRowDivider()
                        NearbyDeviceRow(
                            name = deviceDisplayName(service, nearby),
                            enabled = !state.isBusy && !pairingInProgress,
                            onPair = { onPair(service) },
                            onHide = { onHideNearby(service) },
                        )
                    }
                }
            }
        }

        if (hidden.isNotEmpty()) {
            DeviceGroup {
                HiddenDevicesHeader(expanded = showsHidden, onToggle = { showsHidden = !showsHidden })
                if (showsHidden) {
                    hidden.forEach { (id, name) ->
                        HorizontalDivider(modifier = Modifier.padding(start = 16.dp))
                        HiddenDeviceRow(name = name, onUnhide = { onUnhideNearby(id) })
                    }
                }
            }
        }

        DeviceGroup {
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .clickable(enabled = !state.isBusy) { showsManualAdd = true }
                    .padding(horizontal = 16.dp, vertical = 16.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.Center,
            ) {
                Text("手动添加设备", color = MaterialTheme.colorScheme.primary, style = MaterialTheme.typography.bodyLarge)
            }
        }

        DeviceSection(
            header = "本机",
            footer = when {
                state.senderDisplayName.isNotBlank() -> CarrierCopy.Shared.deviceNameFooter
                state.deviceNameIsTruncated -> CarrierCopy.Shared.deviceNameSystemNameTruncated
                state.deviceNameIsGeneric -> CarrierCopy.Shared.deviceNameGenericSystemName
                else -> CarrierCopy.Shared.deviceNameFooter
            },
        ) {
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .clickable(enabled = !state.isBusy, onClickLabel = "编辑本机名称") { editingName = true }
                    .padding(horizontal = 16.dp, vertical = 16.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                Text("名称", style = MaterialTheme.typography.bodyLarge)
                Text(
                    effectiveName,
                    modifier = Modifier.weight(1f),
                    style = MaterialTheme.typography.bodyLarge,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                    textAlign = TextAlign.End,
                    maxLines = 1,
                    overflow = TextOverflow.MiddleEllipsis,
                )
                Icon(Icons.Filled.ChevronRight, contentDescription = null, tint = MaterialTheme.colorScheme.onSurfaceVariant)
            }
        }
    }

    if (editingName) {
        DeviceNameDialog(
            effectiveName = effectiveName,
            customName = state.senderDisplayName,
            systemName = state.deviceName,
            onSave = { name ->
                editingName = false
                name?.let(onSenderDisplayNameChange)
            },
            onDismiss = { editingName = false },
        )
    }

    if (showsManualAdd) {
        ManualAddDialog(
            state = state,
            onManualHostChange = onManualHostChange,
            onManualPortChange = onManualPortChange,
            onConnect = {
                showsManualAdd = false
                onConnectManual()
            },
            onDismiss = { showsManualAdd = false },
        )
    }
}

/** A paired computer. Its status mark is the header's; tap or long press to manage it. */
@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun PairedDeviceRow(
    state: AndroidComposerUiState,
    trusted: MacService,
    onReconnect: (MacService) -> Unit,
    onDisconnect: (MacService) -> Unit,
    onForget: (MacService) -> Unit,
) {
    val isDisconnected = trusted.disconnectKey in state.disconnectedMacIDs
    val isConnected = state.connectedMacs.any { it.matchesReceiver(trusted) }
    val isConnecting = !isConnected && (
        state.services.any { it.matchesReceiver(trusted) && it.id in state.backgroundConnectingIDs } ||
            (state.isBusy && state.selectedMac?.matchesReceiver(trusted) == true)
        )
    val status = when {
        isConnected -> AndroidConnectionStatus.Connected
        isConnecting -> AndroidConnectionStatus.Connecting
        else -> AndroidConnectionStatus.Idle
    }
    var menuOpen by remember { mutableStateOf(false) }
    var confirmsRemoval by remember { mutableStateOf(false) }
    val name = deviceDisplayName(trusted, state.trustedMacs)
    Box {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .combinedClickable(
                    enabled = !state.isBusy,
                    onClickLabel = "管理设备",
                    onClick = { menuOpen = true },
                    onLongClick = { menuOpen = true },
                )
                .padding(horizontal = 16.dp, vertical = 14.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(14.dp),
        ) {
            Icon(AppIcons.Device, contentDescription = null, tint = MaterialTheme.colorScheme.primary, modifier = Modifier.size(26.dp))
            Column(modifier = Modifier.weight(1f)) {
                Text(
                    name,
                    style = MaterialTheme.typography.bodyLarge,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
                if (isDisconnected) {
                    Text("已断开", style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
            }
            Box(modifier = Modifier.size(20.dp), contentAlignment = Alignment.Center) {
                ConnectionStatusMark(status)
            }
        }
        TypeCarrierMenu(expanded = menuOpen, onDismissRequest = { menuOpen = false }) {
            DropdownMenuItem(
                // Disconnecting also stops connecting automatically; say only that when it isn't connected now.
                text = {
                    Text(
                        when {
                            isDisconnected -> "连接"
                            isConnected -> "断开"
                            else -> "不再自动连接"
                        },
                    )
                },
                onClick = {
                    menuOpen = false
                    if (isDisconnected) onReconnect(trusted) else onDisconnect(trusted)
                },
            )
            DropdownMenuItem(
                text = { Text("移除", color = MaterialTheme.colorScheme.error) },
                onClick = {
                    menuOpen = false
                    confirmsRemoval = true
                },
            )
        }
    }
    // Removing deletes the pairing, unlike disconnecting, so ask first.
    if (confirmsRemoval) {
        AlertDialog(
            onDismissRequest = { confirmsRemoval = false },
            title = { Text("移除 $name？") },
            text = { Text("移除后需要重新配对才能连接。") },
            confirmButton = {
                TextButton(onClick = {
                    confirmsRemoval = false
                    onForget(trusted)
                }) {
                    Text("移除", color = MaterialTheme.colorScheme.error)
                }
            },
            dismissButton = {
                TextButton(onClick = { confirmsRemoval = false }) { Text("取消") }
            },
        )
    }
}

@Composable
private fun NearbyDeviceRow(name: String, enabled: Boolean, onPair: () -> Unit, onHide: () -> Unit) {
    var menuOpen by remember { mutableStateOf(false) }
    Row(modifier = Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        Row(
            modifier = Modifier
                .weight(1f)
                .clickable(enabled = enabled, onClick = onPair)
                .padding(start = 16.dp, end = 8.dp, top = 14.dp, bottom = 14.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(14.dp),
        ) {
            Icon(AppIcons.Device, contentDescription = null, tint = MaterialTheme.colorScheme.primary, modifier = Modifier.size(26.dp))
            Text(name, modifier = Modifier.weight(1f), style = MaterialTheme.typography.bodyLarge, maxLines = 1, overflow = TextOverflow.MiddleEllipsis)
            Text(
                CarrierCopy.Sender.nearbyPair,
                style = MaterialTheme.typography.bodyLarge,
                color = if (enabled) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.onSurfaceVariant,
            )
        }
        Box(modifier = Modifier.padding(end = 4.dp)) {
            IconButton(onClick = { menuOpen = true }) {
                Icon(
                    Icons.Default.MoreHoriz,
                    contentDescription = "更多，$name",
                    tint = MaterialTheme.colorScheme.onSurfaceVariant,
                    modifier = Modifier.size(20.dp),
                )
            }
            TypeCarrierMenu(expanded = menuOpen, onDismissRequest = { menuOpen = false }, align = MenuAlign.End) {
                CompactMenuItem(
                    icon = Icons.Outlined.VisibilityOff,
                    text = CarrierCopy.Sender.nearbyHide,
                    onClick = {
                        menuOpen = false
                        onHide()
                    },
                )
            }
        }
    }
}

/** Folded by default: only there to undo 不再显示. */
@Composable
private fun HiddenDevicesHeader(expanded: Boolean, onToggle: () -> Unit) {
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .clickable(onClickLabel = if (expanded) "收起" else "展开", onClick = onToggle)
            .padding(horizontal = 16.dp, vertical = 16.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Text(CarrierCopy.Sender.nearbyHiddenTitle, modifier = Modifier.weight(1f), style = MaterialTheme.typography.bodyLarge)
        Icon(
            Icons.Filled.ChevronRight,
            contentDescription = null,
            tint = MaterialTheme.colorScheme.onSurfaceVariant,
            modifier = Modifier.rotate(if (expanded) 90f else 0f),
        )
    }
}

@Composable
private fun HiddenDeviceRow(name: String, onUnhide: () -> Unit) {
    Row(
        modifier = Modifier.fillMaxWidth().padding(start = 16.dp, end = 4.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Text(
            name,
            modifier = Modifier.weight(1f),
            style = MaterialTheme.typography.bodyLarge,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
            maxLines = 1,
            overflow = TextOverflow.MiddleEllipsis,
        )
        TextButton(onClick = onUnhide) {
            Text(CarrierCopy.Sender.nearbyUnhide, style = MaterialTheme.typography.bodyLarge)
        }
    }
}

@Composable
private fun PairingStatus(state: AndroidComposerUiState) {
    val prompt = state.pairingPrompt
    val connectingName = state.selectedMac?.takeIf { selected ->
        state.isBusy && state.trustedMacs.none { it.matchesReceiver(selected) }
    }?.name
    val failure = state.connectionFailureMessage
    if (prompt == null && connectingName == null && failure == null) return

    // A failed pairing reads like the home screen's warning note, with no button (same as iOS).
    if (prompt == null && connectingName == null && failure != null) {
        StatusNote(failure, StatusLevel.Warning)
        return
    }

    DeviceGroup {
        when {
            prompt != null -> Column(
                modifier = Modifier.padding(16.dp),
                verticalArrangement = Arrangement.spacedBy(10.dp),
            ) {
                Text("在 ${prompt.macName} 上核对这个数字", style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.SemiBold)
                Text(
                    if (prompt.code.length == 6) "${prompt.code.take(3)} ${prompt.code.drop(3)}" else prompt.code,
                    style = MaterialTheme.typography.displaySmall,
                    fontWeight = FontWeight.SemiBold,
                    fontFamily = FontFamily.Monospace,
                )
                Text(
                    "设备上显示的数字一致时，在设备上点“允许”完成配对。",
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
            }
            connectingName != null -> Row(
                modifier = Modifier.padding(16.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(10.dp),
            ) {
                CircularProgressIndicator(modifier = Modifier.size(18.dp), strokeWidth = 2.dp)
                Text("正在连接 $connectingName…")
            }
        }
    }
}

/** Adds a computer by the address and port its TypeCarrier shows, for when it is not found nearby. */
@Composable
private fun ManualAddDialog(
    state: AndroidComposerUiState,
    onManualHostChange: (String) -> Unit,
    onManualPortChange: (String) -> Unit,
    onConnect: () -> Unit,
    onDismiss: () -> Unit,
) {
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text("手动添加设备") },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                Text(
                    "附近找不到设备时，输入电脑端 TypeCarrier“本机”里的地址和端口。",
                    style = MaterialTheme.typography.bodyMedium,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
                OutlinedTextField(
                    value = state.manualHost,
                    onValueChange = onManualHostChange,
                    label = { Text("地址") },
                    singleLine = true,
                    modifier = Modifier.fillMaxWidth(),
                )
                OutlinedTextField(
                    value = state.manualPort,
                    onValueChange = onManualPortChange,
                    label = { Text("端口") },
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number),
                    singleLine = true,
                    modifier = Modifier.fillMaxWidth(),
                )
            }
        },
        confirmButton = {
            TextButton(onClick = onConnect, enabled = state.manualHost.isNotBlank() && !state.isBusy) {
                Text("连接")
            }
        },
        dismissButton = {
            TextButton(onClick = onDismiss) { Text("取消") }
        },
    )
}

@Composable
private fun DeviceSection(
    header: String,
    footer: String? = null,
    content: @Composable ColumnScope.() -> Unit,
) {
    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
        Text(
            header,
            modifier = Modifier.padding(horizontal = 16.dp),
            style = MaterialTheme.typography.titleSmall,
            fontWeight = FontWeight.SemiBold,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
        )
        DeviceGroup(content = content)
        if (footer != null) {
            Text(
                footer,
                modifier = Modifier.padding(horizontal = 16.dp),
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
        }
    }
}

@Composable
private fun DeviceGroup(content: @Composable ColumnScope.() -> Unit) {
    Surface(
        shape = RoundedCornerShape(20.dp),
        color = MaterialTheme.colorScheme.surface,
        modifier = Modifier.fillMaxWidth(),
    ) {
        Column(content = content)
    }
}

@Composable
private fun DeviceRowDivider() {
    HorizontalDivider(modifier = Modifier.padding(start = 56.dp))
}

/** Adds the end of the computer's ID when two computers in the same list share a name. */
private fun deviceDisplayName(service: MacService, list: List<MacService>): String {
    val duplicate = list.count { it.name == service.name } > 1
    val suffix = service.macID?.takeLast(6) ?: service.host
    return if (duplicate) "${service.name} · $suffix" else service.name
}

@Composable
private fun EditorPanel(
    state: AndroidComposerUiState,
    onTextChange: (String) -> Unit,
    onUndo: () -> Unit,
    onRedo: () -> Unit,
    onCopy: () -> Unit,
    onClear: () -> Unit,
    shouldAutoFocus: Boolean,
    onAutoFocusConsumed: () -> Unit,
    onFocusChanged: (Boolean) -> Unit,
    modifier: Modifier = Modifier,
) {
    val focusRequester = remember { FocusRequester() }
    val editorScrollState = rememberScrollState()
    var previousTextLength by remember { mutableStateOf(state.text.length) }
    var isFocused by remember { mutableStateOf(false) }
    // The text itself lives in the view model; only the cursor is saved here, so that re-creating
    // the Activity (rotation, dark mode, folding) keeps it where it was instead of at the start.
    var savedSelectionStart by rememberSaveable { mutableIntStateOf(state.text.length) }
    var savedSelectionEnd by rememberSaveable { mutableIntStateOf(state.text.length) }
    var fieldValueState by remember {
        mutableStateOf(TextFieldValue(text = state.text, selection = TextRange(savedSelectionStart, savedSelectionEnd)))
    }
    // Same handling as the String overload of BasicTextField: the view model's text wins, and the
    // selection and composition are kept (clamped to the new text).
    val fieldValue = fieldValueState.copy(text = state.text)
    SideEffect {
        if (fieldValue.selection != fieldValueState.selection || fieldValue.composition != fieldValueState.composition) {
            fieldValueState = fieldValue
        }
    }
    var lastReportedText by remember(state.text) { mutableStateOf(state.text) }
    LaunchedEffect(shouldAutoFocus) {
        if (shouldAutoFocus) {
            // Go on writing after the text, wherever the cursor was in the one before.
            val end = TextRange(state.text.length)
            fieldValueState = TextFieldValue(state.text, end)
            savedSelectionStart = end.start
            savedSelectionEnd = end.end
            focusRequester.requestFocus()
            onAutoFocusConsumed()
        }
    }
    LaunchedEffect(state.text) {
        val isAppending = state.text.length > previousTextLength
        previousTextLength = state.text.length
        if (isAppending) {
            editorScrollState.animateScrollTo(editorScrollState.maxValue)
        }
    }

    Surface(
        shape = RoundedCornerShape(26.dp),
        // A plain white card with a soft shadow, like the iOS editor panel; focus shows by the caret.
        color = MaterialTheme.colorScheme.surface,
        shadowElevation = 3.dp,
        modifier = modifier,
    ) {
        Column(
            modifier = Modifier
                .fillMaxSize()
                .padding(horizontal = 18.dp, vertical = 16.dp),
        ) {
            BasicTextField(
                value = fieldValue,
                onValueChange = { newValue ->
                    fieldValueState = newValue
                    savedSelectionStart = newValue.selection.start
                    savedSelectionEnd = newValue.selection.end
                    if (lastReportedText != newValue.text) {
                        lastReportedText = newValue.text
                        onTextChange(newValue.text)
                    }
                },
                textStyle = MaterialTheme.typography.bodyLarge.copy(color = MaterialTheme.colorScheme.onSurface),
                cursorBrush = SolidColor(MaterialTheme.colorScheme.primary),
                modifier = Modifier
                    .fillMaxWidth()
                    .weight(1f)
                    .verticalScroll(editorScrollState)
                    .focusRequester(focusRequester)
                    .onFocusChanged {
                        isFocused = it.isFocused
                        onFocusChanged(it.isFocused)
                    },
                decorationBox = { innerTextField ->
                    Box(modifier = Modifier.fillMaxSize()) {
                        if (state.text.isEmpty()) {
                            Text(
                                "输入或语音输入",
                                style = MaterialTheme.typography.bodyLarge,
                                color = MaterialTheme.colorScheme.onSurfaceVariant,
                            )
                        }
                        innerTextField()
                    }
                },
            )

            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(top = 12.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                // Same as iOS: undo and redo only once there is something to undo or redo, then
                // copy; clear sits alone at the end.
                if (state.canUndo || state.canRedo) {
                    EditorActionButton(onClick = onUndo, enabled = state.canUndo) {
                        Icon(AppIcons.Undo, contentDescription = "撤销文本编辑", modifier = Modifier.size(20.dp))
                    }
                    Spacer(modifier = Modifier.width(8.dp))
                    EditorActionButton(onClick = onRedo, enabled = state.canRedo) {
                        Icon(AppIcons.Redo, contentDescription = "重做文本编辑", modifier = Modifier.size(20.dp))
                    }
                    Spacer(modifier = Modifier.width(8.dp))
                }
                EditorActionButton(onClick = onCopy, enabled = state.text.isNotBlank()) {
                    Icon(AppIcons.Copy, contentDescription = "复制文本", modifier = Modifier.size(20.dp))
                }
                Spacer(modifier = Modifier.weight(1f))
                // Same as iOS: the count shows only near the limit, red once over it.
                val lengthIndicator = remember(state.text) { CarrierTextLengthIndicator.of(state.text) }
                lengthIndicator?.let { indicator ->
                    Text(
                        indicator.displayText,
                        style = MaterialTheme.typography.labelMedium.copy(fontFeatureSettings = "tnum"),
                        color = if (indicator.isOverLimit) StatusLevel.Error.color else MaterialTheme.colorScheme.onSurfaceVariant,
                        modifier = Modifier
                            .padding(end = 10.dp)
                            .semantics {
                                contentDescription = if (indicator.isOverLimit) {
                                    "已超过字数上限，${indicator.displayText}"
                                } else {
                                    "字数 ${indicator.displayText}"
                                }
                            },
                    )
                }
                EditorActionButton(onClick = onClear, enabled = state.text.isNotBlank()) {
                    Icon(AppIcons.Delete, contentDescription = "清空文本", modifier = Modifier.size(20.dp))
                }
            }
        }
    }
}

@Composable
private fun EditorActionButton(
    onClick: () -> Unit,
    enabled: Boolean,
    content: @Composable () -> Unit,
) {
    FilledTonalIconButton(
        onClick = onClick,
        enabled = enabled,
        modifier = Modifier.size(40.dp),
        content = content,
    )
}

/**
 * Keeps the screen from turning off while this window is visible, on every page. The system drops
 * the flag by itself when the app leaves the screen, so no permission or wake lock is involved.
 */
@Composable
private fun KeepScreenOn(enabled: Boolean) {
    val view = LocalView.current
    DisposableEffect(view, enabled) {
        view.keepScreenOn = enabled
        onDispose { view.keepScreenOn = false }
    }
}

/**
 * Off looks like any other button (grey, dark outlined icon); on takes the theme blue, as the
 * settings switches do (docs/ui-guidelines.md). The footer shows a short notice for each tap.
 */
@Composable
private fun KeepScreenOnToggle(checked: Boolean, onCheckedChange: (Boolean) -> Unit) {
    val colors = MaterialTheme.colorScheme
    FilledTonalIconToggleButton(
        checked = checked,
        onCheckedChange = onCheckedChange,
        colors = IconButtonDefaults.filledTonalIconToggleButtonColors(
            containerColor = colors.secondaryContainer,
            contentColor = colors.onSecondaryContainer,
            checkedContainerColor = colors.primaryContainer,
            checkedContentColor = colors.primary,
        ),
    ) {
        Icon(
            if (checked) AppIcons.KeepScreenOn else AppIcons.KeepScreenOff,
            contentDescription = if (checked) "屏幕常亮：已开启" else "屏幕常亮：已关闭",
        )
    }
}

@Composable
private fun Footer(
    state: AndroidComposerUiState,
    showsHideKeyboard: Boolean,
    onHideKeyboard: () -> Unit,
    onSaveDraft: () -> Unit,
    onSend: (pressesReturn: Boolean) -> Unit,
    onKeepsScreenOnChange: (Boolean) -> Unit,
    operationNotices: Flow<AndroidOperationNotice>,
) {
    // A short notice floats above the footer for a moment, moving with it when the keyboard
    // opens, like the iOS one. The system Toast can't be placed, so it would cover the keyboard.
    // Sent and draft saved are confirmed here; the send button only ever reads 发送 or 发送中.
    var shortNotice by rememberShortNotice(operationNotices)

    Box(modifier = Modifier.fillMaxWidth()) {
        // Draft sits on its own at the start, apart from Send; the screen toggle sits beside Send.
        Row(
            modifier = Modifier.fillMaxWidth(),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            FilledTonalIconButton(onClick = onSaveDraft, enabled = state.canSaveDraft) {
                Icon(AppIcons.SaveDraft, contentDescription = "保存草稿")
            }
            if (showsHideKeyboard) {
                Spacer(modifier = Modifier.width(8.dp))
                FilledTonalIconButton(onClick = onHideKeyboard) {
                    Icon(AppIcons.HideKeyboard, contentDescription = "收起键盘")
                }
            }
            Spacer(modifier = Modifier.weight(1f))
            if (state.showsKeepScreenOnToggle) {
                KeepScreenOnToggle(checked = state.keepsScreenOn) { value ->
                    onKeepsScreenOnChange(value)
                    shortNotice = ShortNoticeRequest(
                        if (value) CarrierCopy.Sender.screenKeepOnEnabled else CarrierCopy.Sender.screenKeepOnDisabled,
                    )
                }
                Spacer(modifier = Modifier.width(8.dp))
            }
            SendButton(
                title = sendButtonText(state.sendState),
                enabled = state.canSend,
                readiness = state.sendReadiness,
                longPressSendsReturn = state.longPressSendsReturn,
                returnGesture = state.sendWithReturnGesture,
                onSend = onSend,
            )
        }
        // 14dp above the buttons: they are 40dp tall but the row is 48dp (the minimum touch
        // target), so their tops sit 4dp lower.
        shortNotice?.let {
            ShortNotice(it.text, it.highlight, it.app, Modifier.align(Alignment.TopCenter).floatingAbove(10.dp))
        }
    }
}

private const val SHORT_NOTICE_MILLIS = 2_000L

/** The notice to show now: the latest of [notices], or one set by the page itself, for a moment. */
@Composable
private fun rememberShortNotice(notices: Flow<AndroidOperationNotice>): MutableState<ShortNoticeRequest?> {
    val shown = remember { mutableStateOf<ShortNoticeRequest?>(null) }
    LaunchedEffect(shown.value) {
        if (shown.value != null) {
            delay(SHORT_NOTICE_MILLIS)
            shown.value = null
        }
    }
    LaunchedEffect(notices) {
        notices.collect { shown.value = ShortNoticeRequest(it.text, it.highlight, it.app) }
    }
    return shown
}

/** Centred [gap] above the top edge it is aligned to, without taking layout space. */
private fun Modifier.floatingAbove(gap: Dp): Modifier = layout { measurable, constraints ->
    val placeable = measurable.measure(constraints.copy(minWidth = 0, minHeight = 0))
    layout(0, 0) { placeable.place(-placeable.width / 2, -placeable.height - gap.roundToPx()) }
}

/** A new instance per tap, so tapping again restarts the timer even with the same text. */
private class ShortNoticeRequest(val text: String, val highlight: String? = null, val app: String? = null)

/**
 * A short notice above the footer: the same light capsule as the send-with-Return bubble, or a
 * rounded card of two lines when it names an app.
 */
@Composable
private fun ShortNotice(text: String, highlight: String? = null, app: String? = null, modifier: Modifier = Modifier) {
    // The part to stress (the receiving device) is bold, in the ok level's soft green, like iOS.
    val styled = buildAnnotatedString {
        append(text)
        val start = highlight?.takeIf { it.isNotEmpty() }?.let { text.lastIndexOf(it) } ?: -1
        if (start >= 0) {
            addStyle(SpanStyle(color = StatusLevel.Ok.color, fontWeight = FontWeight.Bold), start, start + highlight!!.length)
        }
    }
    Surface(
        shape = if (app == null) RoundedCornerShape(50) else RoundedCornerShape(24.dp),
        color = MaterialTheme.colorScheme.surfaceContainer,
        contentColor = MaterialTheme.colorScheme.onSurface,
        shadowElevation = 6.dp,
        border = BorderStroke(0.5.dp, MaterialTheme.colorScheme.outlineVariant),
        modifier = modifier,
    ) {
        Column(
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(7.dp),
            modifier = Modifier
                .padding(horizontal = if (app == null) 16.dp else 24.dp, vertical = if (app == null) 9.dp else 13.dp)
                .semantics(mergeDescendants = true) {},
        ) {
            Text(
                styled,
                style = MaterialTheme.typography.bodyMedium,
                fontWeight = FontWeight.Medium,
                maxLines = 1,
                overflow = TextOverflow.MiddleEllipsis,
            )
            // On a line of its own under the device, as in the send confirmation.
            app?.let {
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    TargetAppBadge(it, size = 20.dp)
                    Text(
                        it,
                        style = MaterialTheme.typography.bodyMedium,
                        fontWeight = FontWeight.Bold,
                        color = StatusLevel.Ok.color,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                }
            }
        }
    }
}

private enum class SendPressPhase {
    Idle,
    /** Finger down, still short enough that releasing sends without Return. */
    Pressing,
    /** Past the safety threshold: the hold fill runs and releasing cancels. */
    Armed,
    /** The ring completed and the bubble shows: releasing sends with Return. */
    ReturnReady,
    /** The finger left the button; releasing does nothing. */
    Abandoned,
}

/**
 * Sends on a tap. With "手势发送并回车" on, a deliberate gesture sends and then presses Return on
 * the Mac. Return is the weightier action (it can submit a chat or run a command), so it never
 * rides on a tap, and a gesture that falls short sends nothing at all.
 * Both gestures share one shape: a light accent fill grows inside the capsule, the button shrinks
 * a little, and once ready a bubble above it says that releasing sends with Return. The fill
 * follows the action:
 * - Long press ([SendButtonPressTiming]): time held, past a short safety threshold. The fill
 *   spreads out from where the finger pressed, like ink soaking in under it.
 * - Swipe down ([SendButtonSwipeDistance]): distance slid down, frame by frame with no easing. The
 *   fill comes down from the top edge with the finger. Downward, so the finger never covers the
 *   bubble.
 * With the setting off this is a plain button. Mirrors `SendButton` on iOS.
 */
@Composable
private fun SendButton(
    title: String,
    enabled: Boolean,
    readiness: AndroidSendReadiness?,
    longPressSendsReturn: Boolean,
    returnGesture: SendWithReturnGesture,
    onSend: (pressesReturn: Boolean) -> Unit,
) {
    val view = LocalView.current
    val scope = rememberCoroutineScope()
    var phase by remember { mutableStateOf(SendPressPhase.Idle) }
    val holdProgress = remember { Animatable(0f) }
    /** Where the finger went down, in the button's space: the centre of the long-press fill. */
    var pressPoint by remember { mutableStateOf(Offset.Zero) }
    val currentEnabled by rememberUpdatedState(enabled)
    val currentLongPressSendsReturn by rememberUpdatedState(longPressSendsReturn)
    val currentReturnGesture by rememberUpdatedState(returnGesture)
    val currentOnSend by rememberUpdatedState(onSend)
    val swipes = longPressSendsReturn && returnGesture == SendWithReturnGesture.SwipeDown
    val holding = phase == SendPressPhase.Armed || phase == SendPressPhase.ReturnReady
    val scale by animateFloatAsState(if (holding) 0.95f else 1f, label = "sendPressScale")

    val colors = MaterialTheme.colorScheme
    val primary = colors.primary
    val containerColor = if (enabled) colors.secondaryContainer else colors.onSurface.copy(alpha = 0.12f)
    val contentColor = if (enabled) colors.onSecondaryContainer else colors.onSurface.copy(alpha = 0.38f)

    Box {
        Surface(
            shape = RoundedCornerShape(50),
            color = containerColor,
            contentColor = contentColor,
            modifier = Modifier
                .graphicsLayer {
                    scaleX = scale
                    scaleY = scale
                }
                .size(width = 116.dp, height = 40.dp)
                .semantics(mergeDescendants = true) {
                    role = Role.Button
                    contentDescription = title
                    onClick(label = "发送") {
                        if (currentEnabled) currentOnSend(false)
                        true
                    }
                    if (longPressSendsReturn) {
                        customActions = listOf(
                            CustomAccessibilityAction("发送并回车") {
                                if (currentEnabled) currentOnSend(true)
                                true
                            },
                        )
                    }
                }
                .pointerInput(Unit) {
                    awaitEachGesture {
                        val down = awaitFirstDown(requireUnconsumed = false)
                        pressPoint = down.position
                        phase = SendPressPhase.Pressing
                        val swiping = currentLongPressSendsReturn &&
                            currentReturnGesture == SendWithReturnGesture.SwipeDown
                        val timer = scope.launch {
                            // With the setting off, the swipe gesture, or nothing to send, no timer.
                            if (!currentLongPressSendsReturn || swiping || !currentEnabled) return@launch
                            delay(SendButtonPressTiming.HOLD_ARMED_MILLIS)
                            if (phase != SendPressPhase.Pressing) return@launch
                            phase = SendPressPhase.Armed
                            view.performHapticFeedback(HapticFeedbackConstants.CLOCK_TICK)
                            val fillMillis = SendButtonPressTiming.RETURN_READY_MILLIS - SendButtonPressTiming.HOLD_ARMED_MILLIS
                            holdProgress.snapTo(0f)
                            launch { holdProgress.animateTo(1f, tween(fillMillis.toInt(), easing = LinearEasing)) }
                            delay(fillMillis)
                            if (phase != SendPressPhase.Armed) return@launch
                            phase = SendPressPhase.ReturnReady
                            view.performHapticFeedback(HapticFeedbackConstants.LONG_PRESS)
                        }

                        val slop = 24.dp.toPx()
                        val sideSlop = SendButtonSwipeDistance.SIDE_SLOP_DP.dp.toPx()
                        val upSlop = SendButtonSwipeDistance.UP_SLOP_DP.dp.toPx()
                        fun isOutside(p: Offset): Boolean = if (swiping) {
                            // Anywhere below the button, a little above it, a generous margin aside.
                            p.x < -sideSlop || p.x > size.width + sideSlop || p.y < -upSlop
                        } else {
                            p.x < -slop || p.y < -slop || p.x > size.width + slop || p.y > size.height + slop
                        }

                        var endedPhase = SendPressPhase.Idle
                        try {
                            while (true) {
                                val change = awaitPointerEvent().changes.firstOrNull { it.id == down.id } ?: break
                                // Checked on the release too: lifting outside the button cancels.
                                val p = change.position
                                if (isOutside(p)) {
                                    if (phase != SendPressPhase.Abandoned) {
                                        phase = SendPressPhase.Abandoned
                                        timer.cancel()
                                        scope.launch { holdProgress.snapTo(0f) }
                                    }
                                } else if (swiping && currentEnabled && phase != SendPressPhase.Abandoned) {
                                    val dx = (p.x - down.position.x).toDp().value
                                    val dy = (p.y - down.position.y).toDp().value
                                    val slid = maxOf(0f, dy)
                                    when (phase) {
                                        SendPressPhase.Pressing -> {
                                            // Any real move ends the tap; only a downward one goes on.
                                            if (hypot(dx, dy) > SendButtonSwipeDistance.TAP_SLOP_DP) {
                                                phase = SendPressPhase.Armed
                                                view.performHapticFeedback(HapticFeedbackConstants.CLOCK_TICK)
                                            }
                                        }
                                        SendPressPhase.Armed -> if (slid >= SendButtonSwipeDistance.RETURN_READY_DP) {
                                            phase = SendPressPhase.ReturnReady
                                            view.performHapticFeedback(HapticFeedbackConstants.LONG_PRESS)
                                        }
                                        SendPressPhase.ReturnReady -> if (slid < SendButtonSwipeDistance.LEAVE_READY_DP) {
                                            phase = SendPressPhase.Armed
                                            view.performHapticFeedback(HapticFeedbackConstants.CLOCK_TICK)
                                        }
                                        else -> Unit
                                    }
                                    // The fill is the finger's distance on this frame, with no easing.
                                    val target = when (phase) {
                                        SendPressPhase.ReturnReady -> 1f
                                        SendPressPhase.Armed -> SendButtonSwipeDistance.progress(slid)
                                        else -> 0f
                                    }
                                    scope.launch { holdProgress.snapTo(target) }
                                    // Past the tap, the slide is the button's: nothing behind it scrolls.
                                    if (phase != SendPressPhase.Pressing) change.consume()
                                }
                                if (!change.pressed) break
                            }
                            endedPhase = phase
                        } finally {
                            timer.cancel()
                            phase = SendPressPhase.Idle
                            scope.launch { holdProgress.snapTo(0f) }
                        }
                        if (!currentEnabled) return@awaitEachGesture
                        when (endedPhase) {
                            SendPressPhase.Pressing -> currentOnSend(false)
                            SendPressPhase.ReturnReady -> currentOnSend(true)
                            else -> Unit
                        }
                    }
                },
        ) {
            // The fill is drawn inside the capsule's clip: down from the top edge for the swipe,
            // out from the press for the long press.
            Box(
                contentAlignment = Alignment.CenterStart,
                modifier = Modifier.drawBehind {
                    val progress = holdProgress.value
                    if (progress <= 0f) return@drawBehind
                    val color = primary.copy(alpha = 0.18f)
                    if (swipes) {
                        drawRect(color, size = Size(size.width, size.height * progress))
                    } else {
                        // Large enough at full progress to reach the corner farthest from the press.
                        val reach = listOf(
                            Offset.Zero, Offset(size.width, 0f), Offset(0f, size.height), Offset(size.width, size.height),
                        ).maxOf { (it - pressPoint).getDistance() }
                        drawCircle(color, radius = reach * progress, center = pressPoint)
                    }
                },
            ) {
                Row(
                    modifier = Modifier.fillMaxSize(),
                    horizontalArrangement = Arrangement.Center,
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    SendReadinessIcon(readiness)
                    Spacer(modifier = Modifier.width(8.dp))
                    Text(title, style = MaterialTheme.typography.labelLarge)
                }
            }
        }
        if (phase == SendPressPhase.ReturnReady) {
            ReleaseToSendWithReturnBubble(
                // Right-aligned with the button, 14dp above it, without taking layout space.
                modifier = Modifier
                    .align(Alignment.TopEnd)
                    .layout { measurable, constraints ->
                        val placeable = measurable.measure(
                            constraints.copy(minWidth = 0, minHeight = 0, maxWidth = Constraints.Infinity),
                        )
                        layout(0, 0) {
                            placeable.place(-placeable.width, -placeable.height - 14.dp.roundToPx())
                        }
                    },
            )
        }
    }
}

/** Shown above the send button once a long press is ready to send with Return. */
@Composable
private fun ReleaseToSendWithReturnBubble(modifier: Modifier = Modifier) {
    // A light card bubble like the iOS one: accent only on the Return icon.
    Surface(
        shape = RoundedCornerShape(50),
        color = MaterialTheme.colorScheme.surfaceContainer,
        contentColor = MaterialTheme.colorScheme.onSurface,
        shadowElevation = 6.dp,
        border = BorderStroke(0.5.dp, MaterialTheme.colorScheme.outlineVariant),
        modifier = modifier,
    ) {
        Row(
            modifier = Modifier.padding(horizontal = 14.dp, vertical = 9.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Icon(
                Icons.AutoMirrored.Filled.KeyboardReturn,
                contentDescription = null,
                tint = MaterialTheme.colorScheme.primary,
                modifier = Modifier.size(16.dp),
            )
            Spacer(modifier = Modifier.width(6.dp))
            Text("松开即发送并回车", style = MaterialTheme.typography.labelLarge)
        }
    }
}


@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun HistoryScreen(
    state: AndroidComposerUiState,
    onBack: () -> Unit,
    onOpenRecord: (AndroidCarrierRecord) -> Unit,
    onEdit: (AndroidCarrierRecord) -> Unit,
    onDelete: (AndroidCarrierRecord) -> Unit,
    operationNotices: Flow<AndroidOperationNotice>,
    onClearDrafts: () -> Unit,
    onClearHistory: () -> Unit,
) {
    val history = state.outgoingHistory
    val drafts = state.drafts
    // Saved so the page is the same after opening a record; gone once this page is left.
    var showsAllDrafts by rememberSaveable { mutableStateOf(false) }
    var searchOpen by rememberSaveable { mutableStateOf(false) }
    var searchText by rememberSaveable { mutableStateOf("") }
    var partToClear by remember { mutableStateOf<HistoryPart?>(null) }
    var actionMenuOpen by remember { mutableStateOf(false) }
    val search = remember(searchText) { RecordSearch(searchText) }
    val closeSearch = {
        searchOpen = false
        searchText = ""
    }
    BackHandler(enabled = searchOpen, onBack = closeSearch)

    val sections = remember(drafts, history, showsAllDrafts) { historySections(drafts, history, showsAllDrafts) }
    // Kept while the results are shown, so closing the search returns to the same place.
    val listState = rememberLazyListState()
    val results = remember(search, drafts, history) { if (search.isActive) searchSections(search, drafts, history) else emptyList() }
    // Results start at the top each time.
    val resultsState = key(search.isActive) { rememberLazyListState() }
    // Null at the top of the list, where the first header is still in sight.
    val topSection by remember(sections, results, search.isActive, resultsState) {
        derivedStateOf {
            val shown = if (search.isActive) results else sections
            val state = if (search.isActive) resultsState else listState
            state.firstVisibleItemIndex.takeIf { it > 0 }?.let(shown::sectionAt)
        }
    }
    // Results start with the title as large as it was; closing the search brings back the list's own.
    val listBarState = rememberTopAppBarState()
    val resultsBarState = key(search.isActive) {
        rememberTopAppBarState(listBarState.heightOffsetLimit, listBarState.heightOffset)
    }
    val scrollBehavior = TopAppBarDefaults.exitUntilCollapsedScrollBehavior(if (search.isActive) resultsBarState else listBarState)

    Scaffold(
        modifier = Modifier
            .fillMaxSize()
            .nestedScroll(scrollBehavior.nestedScrollConnection),
        topBar = {
            TypeCarrierTopAppBar(
                title = if (search.isActive) CarrierCopy.Shared.historySearchResultsTitle else "历史",
                onBack = onBack,
                scrollBehavior = scrollBehavior,
                isLarge = true,
                // The counts, or the section being read once the first header is out of sight.
                subtitle = when {
                    topSection != null -> topSection?.subtitle(history.size)
                    search.isActive -> results.joinToString(" · ") { "${it.count} 条${it.title}" }.ifEmpty { null }
                    else -> listOfNotNull(
                        "${drafts.size} 条草稿".takeIf { drafts.isNotEmpty() },
                        "${history.size} 条历史".takeIf { history.isNotEmpty() },
                    ).joinToString(" · ").ifEmpty { null }
                },
                actions = {
                    Box {
                        IconButton(onClick = { actionMenuOpen = true }) {
                            Icon(AppIcons.More, contentDescription = "历史操作")
                        }
                        TypeCarrierMenu(expanded = actionMenuOpen, onDismissRequest = { actionMenuOpen = false }, align = MenuAlign.End) {
                            HistoryPart.entries.forEach { part ->
                                DropdownMenuItem(
                                    text = { Text("清空${part.title}") },
                                    leadingIcon = { Icon(AppIcons.Delete, contentDescription = null) },
                                    // Clearing takes everything, not the matches.
                                    enabled = part.records(state).isNotEmpty() && !search.isActive,
                                    colors = MenuDefaults.itemColors(
                                        textColor = MaterialTheme.colorScheme.error,
                                        leadingIconColor = MaterialTheme.colorScheme.error,
                                    ),
                                    onClick = {
                                        actionMenuOpen = false
                                        partToClear = part
                                    },
                                )
                            }
                        }
                    }
                },
            )
        },
        containerColor = MaterialTheme.colorScheme.background,
    ) { innerPadding ->
        Box(
            modifier = Modifier
                .fillMaxSize()
                // The list runs to the bottom edge, behind the navigation bar.
                .padding(top = innerPadding.calculateTopPadding())
                .imePadding(),
        ) {
            if (search.isActive) {
                HistorySearchResults(
                    search = search,
                    sections = results,
                    listState = resultsState,
                    onOpenRecord = onOpenRecord,
                    onEdit = onEdit,
                    onDelete = onDelete,
                )
            } else if (sections.isEmpty()) {
                Box(contentAlignment = Alignment.Center, modifier = Modifier.fillMaxSize()) {
                    EmptyState(icon = AppIcons.History, title = "暂无记录")
                }
            } else {
                val openRow = rememberOpenRow(listState)
                LazyColumn(
                    state = listState,
                    modifier = Modifier.fillMaxSize(),
                    contentPadding = historyListPadding(),
                ) {
                    sections.forEach { section ->
                        item(key = section.title) { HistorySectionHeader(section.title, isFirst = section == sections.first()) }
                        itemsIndexed(section.records, key = { _, record -> record.id }) { index, record ->
                            RecordRow(
                                record = record,
                                place = RowPlace(isFirst = index == 0, isLast = index == section.itemCount - 2),
                                search = search,
                                openRow = openRow,
                                onOpen = { onOpenRecord(record) },
                                onEdit = { onEdit(record) },
                                onDelete = { onDelete(record) },
                            )
                        }
                        if (section.isFolded) {
                            item(key = "showAllDrafts") {
                                ShowAllDraftsRow(count = section.count, onClick = { showsAllDrafts = true })
                            }
                        }
                    }
                }
            }

            val shortNotice by rememberShortNotice(operationNotices)
            shortNotice?.let {
                ShortNotice(it.text, it.highlight, it.app, Modifier.align(Alignment.BottomCenter).navigationBarsPadding().padding(bottom = 24.dp))
            }

            HistorySearchBar(
                isOpen = searchOpen,
                text = searchText,
                onTextChange = { searchText = it },
                onOpen = { searchOpen = true },
                onClose = closeSearch,
                modifier = Modifier.align(Alignment.BottomEnd).navigationBarsPadding(),
            )
        }
    }

    partToClear?.let { part ->
        val isDrafts = part == HistoryPart.Drafts
        AlertDialog(
            onDismissRequest = { partToClear = null },
            confirmButton = {
                TextButton(onClick = {
                    if (isDrafts) onClearDrafts() else onClearHistory()
                    partToClear = null
                }) { Text("清空") }
            },
            dismissButton = {
                TextButton(onClick = { partToClear = null }) { Text("取消") }
            },
            title = { Text(if (isDrafts) "清空草稿箱？" else "清空历史记录？") },
            text = { Text("这会删除 ${part.records(state).size} 条${if (isDrafts) "草稿" else "历史记录"}，无法撤销。") },
        )
    }
}

private enum class HistoryPart(val title: String) {
    Drafts("草稿"),
    History("历史"),
    ;

    fun records(state: AndroidComposerUiState): List<AndroidCarrierRecord> =
        if (this == Drafts) state.drafts else state.outgoingHistory
}

/** Drafts shown until the rest is asked for, so that many of them do not push the history down. */
private const val FoldedDraftCount = 3

/** One header and its rows; [count] includes the drafts that are folded away. */
private data class HistorySection(
    val title: String,
    val records: List<AndroidCarrierRecord>,
    val count: Int = records.size,
    val showsTotal: Boolean = true,
) {
    val isFolded: Boolean get() = records.size < count

    /** The header, the rows, and the one that shows all drafts. */
    val itemCount: Int get() = 1 + records.size + if (isFolded) 1 else 0

    /** Only the days split the history; drafts and search results are whole, so a total would say nothing more. */
    fun subtitle(historyCount: Int): String = "$title $count 条" + if (showsTotal) "/共 $historyCount 条" else ""
}

/** Drafts on top, then what was sent, by day. */
private fun historySections(
    drafts: List<AndroidCarrierRecord>,
    history: List<AndroidCarrierRecord>,
    showsAllDrafts: Boolean,
): List<HistorySection> = buildList {
    if (drafts.isNotEmpty()) {
        val shown = if (showsAllDrafts) drafts else drafts.take(FoldedDraftCount)
        add(HistorySection(HistoryPart.Drafts.title, shown, count = drafts.size, showsTotal = false))
    }
    RecordTimeGroup.group(history).forEach { add(HistorySection(it.title, it.records)) }
}

/** Drafts and history together: people often do not remember whether a text was sent. */
private fun searchSections(
    search: RecordSearch,
    drafts: List<AndroidCarrierRecord>,
    history: List<AndroidCarrierRecord>,
): List<HistorySection> = listOf(HistoryPart.Drafts to drafts, HistoryPart.History to history)
    .map { (part, records) -> HistorySection(part.title, search.filter(records), showsTotal = false) }
    .filter { it.records.isNotEmpty() }

private fun List<HistorySection>.sectionAt(itemIndex: Int): HistorySection? {
    var end = 0
    return firstOrNull { section ->
        end += section.itemCount
        itemIndex < end
    }
}

@Composable
private fun HistorySectionHeader(title: String, isFirst: Boolean) {
    Text(
        title,
        // Larger than the row text (16sp): some phones' fonts hardly show the heavier weight.
        style = MaterialTheme.typography.titleMedium.copy(fontSize = 18.sp, fontWeight = FontWeight.Bold),
        color = MaterialTheme.colorScheme.onSurfaceVariant,
        modifier = Modifier
            // The top bar already leaves room above the first one.
            .padding(start = 16.dp, top = if (isFirst) 4.dp else 22.dp, bottom = 8.dp)
            .semantics { heading() },
    )
}

@Composable
private fun ShowAllDraftsRow(count: Int, onClick: () -> Unit) {
    Surface(
        onClick = onClick,
        shape = RowPlace(isFirst = false, isLast = true).shape,
        color = MaterialTheme.colorScheme.surface,
        modifier = Modifier.fillMaxWidth(),
    ) {
        Text(
            "显示全部 $count 条草稿",
            style = MaterialTheme.typography.bodyLarge,
            color = MaterialTheme.colorScheme.primary,
            modifier = Modifier.padding(horizontal = 16.dp, vertical = 14.dp),
        )
    }
}

/** The bottom leaves room for the search button, so it never covers the last record. */
@Composable
private fun historyListPadding(): PaddingValues {
    val navigationBar = WindowInsets.navigationBars.asPaddingValues().calculateBottomPadding()
    return PaddingValues(start = 20.dp, end = 20.dp, bottom = 84.dp + navigationBar)
}

@Composable
private fun HistorySearchResults(
    search: RecordSearch,
    sections: List<HistorySection>,
    listState: LazyListState,
    onOpenRecord: (AndroidCarrierRecord) -> Unit,
    onEdit: (AndroidCarrierRecord) -> Unit,
    onDelete: (AndroidCarrierRecord) -> Unit,
) {
    val openRow = rememberOpenRow(listState)
    val focusManager = LocalFocusManager.current
    // Scrolling the results hides the keyboard, as on iOS.
    LaunchedEffect(listState.isScrollInProgress) {
        if (listState.isScrollInProgress) focusManager.clearFocus()
    }
    LazyColumn(
        state = listState,
        modifier = Modifier.fillMaxSize(),
        contentPadding = historyListPadding(),
    ) {
        if (sections.isEmpty()) {
            item { EmptyState(icon = AppIcons.Search, title = CarrierCopy.Shared.historySearchNoResults) }
        }
        sections.forEach { section ->
            val (title, records) = section
            item(key = title) {
                HistorySectionHeader(title, isFirst = section == sections.first())
            }
            itemsIndexed(records, key = { _, record -> "$title-${record.id}" }) { index, record ->
                RecordRow(
                    record = record,
                    place = RowPlace(isFirst = index == 0, isLast = index == records.lastIndex),
                    search = search,
                    openRow = openRow,
                    onOpen = { onOpenRecord(record) },
                    onEdit = { onEdit(record) },
                    onDelete = { onDelete(record) },
                )
            }
        }
    }
}

/** Same as iOS: a round button at the bottom end that opens into a field above the keyboard. */
@Composable
private fun HistorySearchBar(
    isOpen: Boolean,
    text: String,
    onTextChange: (String) -> Unit,
    onOpen: () -> Unit,
    onClose: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val focusRequester = remember { FocusRequester() }
    // Not saved: coming back from a record keeps the search but not the keyboard.
    var focusOnOpen by remember { mutableStateOf(false) }
    if (!isOpen) {
        HistorySearchButton(
            icon = AppIcons.Search,
            description = CarrierCopy.Shared.historySearchPrompt,
            onClick = {
                focusOnOpen = true
                onOpen()
            },
            modifier = modifier.padding(16.dp),
        )
        return
    }
    LaunchedEffect(Unit) {
        if (focusOnOpen) focusRequester.requestFocus()
        focusOnOpen = false
    }
    Row(
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(10.dp),
        modifier = modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 10.dp),
    ) {
        HistorySearchField(text, onTextChange, Modifier.weight(1f).focusRequester(focusRequester))
        HistorySearchButton(icon = Icons.Filled.Close, description = "关闭搜索", onClick = onClose)
    }
}

@Composable
private fun HistorySearchButton(icon: ImageVector, description: String, onClick: () -> Unit, modifier: Modifier = Modifier) {
    Surface(
        onClick = onClick,
        shape = CircleShape,
        color = MaterialTheme.colorScheme.surface,
        shadowElevation = 3.dp,
        modifier = modifier.size(48.dp),
    ) {
        Box(contentAlignment = Alignment.Center) {
            Icon(icon, contentDescription = description, modifier = Modifier.size(22.dp))
        }
    }
}

@Composable
private fun HistorySearchField(text: String, onTextChange: (String) -> Unit, modifier: Modifier = Modifier) {
    val focusManager = LocalFocusManager.current
    val textStyle = MaterialTheme.typography.bodyLarge.copy(color = MaterialTheme.colorScheme.onSurface)
    BasicTextField(
        value = text,
        onValueChange = onTextChange,
        singleLine = true,
        textStyle = textStyle,
        cursorBrush = SolidColor(MaterialTheme.colorScheme.primary),
        keyboardOptions = KeyboardOptions(imeAction = ImeAction.Search),
        keyboardActions = KeyboardActions(onSearch = { focusManager.clearFocus() }),
        modifier = modifier,
        decorationBox = { innerTextField ->
            Row(
                verticalAlignment = Alignment.CenterVertically,
                modifier = Modifier
                    .heightIn(min = 48.dp)
                    .shadow(3.dp, CircleShape)
                    .background(MaterialTheme.colorScheme.surface, CircleShape)
                    .padding(start = 14.dp),
            ) {
                Icon(
                    AppIcons.Search,
                    contentDescription = null,
                    tint = MaterialTheme.colorScheme.onSurfaceVariant,
                    modifier = Modifier.size(20.dp),
                )
                Box(modifier = Modifier.weight(1f).padding(horizontal = 10.dp)) {
                    if (text.isEmpty()) {
                        Text(
                            CarrierCopy.Shared.historySearchPrompt,
                            style = textStyle,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                    }
                    innerTextField()
                }
                if (text.isNotEmpty()) {
                    IconButton(onClick = { onTextChange("") }, modifier = Modifier.size(44.dp)) {
                        Icon(
                            Icons.Filled.Cancel,
                            contentDescription = "清空",
                            tint = MaterialTheme.colorScheme.onSurfaceVariant,
                            modifier = Modifier.size(18.dp),
                        )
                    }
                }
            }
        },
    )
}

/** Same as iOS: the rows under one header share one card, with a line between them. */
private data class RowPlace(val isFirst: Boolean, val isLast: Boolean) {
    val shape: RoundedCornerShape
        get() {
            val top = if (isFirst) 18.dp else 0.dp
            val bottom = if (isLast) 18.dp else 0.dp
            return RoundedCornerShape(topStart = top, topEnd = top, bottomStart = bottom, bottomEnd = bottom)
        }
}

/** The one row whose swipe actions show, by record ID; scrolling closes it. */
@Composable
private fun rememberOpenRow(listState: LazyListState): MutableState<String?> {
    val openRow = remember { mutableStateOf<String?>(null) }
    LaunchedEffect(listState.isScrollInProgress) {
        if (listState.isScrollInProgress) openRow.value = null
    }
    return openRow
}

/** Same as iOS: tapping opens the detail; swiping toward the start offers the detail's main action and delete. */
@Composable
private fun RecordRow(
    record: AndroidCarrierRecord,
    place: RowPlace,
    search: RecordSearch,
    openRow: MutableState<String?>,
    onOpen: () -> Unit,
    onEdit: () -> Unit,
    onDelete: () -> Unit,
) {
    SwipeActionsRow(
        action = SwipeAction(record.editTitle, AppIcons.Edit, MaterialTheme.colorScheme.primary, onEdit),
        last = SwipeAction("删除", AppIcons.Delete, StatusLevel.Error.color, onDelete),
        isOpen = openRow.value == record.id,
        onOpenChange = { isOpen ->
            if (isOpen) openRow.value = record.id else if (openRow.value == record.id) openRow.value = null
        },
        modifier = Modifier.clip(place.shape),
    ) {
        RecordRowContent(record = record, place = place, search = search, onOpen = onOpen, onEdit = onEdit, onDelete = onDelete)
    }
}

private val AndroidCarrierRecord.editTitle: String
    get() = if (kind == AndroidRecordKind.Draft) CarrierCopy.Sender.reuseContinueDraft else CarrierCopy.Sender.reuseEditAgain

@Composable
private fun RecordRowContent(record: AndroidCarrierRecord, place: RowPlace, search: RecordSearch, onOpen: () -> Unit, onEdit: () -> Unit, onDelete: () -> Unit) {
    // While searching, the matches are highlighted and the row starts near the first one.
    val highlight = MaterialTheme.colorScheme.primaryContainer
    val text = remember(record.text, search, highlight) {
        buildAnnotatedString {
            search.excerpt(record.text).forEach { segment ->
                if (segment.isMatch) withStyle(SpanStyle(background = highlight)) { append(segment.text) } else append(segment.text)
            }
        }
    }
    Surface(
        modifier = Modifier
            .fillMaxWidth()
            .clickable(onClick = onOpen)
            .semantics {
                customActions = listOf(
                    CustomAccessibilityAction(record.editTitle) { onEdit(); true },
                    CustomAccessibilityAction("删除") { onDelete(); true },
                )
            },
        color = MaterialTheme.colorScheme.surface,
    ) {
        Column {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(12.dp),
                modifier = Modifier.padding(horizontal = 16.dp, vertical = 14.dp),
            ) {
                Column(verticalArrangement = Arrangement.spacedBy(4.dp), modifier = Modifier.weight(1f)) {
                    Text(text, style = MaterialTheme.typography.bodyLarge, maxLines = 2, overflow = TextOverflow.Ellipsis)
                    // Same as iOS: a mark before the time only when the record is not delivered.
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(5.dp)) {
                        record.status.listLevel?.let { level ->
                            StatusMark(
                                level,
                                size = 14.dp,
                                modifier = Modifier.semantics { contentDescription = record.status.localizedText() },
                            )
                        }
                        // Drafts and search results are not under day headers, so there the time names the day itself.
                        val isUnderDay = record.kind != AndroidRecordKind.Draft && !search.isActive
                        Text(
                            if (isUnderDay) RecordTimeText.grouped(record.listDate) else RecordTimeText.full(record.listDate),
                            style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                    }
                }
                Icon(
                    Icons.Default.ChevronRight,
                    contentDescription = null,
                    tint = MaterialTheme.colorScheme.onSurfaceVariant.copy(alpha = 0.5f),
                    modifier = Modifier.size(20.dp),
                )
            }
            if (!place.isLast) {
                HorizontalDivider(modifier = Modifier.padding(horizontal = 16.dp), color = MaterialTheme.colorScheme.outlineVariant)
            }
        }
    }
}

@Composable
private fun SectionCard(content: @Composable ColumnScope.() -> Unit) {
    ElevatedCard(
        colors = CardDefaults.elevatedCardColors(containerColor = MaterialTheme.colorScheme.surface),
        modifier = Modifier.fillMaxWidth(),
    ) {
        Column(modifier = Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(12.dp), content = content)
    }
}

/**
 * A settings group laid out like the platform's own settings: an optional header above the card,
 * list items edge to edge inside it (their own 16dp inset lines everything up), an optional footer below.
 */
@Composable
private fun SettingsGroup(
    title: String? = null,
    footer: String? = null,
    content: @Composable ColumnScope.() -> Unit,
) {
    Column(verticalArrangement = Arrangement.spacedBy(8.dp), modifier = Modifier.fillMaxWidth().padding(bottom = 12.dp)) {
        title?.let {
            Text(
                it,
                style = MaterialTheme.typography.titleSmall,
                color = MaterialTheme.colorScheme.primary,
                modifier = Modifier.padding(horizontal = 16.dp),
            )
        }
        ElevatedCard(
            colors = CardDefaults.elevatedCardColors(containerColor = MaterialTheme.colorScheme.surface),
            modifier = Modifier.fillMaxWidth(),
        ) {
            Column(content = content)
        }
        footer?.let {
            Text(
                it,
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                modifier = Modifier.padding(horizontal = 16.dp),
            )
        }
    }
}

@Composable
private fun SettingsListItem(
    headline: String,
    supporting: String? = null,
    trailing: @Composable (() -> Unit)? = null,
) {
    ListItem(
        headlineContent = { Text(headline) },
        supportingContent = supporting?.let { { Text(it) } },
        trailingContent = trailing,
        colors = ListItemDefaults.colors(containerColor = Color.Transparent),
    )
}

/**
 * A draft or a sent record, read only: editing and sending happen only in the home editor, so a sent
 * record keeps what was really sent. Same layout as iOS.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun RecordDetailScreen(
    record: AndroidCarrierRecord,
    onBack: () -> Unit,
    onEdit: () -> Unit,
    onCopy: () -> Unit,
    onDelete: () -> Unit,
    operationNotices: Flow<AndroidOperationNotice>,
) {
    var menuOpen by remember { mutableStateOf(false) }
    Scaffold(
        topBar = {
            TypeCarrierTopAppBar(
                title = record.status.localizedText(),
                subtitle = "${RecordTimeText.full(record.listDate)} · ${record.text.codePointCount(0, record.text.length)} 字",
                onBack = onBack,
                actions = {
                    Box {
                        IconButton(onClick = { menuOpen = true }) {
                            Icon(AppIcons.More, contentDescription = "记录操作")
                        }
                        TypeCarrierMenu(expanded = menuOpen, onDismissRequest = { menuOpen = false }, align = MenuAlign.End) {
                            DropdownMenuItem(
                                text = { Text("删除") },
                                leadingIcon = { Icon(AppIcons.Delete, contentDescription = null) },
                                colors = MenuDefaults.itemColors(
                                    textColor = MaterialTheme.colorScheme.error,
                                    leadingIconColor = MaterialTheme.colorScheme.error,
                                ),
                                onClick = {
                                    menuOpen = false
                                    onDelete()
                                },
                            )
                        }
                    }
                },
            )
        },
        containerColor = MaterialTheme.colorScheme.background,
        modifier = Modifier.fillMaxSize(),
    ) { innerPadding ->
        Column(
            verticalArrangement = Arrangement.spacedBy(14.dp),
            modifier = Modifier
                .fillMaxSize()
                .padding(innerPadding)
                .padding(horizontal = 20.dp)
                .padding(top = 8.dp, bottom = 18.dp),
        ) {
            if (record.status == AndroidRecordStatus.Failed) {
                record.detail?.let { StatusNote(it, StatusLevel.Warning) }
            }
            if (record.kind == AndroidRecordKind.Outgoing) RecordTargetCard(record)
            Surface(
                shape = RoundedCornerShape(26.dp),
                color = MaterialTheme.colorScheme.surface,
                modifier = Modifier.fillMaxWidth().weight(1f),
            ) {
                SelectionContainer(modifier = Modifier.fillMaxSize().verticalScroll(rememberScrollState())) {
                    Text(
                        record.text,
                        style = MaterialTheme.typography.bodyLarge,
                        modifier = Modifier.fillMaxWidth().padding(horizontal = 18.dp, vertical = 16.dp),
                    )
                }
            }
            Box(modifier = Modifier.fillMaxWidth()) {
                Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                    RecordActionButton("复制", AppIcons.Copy, isMain = false, onClick = onCopy, modifier = Modifier.weight(1f))
                    RecordActionButton(record.editTitle, AppIcons.Edit, isMain = true, onClick = onEdit, modifier = Modifier.weight(1f))
                }
                val shortNotice by rememberShortNotice(operationNotices)
                shortNotice?.let { ShortNotice(it.text, it.highlight, it.app, Modifier.align(Alignment.TopCenter).floatingAbove(14.dp)) }
            }
        }
    }
}

/** Where it went: the device, and the app in front there when it was sent. */
@Composable
private fun RecordTargetCard(record: AndroidCarrierRecord) {
    Surface(shape = RoundedCornerShape(18.dp), color = MaterialTheme.colorScheme.surface, modifier = Modifier.fillMaxWidth()) {
        Column(modifier = Modifier.padding(horizontal = 18.dp, vertical = 2.dp)) {
            RecordTargetLine(CarrierCopy.Sender.recordSentTo, record.targetDeviceName ?: CarrierCopy.Sender.recordTargetUnknown)
            // A text that did not arrive was not pasted anywhere.
            record.targetAppName?.takeIf { record.status != AndroidRecordStatus.Failed }?.let { app ->
                HorizontalDivider(color = MaterialTheme.colorScheme.outlineVariant)
                RecordTargetLine(CarrierCopy.Sender.targetPasteInto, app) { TargetAppBadge(app, 20.dp) }
            }
        }
    }
}

@Composable
private fun RecordTargetLine(label: String, value: String, mark: @Composable () -> Unit = {}) {
    Row(
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(6.dp),
        modifier = Modifier.fillMaxWidth().heightIn(min = 42.dp),
    ) {
        Text(label, style = MaterialTheme.typography.bodyMedium)
        Spacer(modifier = Modifier.weight(1f))
        mark()
        Text(
            value,
            style = MaterialTheme.typography.bodyMedium,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
            maxLines = 1,
            overflow = TextOverflow.MiddleEllipsis,
        )
    }
}

/** Two of these share a row at the same size; the main one has the accent color. */
@Composable
private fun RecordActionButton(title: String, icon: ImageVector, isMain: Boolean, onClick: () -> Unit, modifier: Modifier = Modifier) {
    Button(
        onClick = onClick,
        colors = if (isMain) {
            ButtonDefaults.buttonColors()
        } else {
            ButtonDefaults.buttonColors(
                containerColor = MaterialTheme.colorScheme.surface,
                contentColor = MaterialTheme.colorScheme.onSurface,
            )
        },
        contentPadding = PaddingValues(horizontal = 12.dp),
        modifier = modifier.height(52.dp),
    ) {
        Icon(icon, contentDescription = null, modifier = Modifier.size(20.dp))
        Spacer(modifier = Modifier.width(8.dp))
        Text(title, style = MaterialTheme.typography.bodyLarge, fontWeight = FontWeight.SemiBold, maxLines = 1)
    }
}

/**
 * Edits this device's name: the same fields and actions as the iOS and Mac editors. The field starts
 * with the name in use. "使用系统名称" (only while a custom name is set) only fills the field; like
 * any edit, it takes effect on 保存, and 取消 keeps the old name.
 * [onSave] gets the value to store ("" for the system name), or null when nothing changed.
 */
@Composable
private fun DeviceNameDialog(
    effectiveName: String,
    customName: String,
    systemName: String,
    onSave: (String?) -> Unit,
    onDismiss: () -> Unit,
) {
    var draft by remember { mutableStateOf(effectiveName) }
    var systemSelected by remember { mutableStateOf(false) }
    val pending = DeviceNameEdit.nameToSave(draft, customName, systemName, systemSelected)
    val showsSystemName = systemSelected && draft.trim() == systemName.trim()
    val focusRequester = remember { FocusRequester() }
    LaunchedEffect(Unit) { focusRequester.requestFocus() }

    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text("本机名称") },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                OutlinedTextField(
                    value = draft,
                    onValueChange = { draft = DeviceNameLimit.clipped(it) },
                    singleLine = true,
                    placeholder = { Text(systemName) },
                    trailingIcon = {
                        if (draft.isNotEmpty()) {
                            IconButton(onClick = { draft = "" }) {
                                Icon(Icons.Filled.Close, contentDescription = "清空")
                            }
                        }
                    },
                    supportingText = { Text(CarrierCopy.Shared.deviceNameLengthHint) },
                    keyboardOptions = KeyboardOptions(imeAction = ImeAction.Done),
                    keyboardActions = KeyboardActions(onDone = { if (pending != null) onSave(pending) }),
                    modifier = Modifier.fillMaxWidth().focusRequester(focusRequester),
                )
                if (customName.isNotBlank()) {
                    val enabled = !showsSystemName
                    Surface(
                        onClick = {
                            draft = systemName
                            systemSelected = true
                        },
                        enabled = enabled,
                        shape = RoundedCornerShape(16.dp),
                        color = MaterialTheme.colorScheme.surface,
                        modifier = Modifier.fillMaxWidth(),
                    ) {
                        Row(
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(12.dp),
                            modifier = Modifier.padding(horizontal = 16.dp, vertical = 12.dp),
                        ) {
                            Icon(
                                Icons.Filled.PhoneAndroid,
                                contentDescription = null,
                                tint = if (enabled) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.onSurface.copy(alpha = 0.38f),
                            )
                            Column {
                                Text(
                                    "使用系统名称",
                                    style = MaterialTheme.typography.labelLarge,
                                    color = if (enabled) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.onSurface.copy(alpha = 0.38f),
                                )
                                Text(
                                    systemName,
                                    style = MaterialTheme.typography.bodySmall,
                                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                                    maxLines = 1,
                                    overflow = TextOverflow.Ellipsis,
                                )
                            }
                        }
                    }
                }
            }
        },
        confirmButton = {
            TextButton(onClick = { onSave(pending) }, enabled = pending != null) { Text("保存") }
        },
        dismissButton = {
            TextButton(onClick = onDismiss) { Text("取消") }
        },
    )
}

@Composable
private fun SettingsScreen(
    state: AndroidComposerUiState,
    onBack: () -> Unit,
    onLaunchesIntoInputModeChange: (Boolean) -> Unit,
    onLongPressSendsReturnChange: (Boolean) -> Unit,
    onSendWithReturnGestureChange: (SendWithReturnGesture) -> Unit,
    onShowsKeepScreenOnToggleChange: (Boolean) -> Unit,
    onAppearanceChange: (AppAppearance) -> Unit,
    onTargetWhileTypingChange: (TargetWhileTyping) -> Unit,
    onShowsHideKeyboardButtonChange: (Boolean) -> Unit,
    onInputSensingChange: (Boolean) -> Unit,
) {
    ScreenScaffold(title = "设置", onBack = onBack) {
        SettingsGroup {
            AppearanceRow(selected = state.appearance, onSelect = onAppearanceChange)
        }

        SettingsGroup {
            SettingsListItem(
                headline = "启动时进入输入状态",
                supporting = "打开应用后自动聚焦主输入框。",
                trailing = {
                    Switch(checked = state.launchesIntoInputMode, onCheckedChange = onLaunchesIntoInputModeChange)
                },
            )
            HorizontalDivider(modifier = Modifier.padding(horizontal = 16.dp))
            SettingsListItem(
                headline = "输入时的发送目标",
                supporting = "键盘弹出时发送目标放在哪里：收成右上角的按钮；或在输入框上方保留整条，输入框会矮一些。",
            )
            // Its own row: beside the text the two labels get squeezed to a few characters.
            TargetWhileTypingPicker(
                selected = state.targetWhileTyping,
                onSelect = onTargetWhileTypingChange,
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(start = 16.dp, end = 16.dp, bottom = 12.dp),
            )
            HorizontalDivider(modifier = Modifier.padding(horizontal = 16.dp))
            SettingsListItem(
                headline = "显示收起键盘按钮",
                supporting = "键盘弹出时在保存草稿旁显示按钮，点一下收起键盘。",
                trailing = {
                    Switch(checked = state.showsHideKeyboardButton, onCheckedChange = onShowsHideKeyboardButtonChange)
                },
            )
            HorizontalDivider(modifier = Modifier.padding(horizontal = 16.dp))
            SettingsListItem(
                headline = "手势发送并回车",
                supporting = sendWithReturnSupportingText(state.longPressSendsReturn, state.sendWithReturnGesture),
                trailing = {
                    Switch(
                        checked = state.longPressSendsReturn,
                        onCheckedChange = onLongPressSendsReturnChange,
                    )
                },
            )
            if (state.longPressSendsReturn) {
                SettingsListItem(
                    headline = "手势",
                    trailing = {
                        SendWithReturnGesturePicker(
                            selected = state.sendWithReturnGesture,
                            onSelect = onSendWithReturnGestureChange,
                        )
                    },
                )
            }
            HorizontalDivider(modifier = Modifier.padding(horizontal = 16.dp))
            SettingsListItem(
                headline = "显示屏幕常亮开关",
                supporting = "在发送按钮旁显示开关，开启后停留在应用内时屏幕不会熄灭。",
                trailing = {
                    Switch(
                        checked = state.showsKeepScreenOnToggle,
                        onCheckedChange = onShowsKeepScreenOnToggleChange,
                    )
                },
            )
        }

        SettingsGroup(
            title = "实验功能",
            footer = "在发送按钮上标出 Mac 的光标能否接收文字。要判断 Chrome、ChatGPT 等应用，可在 Mac 的设置里打开「增强检测」。",
        ) {
            SettingsListItem(
                headline = "输入状态感知",
                trailing = {
                    Switch(checked = state.inputSensingEnabled, onCheckedChange = onInputSensingChange)
                },
            )
            HorizontalDivider(modifier = Modifier.padding(horizontal = 16.dp))
            InputSensingLegendRow(AndroidSendReadiness.WillLand, "光标在输入框")
            InputSensingLegendRow(AndroidSendReadiness.Unsure, "无法判断，照常发送")
            InputSensingLegendRow(AndroidSendReadiness.WontLand, "粘贴不进去，发送前先确认")
            Spacer(Modifier.height(8.dp))
        }
    }
}

private fun sendWithReturnSupportingText(on: Boolean, gesture: SendWithReturnGesture): String = when {
    !on -> "打开后，长按或下滑发送按钮到出现提示再松开，文本粘贴到 Mac 后会再按一次回车。"
    gesture == SendWithReturnGesture.SwipeDown -> "按住发送按钮向下滑到出现提示再松开，文本粘贴到 Mac 后会再按一次回车。"
    else -> "长按发送按钮到出现提示再松开，文本粘贴到 Mac 后会再按一次回车。"
}

/** The current choice at the end of the row; a tap opens the three, like the iOS picker. */
@Composable
private fun AppearanceRow(selected: AppAppearance, onSelect: (AppAppearance) -> Unit) {
    var expanded by remember { mutableStateOf(false) }
    ListItem(
        headlineContent = { Text("外观") },
        trailingContent = {
            Box {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text(selected.title, style = MaterialTheme.typography.bodyLarge, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    Icon(
                        Icons.Filled.UnfoldMore,
                        contentDescription = null,
                        tint = MaterialTheme.colorScheme.onSurfaceVariant,
                        modifier = Modifier.padding(start = 4.dp).size(18.dp),
                    )
                }
                TypeCarrierMenu(expanded = expanded, onDismissRequest = { expanded = false }, align = MenuAlign.End) {
                    AppAppearance.entries.forEach { option ->
                        DropdownMenuItem(
                            text = { Text(option.title) },
                            leadingIcon = {
                                if (option == selected) {
                                    Icon(Icons.Filled.Check, contentDescription = "已选", tint = MaterialTheme.colorScheme.primary)
                                }
                            },
                            onClick = {
                                expanded = false
                                onSelect(option)
                            },
                        )
                    }
                }
            }
        },
        colors = ListItemDefaults.colors(containerColor = Color.Transparent),
        modifier = Modifier.clickable(onClickLabel = "选择外观") { expanded = true },
    )
}

/** Where the target goes while typing; the same two options as iOS. */
@Composable
private fun TargetWhileTypingPicker(
    selected: TargetWhileTyping,
    onSelect: (TargetWhileTyping) -> Unit,
    modifier: Modifier = Modifier,
) {
    val options = listOf(TargetWhileTyping.Button to "收成按钮", TargetWhileTyping.Bar to "整条")
    SingleChoiceSegmentedButtonRow(modifier = modifier) {
        options.forEachIndexed { index, (value, label) ->
            SegmentedButton(
                selected = value == selected,
                onClick = { onSelect(value) },
                shape = SegmentedButtonDefaults.itemShape(index = index, count = options.size),
                icon = {},
                colors = typeCarrierSegmentedColors(),
            ) {
                Text(label, maxLines = 1)
            }
        }
    }
}

/** Two-option segmented control, like the iOS segmented picker. */
@Composable
private fun SendWithReturnGesturePicker(
    selected: SendWithReturnGesture,
    onSelect: (SendWithReturnGesture) -> Unit,
) {
    val options = listOf(SendWithReturnGesture.LongPress to "长按", SendWithReturnGesture.SwipeDown to "下滑")
    SingleChoiceSegmentedButtonRow {
        options.forEachIndexed { index, (gesture, label) ->
            SegmentedButton(
                selected = gesture == selected,
                onClick = { onSelect(gesture) },
                shape = SegmentedButtonDefaults.itemShape(index = index, count = options.size),
                icon = {},
                colors = typeCarrierSegmentedColors(),
            ) {
                Text(label)
            }
        }
    }
}

@Composable
private fun AboutScreen(
    onBack: () -> Unit,
) {
    val context = LocalContext.current

    ScreenScaffold(title = "关于", onBack = onBack) {
        SectionCard {
            Text("TypeCarrier", style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.SemiBold)
            SettingsListItem("应用", "TypeCarrier")
            HorizontalDivider()
            SettingsListItem("版本", currentAppVersionText(context))
        }

        SectionCard {
            Text("更多平台", style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.SemiBold)
            PlatformDownloadItem(
                title = "iOS",
                supporting = "前往 App Store 下载。App Store 页面尚未上架，当前链接是占位位置；正式上架后替换为真实商店地址。",
                onOpen = { openExternalUrl(context, TypeCarrierAppStorePlaceholderUrl) },
            )
            HorizontalDivider()
            PlatformDownloadItem(
                title = "Android",
                supporting = "在 GitHub 最新 Release 下载 APK 侧载包。",
                onOpen = { openExternalUrl(context, TypeCarrierLatestReleaseUrl) },
            )
            HorizontalDivider()
            PlatformDownloadItem(
                title = "macOS",
                supporting = "在 GitHub 最新 Release 下载 Mac 侧载包。",
                onOpen = { openExternalUrl(context, TypeCarrierLatestReleaseUrl) },
            )
        }
    }
}

@Composable
private fun PlatformDownloadItem(
    title: String,
    supporting: String,
    onOpen: () -> Unit,
) {
    ListItem(
        headlineContent = { Text(title) },
        supportingContent = { Text(supporting) },
        trailingContent = {
            TextButton(onClick = onOpen) {
                Text("打开")
            }
        },
        colors = ListItemDefaults.colors(containerColor = Color.Transparent),
    )
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun DebugScreen(
    state: AndroidComposerUiState,
    diagnosticsText: String,
    onBack: () -> Unit,
    onExportDiagnostics: () -> Unit,
) {
    Scaffold(
        topBar = {
            // Same as iOS: export sits at the top end; the system share sheet also offers copying.
            TypeCarrierTopAppBar(
                title = "调试日志",
                onBack = onBack,
                actions = {
                    if (diagnosticsText.isNotBlank()) {
                        IconButton(onClick = onExportDiagnostics) {
                            Icon(AppIcons.Export, contentDescription = "导出日志")
                        }
                    }
                },
            )
        },
        containerColor = MaterialTheme.colorScheme.background,
        modifier = Modifier.fillMaxSize(),
    ) { innerPadding ->
        LazyColumn(
            modifier = Modifier
                .fillMaxSize()
                .padding(innerPadding)
                .navigationBarsPadding(),
            contentPadding = PaddingValues(horizontal = 20.dp, vertical = 12.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            item {
                SectionCard {
                    Text("连接自检", style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.SemiBold)
                    AndroidConnectionSelfCheck.findings(state).forEachIndexed { index, finding ->
                        if (index > 0) {
                            HorizontalDivider()
                        }
                        AndroidSelfCheckFindingRow(finding)
                    }
                }
            }

            item {
                SectionCard {
                    Text("连接", style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.SemiBold)
                    SettingsListItem("状态", state.connectionStatus.name)
                    HorizontalDivider()
                    SettingsListItem("本机设备", state.deviceName)
                    HorizontalDivider()
                    SettingsListItem("目标设备", state.selectedMac?.name ?: "无")
                    HorizontalDivider()
                    SettingsListItem("发现设备", if (state.services.isEmpty()) "无" else state.services.joinToString { it.name })
                    state.connectionFailureMessage?.let {
                        HorizontalDivider()
                        SettingsListItem("最近错误", it)
                    }
                }
            }

            item {
                Text("最近调试事件", style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.SemiBold)
            }

            if (state.diagnostics.isEmpty()) {
                item {
                    EmptyState(icon = AppIcons.Debug, title = "暂无调试事件")
                }
            } else {
                items(state.diagnostics, key = { it.id }) { event ->
                    Surface(
                        shape = RoundedCornerShape(16.dp),
                        color = MaterialTheme.colorScheme.surface,
                        tonalElevation = 1.dp,
                    ) {
                        ListItem(
                            headlineContent = { Text(event.name, fontWeight = FontWeight.SemiBold) },
                            supportingContent = {
                                Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
                                    Text(event.message)
                                    Text(event.timestamp.toDisplayTime())
                                }
                            },
                            colors = ListItemDefaults.colors(containerColor = Color.Transparent),
                        )
                    }
                }
            }
        }
    }
}

@Composable
private fun AndroidSelfCheckFindingRow(finding: AndroidSelfCheckFinding) {
    ListItem(
        headlineContent = {
            Text(finding.title, fontWeight = FontWeight.SemiBold)
        },
        supportingContent = {
            Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Text(finding.detail)
                finding.actionTitle?.let {
                    Text(it, fontWeight = FontWeight.Medium)
                }
            }
        },
        leadingContent = {
            Icon(finding.severity.icon, contentDescription = null, tint = finding.severity.statusLevel.themedColor)
        },
        colors = ListItemDefaults.colors(containerColor = Color.Transparent),
    )
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun TypeCarrierTopAppBar(
    title: String,
    onBack: () -> Unit,
    modifier: Modifier = Modifier,
    scrollBehavior: TopAppBarScrollBehavior? = null,
    subtitle: String? = null,
    isLarge: Boolean = false,
    actions: @Composable RowScope.() -> Unit = {},
) {
    val titleContent = @Composable {
        Column {
            Text(
                title,
                fontWeight = if (isLarge) FontWeight.Bold else null,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
            subtitle?.let {
                Text(
                    it,
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
            }
        }
    }
    val navigationIcon = @Composable {
        IconButton(onClick = onBack) {
            Icon(Icons.AutoMirrored.Filled.ArrowBack, contentDescription = "返回")
        }
    }
    val colors = TopAppBarDefaults.topAppBarColors(
        containerColor = MaterialTheme.colorScheme.background,
        scrolledContainerColor = MaterialTheme.colorScheme.background,
    )
    if (isLarge) {
        LargeTopAppBar(
            title = titleContent,
            actions = actions,
            navigationIcon = navigationIcon,
            colors = colors,
            modifier = modifier,
            scrollBehavior = scrollBehavior,
        )
    } else {
        TopAppBar(
            title = titleContent,
            actions = actions,
            navigationIcon = navigationIcon,
            colors = colors,
            modifier = modifier,
            scrollBehavior = scrollBehavior,
        )
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun ScreenScaffold(title: String, onBack: () -> Unit, content: @Composable ColumnScope.() -> Unit) {
    Scaffold(
        topBar = {
            TypeCarrierTopAppBar(title = title, onBack = onBack)
        },
        containerColor = MaterialTheme.colorScheme.background,
        modifier = Modifier.fillMaxSize(),
    ) { innerPadding ->
        Column(
            modifier = Modifier
                .fillMaxSize()
                .padding(innerPadding)
                .navigationBarsPadding()
                .verticalScroll(rememberScrollState())
                .padding(horizontal = 20.dp)
                .padding(top = 12.dp, bottom = 18.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp),
            content = content,
        )
    }
}

@Composable
private fun EmptyState(icon: androidx.compose.ui.graphics.vector.ImageVector, title: String) {
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .padding(vertical = 40.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        Icon(icon, contentDescription = null, tint = MaterialTheme.colorScheme.onSurfaceVariant)
        Text(title, color = MaterialTheme.colorScheme.onSurfaceVariant)
    }
}

private fun sendButtonText(sendState: AndroidSendState): String =
    when (sendState) {
        AndroidSendState.Sending -> "发送中"
        else -> "发送"
    }

/** The list's status mark level, or null when the record needs none (delivered, draft). */
private val AndroidRecordStatus.listLevel: StatusLevel?
    get() = when (this) {
        AndroidRecordStatus.Received,
        AndroidRecordStatus.PastePosted,
        AndroidRecordStatus.PasteUnverified,
        AndroidRecordStatus.PasteFailed,
        -> null
        AndroidRecordStatus.Failed -> StatusLevel.Warning
        AndroidRecordStatus.Queued, AndroidRecordStatus.Sent -> StatusLevel.InProgress
        AndroidRecordStatus.Draft -> null
    }

/** Same labels as iOS: queued and sent both read "发送中"; a paste result never reaches the phone. */
private fun AndroidRecordStatus.localizedText(): String =
    when (this) {
        AndroidRecordStatus.Draft -> "草稿"
        AndroidRecordStatus.Queued, AndroidRecordStatus.Sent -> CarrierCopy.Sender.recordSending
        AndroidRecordStatus.Received,
        AndroidRecordStatus.PastePosted,
        AndroidRecordStatus.PasteUnverified,
        AndroidRecordStatus.PasteFailed,
        -> CarrierCopy.Sender.deliveryReceived
        AndroidRecordStatus.Failed -> CarrierCopy.Sender.recordFailed
    }

private val displayTimeFormat = DateTimeFormatter.ofPattern("yyyy-MM-dd HH:mm")

/** Stored times are UTC; shown in the phone's time zone. */
private fun String.toDisplayTime(): String =
    runCatching { Instant.parse(this).atZone(ZoneId.systemDefault()).format(displayTimeFormat) }.getOrDefault(this)

private fun shareDiagnosticsFile(context: Context, file: File) {
    val uri = FileProvider.getUriForFile(context, "${context.packageName}.fileprovider", file)
    val sendIntent = Intent(Intent.ACTION_SEND).apply {
        type = "application/json"
        putExtra(Intent.EXTRA_STREAM, uri)
        putExtra(Intent.EXTRA_SUBJECT, "TypeCarrier Android diagnostics")
        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
    }
    try {
        context.startActivity(Intent.createChooser(sendIntent, "导出 TypeCarrier 日志").addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
    } catch (_: ActivityNotFoundException) {
        Toast.makeText(context, "没有可用的导出应用", Toast.LENGTH_SHORT).show()
    }
}

private fun openExternalUrl(context: Context, url: String) {
    val intent = Intent(Intent.ACTION_VIEW, Uri.parse(url)).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
    try {
        context.startActivity(intent)
    } catch (_: ActivityNotFoundException) {
        Toast.makeText(context, "没有可用的浏览器", Toast.LENGTH_SHORT).show()
    }
}

private fun currentAppVersionText(context: Context): String =
    try {
        val packageInfo = context.packageManager.getPackageInfo(context.packageName, 0)
        packageInfo.versionName ?: "未知"
    } catch (_: Exception) {
        "未知"
    }

/** iOS system colours (light): systemBlue, systemGroupedBackground, systemGray3/5/6, label. */
private val TypeCarrierLightColorScheme = lightColorScheme(
    primary = Color(0xFF007AFF),
    onPrimary = Color.White,
    primaryContainer = Color(0xFFD6E8FF),
    onPrimaryContainer = Color(0xFF002A5C),
    secondary = Color(0xFF8E8E93),
    onSecondary = Color.White,
    secondaryContainer = Color(0xFFE9E9EE),
    onSecondaryContainer = Color(0xFF1C1C1E),
    background = Color(0xFFF2F2F7),
    onBackground = Color(0xFF1C1C1E),
    surface = Color.White,
    onSurface = Color(0xFF1C1C1E),
    surfaceVariant = Color(0xFFF2F2F7),
    onSurfaceVariant = Color(0xFF6C6C70),
    surfaceTint = Color.Transparent,
    surfaceContainerLowest = Color.White,
    surfaceContainerLow = Color(0xFFF9F9FB),
    surfaceContainer = Color.White,
    surfaceContainerHigh = Color(0xFFF2F2F7),
    surfaceContainerHighest = Color(0xFFE5E5EA),
    outline = Color(0xFFC7C7CC),
    outlineVariant = Color(0xFFE5E5EA),
    // Destructive actions and errors use the shared error red, like iOS.
    error = StatusLevel.Error.color,
)

/**
 * iOS system colours (dark), role by role as above: a black page, cards one step lighter. Shadows
 * do not show on black, so what floats over a card (surfaceContainer: menus, notices) is lighter still.
 */
private val TypeCarrierDarkColorScheme = darkColorScheme(
    primary = Color(0xFF0A84FF),
    onPrimary = Color.White,
    primaryContainer = Color(0xFF12365C),
    onPrimaryContainer = Color(0xFFD6E8FF),
    secondary = Color(0xFF8E8E93),
    onSecondary = Color.White,
    secondaryContainer = Color(0xFF2C2C2E),
    onSecondaryContainer = Color.White,
    background = Color.Black,
    onBackground = Color.White,
    surface = Color(0xFF1C1C1E),
    onSurface = Color.White,
    surfaceVariant = Color(0xFF2C2C2E),
    onSurfaceVariant = Color(0xFF98989F),
    surfaceTint = Color.Transparent,
    surfaceContainerLowest = Color(0xFF1C1C1E),
    surfaceContainerLow = Color(0xFF242426),
    surfaceContainer = Color(0xFF2C2C2E),
    surfaceContainerHigh = Color(0xFF2C2C2E),
    surfaceContainerHighest = Color(0xFF3A3A3C),
    outline = Color(0xFF636366),
    outlineVariant = Color(0xFF38383A),
    error = StatusLevel.Error.color,
)

@Composable
fun TypeCarrierTheme(dark: Boolean, content: @Composable () -> Unit) {
    // Mirrors the iOS look: neutral page and cards, neutral grey tonal buttons, and the
    // iOS system blue as the only accent. No dynamic colour, so the app looks the same on every
    // phone and matches iOS. Surface tint is off so elevated surfaces stay neutral, not accent-tinted.
    // Status colours (connected, warnings) stay semantic and are set where they are used.
    MaterialTheme(
        colorScheme = if (dark) TypeCarrierDarkColorScheme else TypeCarrierLightColorScheme,
        content = content,
    )
}

/**
 * Marks the debug build next to the app title, so it is not mistaken for the installed release
 * app. Same orange "D" as the debug launcher badge; small enough not to crowd the title.
 */
@Composable
private fun DebugBuildTag() {
    if (!BuildConfig.DEBUG) return
    Box(
        contentAlignment = Alignment.Center,
        modifier = Modifier
            .size(20.dp)
            .background(DebugBuildTagColor, CircleShape)
            .semantics { contentDescription = "调试版" },
    ) {
        Text(
            "D",
            style = MaterialTheme.typography.labelMedium,
            fontWeight = FontWeight.Bold,
            color = Color.White,
        )
    }
}

/** The same orange as the debug launcher badge. */
private val DebugBuildTagColor = Color(0xFFF57C00)
