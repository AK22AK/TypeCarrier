import SwiftUI
import TypeCarrierCore
import UIKit

enum ComposerPreferenceKeys {
    static let launchesIntoInputMode = "launchesIntoInputMode"
    static let senderDisplayName = "senderDisplayName"
    static let longPressSendsReturn = "longPressSendsReturn"
    static let sendWithReturnGesture = "sendWithReturnGesture"
    static let showsKeepScreenOnToggle = "showsKeepScreenOnToggle"
    static let keepsScreenOn = "keepsScreenOn"
    static let showsHideKeyboardButton = "showsHideKeyboardButton"
    static let targetWhileTyping = "targetWhileTyping"
    static let inputSensing = "inputSensingEnabled"
    static let appearance = "appearance"
}

/// Where the send target goes while the keyboard is up.
enum TargetWhileTyping: String, CaseIterable {
    /// A Mac button beside history and more; the editor keeps its full height.
    case button
    /// The full-width capsule stays under the title; the editor is a capsule shorter.
    case bar
}

private enum Route: Hashable {
    case history, settings, about, debugFeatures, macs
    case record(CarrierRecord)
}

struct ComposerView: View {
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage(ComposerPreferenceKeys.launchesIntoInputMode) private var launchesIntoInputMode = false
    @AppStorage(ComposerPreferenceKeys.longPressSendsReturn) private var longPressSendsReturn = false
    @AppStorage(ComposerPreferenceKeys.sendWithReturnGesture) private var sendWithReturnGesture = SendWithReturnGesture.longPress
    @AppStorage(ComposerPreferenceKeys.showsKeepScreenOnToggle) private var showsKeepScreenOnToggle = false
    @AppStorage(ComposerPreferenceKeys.keepsScreenOn) private var keepsScreenOn = false
    @AppStorage(ComposerPreferenceKeys.showsHideKeyboardButton) private var showsHideKeyboardButton = false
    @AppStorage(ComposerPreferenceKeys.targetWhileTyping) private var targetWhileTyping = TargetWhileTyping.button
    @StateObject private var store = ComposerStore()
    @State private var isEditorFocused = false
    @State private var navigationPath: [Route] = []
    @State private var contentWidth: CGFloat = 0
    @State private var isHeaderCollapsed = false
    @State private var showsTargetPopover = false
    @State private var pendingEditorRefocus = false
    @State private var hasRequestedInitialEditorFocus = false
    @State private var shortNotice: ComposerStore.OperationNotice?
    @State private var shortNoticeTask: Task<Void, Never>?

    init() {
        let launchesIntoInputMode = UserDefaults.standard.object(
            forKey: ComposerPreferenceKeys.launchesIntoInputMode
        ) as? Bool ?? false
        _isHeaderCollapsed = State(initialValue: launchesIntoInputMode)
    }

    var body: some View {
        NavigationStack(path: $navigationPath) {
            ZStack {
                Color(uiColor: .systemGroupedBackground)
                    .ignoresSafeArea()

                VStack(spacing: 18) {
                    header
                    // The send target: a full-width capsule under the title. While typing it folds
                    // into a toolbar button so the editor keeps its height, unless the person
                    // chose to keep it (a shorter editor for an always visible target). A computer
                    // to pair with has no other way in, so its capsule stays.
                    if !isHeaderCollapsed || targetWhileTyping == .bar || offersNearbyMac {
                        targetCapsule
                            .padding(.top, isHeaderCollapsed ? 0 : -8)
                    }
                    connectionFailureNotice
                    editor
                    footer
                }
                .padding(.horizontal, 20)
                .padding(.top, pageTopPadding)
                .padding(.bottom, 18)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { contentWidth = $0 }
                .onChange(of: store.connectionStatus, initial: true) { _, status in
                    // First launches open on the full header, so the brand is seen. Once a Mac has
                    // connected, the app opens ready to type, unless the person chose otherwise.
                    let defaults = UserDefaults.standard
                    if status == .connected, defaults.object(forKey: ComposerPreferenceKeys.launchesIntoInputMode) == nil {
                        launchesIntoInputMode = true
                    }
                }
            }
            .navigationDestination(for: Route.self) { route in
                switch route {
                case .history:
                    CarrierHistoryView(store: store, notice: shortNotice, onEdit: edit)
                case .record(let record):
                    RecordDetailView(record: record, store: store, notice: shortNotice, onEdit: edit)
                case .settings:
                    ComposerSettingsView(store: store)
                case .about:
                    AboutView()
                case .debugFeatures:
                    DebugFeaturesView(store: store)
                case .macs:
                    MacPairingView(store: store, client: store.carrierService)
                }
            }
            // 首页一直保留系统导航栏（标题为空、inline），不随路由隐藏/显示，
            // 这样从子页面侧滑返回时导航栏不会在大标题和隐藏之间切换而跳变。
            .navigationTitle("")
            .navigationSubtitle("")
            .toolbarTitleDisplayMode(.inline)
            .toolbarBackground(.hidden, for: .navigationBar)
            .toolbar { homeToolbar }
        }
        .task {
            store.start()
            await requestInitialEditorFocusIfNeeded()
        }
        .overlay {
            SendTargetConfirmationOverlay(
                request: store.targetConfirmationRequest,
                current: store.selectedTarget,
                target: store.deliveryTarget,
                wontLandReason: store.wontLandReason,
                others: store.connectedReceivers.filter { $0.id != store.selectedTarget?.id },
                label: receiverLabel,
                onPick: { store.confirmSend(to: $0, request: $1) },
                onCancel: { store.targetConfirmationRequest = nil }
            )
        }
        .animation(.easeOut(duration: 0.18), value: store.targetConfirmationRequest)
        .alert(
            CarrierCopy.Sender.reuseTitle,
            isPresented: Binding(
                get: { store.recordToLoad != nil },
                set: { if !$0 { store.cancelLoading() } }
            ),
            presenting: store.recordToLoad
        ) { load in
            Button(CarrierCopy.Sender.reuseSaveAndReplace) {
                if store.saveDraftAndLoad(load.record) { showEditor() }
            }
            Button(CarrierCopy.Sender.reuseAppend) {
                if store.appendToEditor(load.record) { showEditor() }
            }
            Button(CarrierCopy.Sender.reuseReplace, role: .destructive) {
                if store.replaceEditorText(with: load.record) { showEditor() }
            }
            Button("取消", role: .cancel) {}
        } message: { load in
            Text(AlertPreview.text(load.editorText))
        }
        .alert(
            "草稿箱已满",
            isPresented: Binding(
                get: { store.draftLimitErrorMessage != nil },
                set: { isPresented in
                    if !isPresented {
                        store.dismissDraftLimitError()
                    }
                }
            )
        ) {
            Button("好", role: .cancel) {
                store.dismissDraftLimitError()
            }
        } message: {
            Text(store.draftLimitErrorMessage ?? "")
        }
        .onChange(of: isEditorFocused) { _, isFocused in
            if isFocused {
                collapseHeaderForEditing()
            } else {
                store.saveEditorTextNow()
                if !pendingEditorRefocus {
                    restoreHeaderAfterEditing()
                }
            }
        }
        .onChange(of: store.editorResetGeneration) { oldValue, newValue in
            guard oldValue != newValue, isEditorFocused || pendingEditorRefocus else {
                return
            }

            restoreEditorFocusAfterRebuild()
        }
        // The screen stays on only while the toggle is both shown on the home screen and on.
        // iOS honours this only while the app is in the foreground, so no other handling is needed.
        .onAppear { applyScreenStaysOn() }
        .onChange(of: showsKeepScreenOnToggle) { _, _ in applyScreenStaysOn() }
        .onChange(of: keepsScreenOn) { _, _ in applyScreenStaysOn() }
        .onChange(of: store.operationNotice) { _, notice in
            if let notice { showShortNotice(notice) }
        }
    }

    /// Puts a draft or a sent text into the editor to work on it there.
    private func edit(_ record: CarrierRecord) {
        if store.loadIntoEditor(record) { showEditor() }
    }

    private func showEditor() {
        navigationPath = []
        Task { @MainActor in
            // The editor cannot take the focus until the pages above it are gone.
            try? await Task.sleep(for: .milliseconds(600))
            if navigationPath.isEmpty { focusEditor() }
        }
    }

    private func applyScreenStaysOn() {
        UIApplication.shared.isIdleTimerDisabled = showsKeepScreenOnToggle && keepsScreenOn
    }

    /// Shows a one-line notice above the footer for a moment (the Android Toast's counterpart).
    private func showShortNotice(_ text: String) {
        showShortNotice(ComposerStore.OperationNotice(text: text))
    }

    private func showShortNotice(_ notice: ComposerStore.OperationNotice) {
        shortNoticeTask?.cancel()
        withAnimation(.snappy(duration: 0.2)) { shortNotice = notice }
        shortNoticeTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            withAnimation(.snappy(duration: 0.2)) { shortNotice = nil }
        }
    }

    @ViewBuilder
    private var header: some View {
        if !isHeaderCollapsed {
            HStack(alignment: .center, spacing: 12) {
                TypeCarrierHeaderLogoMark()
                    .frame(width: headerLogoSize, height: headerLogoSize)
                    .glassEffect(.regular.interactive(), in: .circle)
                    .accessibilityHidden(true)

                Text("TypeCarrier")
                    .font(.system(size: 34, weight: .bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// 编辑时 header 收起，品牌移到系统导航栏的标题位，发送目标收成右侧的一个按钮。
    @ToolbarContentBuilder
    private var homeToolbar: some ToolbarContent {
        if navigationPath.isEmpty {
            ToolbarItem(placement: .title) {
                Text("TypeCarrier")
                    .font(.system(size: 26, weight: .bold))
                    .lineLimit(1)
                    // The bar's title margin is narrower than the page's 20pt inset, so the title
                    // stood about 3pt left of the cards below. Nudged onto their edge, plus a point
                    // because a rounded card's edge reads further in than a straight letter stem.
                    .padding(.leading, 4)
                    // The toolbar sizes the title while connecting, when the retry button is still
                    // there, and does not grow it back afterwards; its own width keeps it whole.
                    .fixedSize()
                    .opacity(isHeaderCollapsed ? 1 : 0)
                    .allowsHitTesting(isHeaderCollapsed)
                    .accessibilityHidden(!isHeaderCollapsed)
            }
        }

        // While typing the target capsule folds into a button beside history and more, so the
        // editor keeps its height; tapping it shows the device and the app.
        // Retry and the target button are one slot: with no receiver to target it offers retry.
        if navigationPath.isEmpty && isHeaderCollapsed && targetWhileTyping == .button && !store.canRestartConnection {
            ToolbarItem(placement: .topBarTrailing) {
                targetButton
            }
        }

        if store.canRestartConnection {
            ToolbarItem(placement: .topBarTrailing) {
                restartConnectionButton
            }
        }

        ToolbarItem(placement: .topBarTrailing) {
            // 角标挂在图标上，和 Android 的 Material 角标一样压住右上角一块。
            historyButton
        }

        ToolbarItem(placement: .topBarTrailing) {
            moreMenu
        }
    }

    /// The send target as one full-width capsule: the device on the leading edge, the app a paste
    /// would land in on the trailing edge, so names of any length meet in the middle. With two or
    /// more receivers connected the capsule opens the target menu; the chevron sits right after
    /// the device name because only the device can be switched. The app is information.
    @ViewBuilder
    /// Tappable whenever a receiver is connected, like the folded button: the bubble shows the full
    /// device and app names the capsule may shorten, and switches devices when there are several.
    private var targetCapsule: some View {
        if store.connectionStatus == .connected {
            Button {
                showsTargetPopover = true
            } label: {
                targetCapsuleContent(showsChevron: store.showsTargetPicker, isInteractive: true)
            }
            .buttonStyle(.plain)
            .targetPopover(isPresented: $showsTargetPopover) { targetPopoverContent }
            .accessibilityLabel(targetAccessibilityLabel)
            .accessibilityHint(store.showsTargetPicker ? "切换已连接的设备" : "查看完整的设备名和应用名")
            .accessibilityIdentifier("receiverTargetPicker")
        } else if let offer = store.pairingOffer {
            Button {
                open(.macs)
            } label: {
                pairingOfferContent(offer)
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("pairMacPrompt")
        } else {
            targetCapsuleContent(showsChevron: false, isInteractive: false)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(targetAccessibilityLabel)
                .accessibilityIdentifier("connectionStatusText")
        }
    }

    private var offersNearbyMac: Bool {
        if case .nearby = store.pairingOffer { return true }
        return false
    }

    /// The capsule while nothing is connected and there is something to pair: the computer itself
    /// (or how many), or "未找到设备" on a phone that never paired, and the action on the trailing edge.
    private func pairingOfferContent(_ offer: ComposerStore.PairingOffer) -> some View {
        HStack(spacing: 6) {
            switch offer {
            case .nearby(let macs):
                Image(systemName: "desktopcomputer")
                    .font(.system(size: 13, weight: .medium))
                    .frame(width: 16)
                    .accessibilityHidden(true)
                Text(macs.count == 1 ? macs[0].name : CarrierCopy.Sender.nearbyMany(count: "\(macs.count)"))
                    .lineLimit(1)
                    .truncationMode(.middle)
            case .connectionsPage:
                ConnectionStatusIndicator(status: store.connectionStatus)
                Text(store.headerStatusText)
                    .lineLimit(1)
            }
            Spacer(minLength: 12)
            HStack(spacing: 3) {
                Text(offer == .connectionsPage ? CarrierCopy.Sender.nearbyOpenPairing : CarrierCopy.Sender.nearbyPair)
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .bold))
                    .accessibilityHidden(true)
            }
            .foregroundStyle(.tint)
            .fixedSize()
        }
        .font(.system(size: 15, weight: .medium))
        .padding(.leading, 12)
        .padding(.trailing, 14)
        .frame(height: 36)
        .frame(maxWidth: .infinity)
        .contentShape(Capsule())
        .glassEffect(.regular.interactive(), in: .capsule)
    }

    /// The app part of the target, or "已锁屏"; nil before the receiver reports one.
    private var targetAppName: String? {
        guard store.connectionStatus == .connected, let target = store.deliveryTarget else { return nil }
        return target.state == .locked ? CarrierCopy.Sender.targetLocked : target.appName
    }

    private var targetIsLocked: Bool {
        store.deliveryTarget?.state == .locked
    }

    private var targetAccessibilityLabel: String {
        "发送目标，\(store.headerAccessibilityText)\(targetAppName.map { "，粘贴到 \($0)" } ?? "")\(store.showsNewReceiverDot ? "，发现新设备" : "")"
    }

    /// One box for the whole connection. A new computer nearby adds a line under the target rather
    /// than a mark on it: it is news about the connection, not about the connected device.
    private func targetCapsuleContent(showsChevron: Bool, isInteractive: Bool) -> some View {
        // Half the one-line height, so one line is a capsule and two keep the same corners.
        let shape = RoundedRectangle(cornerRadius: 18, style: .circular)
        return VStack(spacing: 0) {
            targetCapsuleRow(showsChevron: showsChevron)
                .frame(height: 36)
            if store.showsNewReceiverDot {
                Divider()
                newReceiverRow
                    .frame(height: 32)
            }
        }
        .padding(.leading, 12)
        .padding(.trailing, 14)
        .frame(maxWidth: .infinity)
        .contentShape(shape)
        .glassEffect(isInteractive ? .regular.interactive() : .regular, in: shape)
        .animation(.snappy(duration: 0.25), value: store.showsNewReceiverDot)
    }

    private var newReceiverRow: some View {
        HStack(spacing: 6) {
            NewReceiverMark()
            Text(nearbyPopoverTitle)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: 8)
            // Down, like the device picker's: it opens the bubble, not a page.
            Image(systemName: "chevron.down")
                .font(.system(size: 11, weight: .bold))
        }
        .font(.system(size: 14))
        .foregroundStyle(.secondary)
    }

    private func targetCapsuleRow(showsChevron: Bool) -> some View {
        TargetSplitLayout(spacing: 12) {
            HStack(spacing: 6) {
                ConnectionStatusIndicator(status: store.connectionStatus)
                    .id(store.connectionStatus)
                    .fixedSize()

                Text(store.headerStatusText)
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    // Long device names keep both ends, as everywhere else device names are shown.
                    .truncationMode(.middle)
                if showsChevron {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.secondary)
                        .fixedSize()
                }
            }

            if let app = targetAppName {
                HStack(spacing: 6) {
                    if targetIsLocked {
                        Image(systemName: "lock.fill")
                            .font(.system(size: 12, weight: .semibold))
                    } else {
                        TargetAppBadge(name: app, size: 18)
                    }
                    Text(app)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                .foregroundStyle(.secondary)
            }
        }
        .font(.system(size: 15, weight: .medium))
    }

    /// The target bubble, shared by the capsule and the folded button, with its arrow on the
    /// control that opened it. Devices are the rows; the chosen one says below its name where the
    /// text lands, so it reads top-down: device, then app.
    private var targetPopoverContent: some View {
        let peers = store.showsTargetPicker ? store.connectedReceivers : []
        return VStack(spacing: 0) {
            if peers.isEmpty {
                targetPopoverRow(name: store.headerStatusText, isSelected: true, action: nil)
            } else {
                ForEach(Array(peers.enumerated()), id: \.element.id) { index, peer in
                    if index > 0 {
                        Divider().padding(.leading, 48)
                    }
                    targetPopoverRow(
                        name: receiverLabel(peer),
                        isSelected: store.targetSelection.selectedID == peer.id
                    ) {
                        store.selectReceiver(peer)
                    }
                }
            }
            nearbyPopoverRow
        }
        .padding(.vertical, 6)
        .frame(width: targetPopoverWidth(peers: peers))
    }

    /// Computers that can be paired, under the connected ones. New ones are announced until the
    /// person says so; afterwards the row is only a quiet way to the connections page.
    @ViewBuilder
    private var nearbyPopoverRow: some View {
        let nearby = store.nearbyUnpairedMacs
        if !nearby.isEmpty {
            Divider()
            if store.newNearbyMacs.isEmpty {
                Button(action: openPairingFromPopover) {
                    HStack(spacing: 12) {
                        Text(nearbyPopoverTitle)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer(minLength: 0)
                        Text(CarrierCopy.Sender.nearbyPair)
                            .foregroundStyle(.tint)
                            .fixedSize()
                    }
                    .font(.system(size: 15))
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        NewReceiverMark()
                            .frame(width: 20)
                        Text(nearbyPopoverTitle)
                            .lineLimit(2)
                            .truncationMode(.middle)
                    }
                    HStack(spacing: 0) {
                        Spacer(minLength: 0)
                        Button { store.acknowledgeNearbyMacs() } label: {
                            nearbyPopoverAction(CarrierCopy.Sender.nearbyAcknowledge)
                        }
                        .foregroundStyle(.secondary)
                        Button(action: openPairingFromPopover) {
                            nearbyPopoverAction(CarrierCopy.Sender.nearbyPair)
                        }
                        .foregroundStyle(.tint)
                        .fontWeight(.semibold)
                    }
                    .buttonStyle(.plain)
                    // The buttons' own padding reaches the bubble's edge inset.
                    .padding(.trailing, -12)
                }
                .font(.system(size: 15))
                .padding(.horizontal, 16)
                .padding(.top, 12)
            }
        }
    }

    /// 44pt tall, so the two actions are easy to hit side by side.
    private func nearbyPopoverAction(_ title: String) -> some View {
        Text(title)
            .padding(.horizontal, 12)
            .frame(height: 44)
            .contentShape(Rectangle())
    }

    private var nearbyPopoverTitle: String {
        let new = store.newNearbyMacs
        let nearby = store.nearbyUnpairedMacs
        if new.count == 1 { return CarrierCopy.Sender.nearbyOne(device: new[0].name) }
        if new.count > 1 { return CarrierCopy.Sender.nearbyMany(count: "\(new.count)") }
        return nearby.count == 1 ? nearby[0].name : CarrierCopy.Sender.nearbyKnownMany(count: "\(nearby.count)")
    }

    private func openPairingFromPopover() {
        showsTargetPopover = false
        open(.macs)
    }

    /// Just wide enough for the longest device name on one line, so names wrap only when even the
    /// widest bubble (the content width) cannot hold them; never narrower than a comfortable minimum.
    private func targetPopoverWidth(peers: [CarrierPeer]) -> CGFloat {
        func width(_ text: String, size: CGFloat, weight: UIFont.Weight) -> CGFloat {
            ceil((text as NSString).size(withAttributes: [.font: UIFont.systemFont(ofSize: size, weight: weight)]).width)
        }
        let selectedID = store.targetSelection.selectedID
        let names: [(String, Bool)] = peers.isEmpty
            ? [(store.headerStatusText, true)]
            : peers.map { (receiverLabel($0), $0.id == selectedID) }
        var textWidth = names.map { width($0.0, size: 17, weight: $0.1 ? .semibold : .regular) }.max() ?? 0
        if let app = targetAppName {
            // "粘贴到 [mark] app" or "🔒 已锁屏", spaced as in `targetPasteLine`.
            let line = targetIsLocked
                ? 13 + 6 + width(app, size: 15, weight: .regular)
                : width(CarrierCopy.Sender.targetPasteInto, size: 15, weight: .regular) + 6 + 20 + 6 + width(app, size: 15, weight: .regular)
            textWidth = max(textWidth, line)
        }
        if !store.nearbyUnpairedMacs.isEmpty {
            // The new-device line sits in the same column; the quiet one has "配对" beside it.
            textWidth = max(textWidth, width(nearbyPopoverTitle, size: 15, weight: .regular) + (store.newNearbyMacs.isEmpty ? 12 : 0))
        }
        // Row insets 16 + 16, the checkmark column 20 and its gap 12, plus slack: SwiftUI lays the
        // same string out a few points wider than UIKit measures it, which would wrap the last word.
        let ideal = textWidth + 64 + 12
        let widest = contentWidth > 0 ? contentWidth : 360
        return min(max(ideal, 220), widest)
    }

    private func targetPopoverRow(name: String, isSelected: Bool, action: (() -> Void)?) -> some View {
        Button {
            action?()
            showsTargetPopover = false
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Image(systemName: "checkmark")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.tint)
                    .opacity(isSelected ? 1 : 0)
                    .frame(width: 20)

                VStack(alignment: .leading, spacing: 6) {
                    Text(name)
                        .font(.system(size: 17, weight: isSelected ? .semibold : .regular))
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                        .truncationMode(.middle)
                        .multilineTextAlignment(.leading)

                    if isSelected, let app = targetAppName {
                        targetPasteLine(app: app)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    /// "粘贴到 [mark] 微信", as in the Mac's history detail; "🔒 已锁屏" when locked.
    private func targetPasteLine(app: String) -> some View {
        HStack(spacing: 6) {
            if targetIsLocked {
                Image(systemName: "lock.fill")
                    .font(.system(size: 13, weight: .semibold))
                Text(app)
            } else {
                Text(CarrierCopy.Sender.targetPasteInto)
                TargetAppBadge(name: app, size: 20)
                Text(app)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
        }
        .font(.system(size: 15))
        .foregroundStyle(.secondary)
    }

    /// The folded send target: a Mac whose corner shows the app's mark once the receiver reports
    /// one, and the connection mark until then. Opens the same menu as the capsule.
    private var targetButton: some View {
        Button {
            showsTargetPopover = true
        } label: {
            // The Mac glyph is wider than the clock and the ellipsis, so it sits two points
            // smaller to look the same size beside them.
            Image(systemName: "desktopcomputer")
                .font(.system(size: navigationBarIconSize - 2, weight: .medium))
                .badgeCutout(alignment: .bottomTrailing, size: CGSize(width: 13, height: 13), offset: CGSize(width: 4, height: 3))
                .overlay(alignment: .bottomTrailing) {
                    targetButtonCorner
                        .frame(width: 13, height: 13)
                        .offset(x: 4, y: 3)
                }
                .newReceiverDot(isShown: store.showsNewReceiverDot)
                .frame(width: headerActionWidth, height: headerActionHeight)
                // On the icon rather than the bar button: a bar button's popover grows out of the
                // toolbar glass over the button, while a view's popover sits below with an arrow.
                .targetPopover(isPresented: $showsTargetPopover) { targetPopoverContent }
        }
        .accessibilityLabel(targetAccessibilityLabel)
        .accessibilityIdentifier("targetButton")
    }

    @ViewBuilder
    private var targetButtonCorner: some View {
        if let app = targetAppName {
            if targetIsLocked {
                Image(systemName: "lock.fill")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(.secondary)
            } else {
                TargetAppBadge(name: app, size: 13)
            }
        } else {
            ConnectionStatusIndicator(status: store.connectionStatus)
                .id(store.connectionStatus)
                .scaleEffect(0.65)
        }
    }

    private func receiverLabel(_ peer: CarrierPeer) -> String {
        let duplicateName = store.connectedReceivers.filter { $0.displayName == peer.displayName }.count > 1
        var notes = peer.id.contains("appVariant=debug") ? ["Debug"] : []
        if duplicateName {
            let deviceID = peer.id.split(separator: "|").first?.split(separator: "=").last.map(String.init) ?? peer.id
            notes.append(String(deviceID.suffix(6)))
        }
        return notes.isEmpty ? peer.displayName : "\(peer.displayName) (\(notes.joined(separator: ", ")))"
    }

    private var restartConnectionButton: some View {
        Button {
            store.restartConnection()
        } label: {
            // The open arrow reads taller than the closed glyphs, so it sits a point smaller.
            Image(systemName: "arrow.clockwise")
                .font(.system(size: navigationBarIconSize - 1, weight: .medium))
                .frame(width: headerActionWidth, height: headerActionHeight)
        }
        .accessibilityLabel("重试连接")
    }

    private var historyButton: some View {
        Button {
            open(.history)
        } label: {
            Image(systemName: "clock.arrow.circlepath")
                .font(.system(size: navigationBarIconSize, weight: .medium))
                // Toolbar glass blends each layer on its own, so a badge laid over the clock let
                // its stroke show through. The badge now lives on the icon and cuts its shape out.
                .mask {
                    Rectangle()
                        .padding(-12)
                        .overlay(alignment: .topTrailing) {
                            if store.draftCount > 0 {
                                DraftCountBadge(count: store.draftCount)
                                    .padding(1)
                                    .background(Capsule())
                                    .alignmentGuide(.top) { $0[VerticalAlignment.center] }
                                    .alignmentGuide(.trailing) { $0[HorizontalAlignment.center] }
                                    .offset(x: 5, y: -3)
                                    .blendMode(.destinationOut)
                            }
                        }
                        .compositingGroup()
                }
                .overlay(alignment: .topTrailing) {
                    if store.draftCount > 0 {
                        DraftCountBadge(count: store.draftCount)
                            .alignmentGuide(.top) { $0[VerticalAlignment.center] }
                            .alignmentGuide(.trailing) { $0[HorizontalAlignment.center] }
                            .offset(x: 5, y: -3)
                            .allowsHitTesting(false)
                    }
                }
                .frame(width: headerActionWidth, height: headerActionHeight)
        }
        .accessibilityLabel(historyAccessibilityLabel)
    }

    private var moreMenu: some View {
        Menu {
            Button {
                open(.macs)
            } label: {
                Label("连接", systemImage: "desktopcomputer")
            }

            Button {
                open(.settings)
            } label: {
                Label("设置", systemImage: "gearshape")
            }

            Button {
                open(.about)
            } label: {
                Label("关于", systemImage: "info.circle")
            }

            Button {
                open(.debugFeatures)
            } label: {
                Label("调试功能", systemImage: "wrench.and.screwdriver")
            }
        } label: {
            Image(systemName: "ellipsis.circle")
                .font(.system(size: navigationBarIconSize))
                .frame(width: headerActionWidth, height: headerActionHeight)
        }
        .accessibilityLabel("更多")
    }

    private func open(_ route: Route) {
        prepareForChildNavigation()
        // 重复点击同一入口保持幂等，不叠加页面。
        guard navigationPath != [route] else {
            return
        }
        navigationPath = [route]
    }

    /// One short explanation under the capsule, which already shows the status with its mark. Why
    /// there is no connection is a plain line that belongs to the capsule, so the connection never
    /// takes a second box; a failed send is a result of its own and keeps the warning note. It is
    /// newer than the connection state, so it wins when both are present.
    @ViewBuilder
    private var connectionFailureNotice: some View {
        if let text = store.sendFailureMessage {
            StatusNote(text, level: .warning)
        } else if let text = connectionFailureNoticeText {
            Text(text)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 14)
                .padding(.top, -8)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// The failure message, unless it only repeats the header's status, followed by the suggestion.
    private var connectionFailureNoticeText: String? {
        guard let message = store.connectionFailureMessage?.localizedDiagnosticMessageText else { return nil }
        let suggestion = store.connectionRecoverySuggestion?.localizedDiagnosticMessageText
        let repeatsHeader = message == store.headerStatusText
        switch (repeatsHeader, suggestion) {
        case (true, let suggestion?): return suggestion
        case (false, let suggestion?): return "\(message) \(suggestion)"
        case (_, nil): return message
        }
    }

    private var editor: some View {
        ZStack(alignment: .bottom) {
            ZStack(alignment: .topLeading) {
                ComposerTextView(
                    text: $store.text,
                    isFocused: $isEditorFocused,
                    onDiagnostic: recordEditorDiagnostic
                )

                if store.text.isEmpty {
                    Text("输入或语音输入")
                        .font(.system(.body, design: .rounded))
                        .foregroundStyle(.tertiary)
                        .allowsHitTesting(false)
                }
            }
            .padding(.bottom, editorAccessoryReservedHeight)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .accessibilityLabel("输入或语音输入")
            .accessibilityValue(store.text)
            .accessibilityAction {
                focusEditor()
            }

            editorAccessoryBar
                .padding(.horizontal, 4)
                .padding(.bottom, 2)
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .contentShape(.rect)
        .onTapGesture {
            focusEditor()
        }
        .background {
            RoundedRectangle(cornerRadius: 30, style: .continuous)
                .fill(editorPanelFill)
        }
        .overlay {
            RoundedRectangle(cornerRadius: 30, style: .continuous)
                .strokeBorder(editorPanelStroke, lineWidth: 1)
        }
        .shadow(color: editorPanelShadow, radius: editorPanelShadowRadius, x: 0, y: editorPanelShadowYOffset)
    }

    private var editorPanelFill: Color {
        Color(uiColor: colorScheme == .dark ? .secondarySystemGroupedBackground : .systemBackground)
    }

    private var editorPanelStroke: Color {
        colorScheme == .dark ? Color.white.opacity(0.12) : Color.clear
    }

    private var editorPanelShadow: Color {
        colorScheme == .dark ? Color.black.opacity(0.28) : Color.black.opacity(0.08)
    }

    private var editorPanelShadowRadius: CGFloat {
        colorScheme == .dark ? 18 : 24
    }

    private var editorPanelShadowYOffset: CGFloat {
        colorScheme == .dark ? 10 : 14
    }

    private var editorAccessoryBar: some View {
        GlassEffectContainer(spacing: 10) {
            HStack(spacing: 10) {
                if store.canUndo || store.canRedo {
                    editorToolGroup {
                        editorToolButton(
                            systemName: "arrow.uturn.backward",
                            accessibilityLabel: "撤销文本编辑",
                            isEnabled: store.canUndo
                        ) {
                            store.undoTextChange(preservesActiveInputSession: true)
                        }

                        editorToolButton(
                            systemName: "arrow.uturn.forward",
                            accessibilityLabel: "重做文本编辑",
                            isEnabled: store.canRedo
                        ) {
                            store.redoTextChange(preservesActiveInputSession: true)
                        }
                    }
                }

                editorStandaloneToolButton(
                    systemName: "doc.on.doc",
                    accessibilityLabel: "复制文本",
                    isEnabled: store.hasEditorText
                ) {
                    store.copyText()
                }

                Spacer(minLength: 0)

                if let lengthText = store.textLengthIndicator.displayText {
                    let isOverLimit = store.textLengthIndicator.isOverLimit
                    Text(lengthText)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(isOverLimit ? StatusLevel.error.color : Color.secondary)
                        .accessibilityLabel(
                            isOverLimit
                                ? "已超过字数上限，\(lengthText)"
                                : "字数 \(lengthText)"
                        )
                }

                editorStandaloneToolButton(
                    systemName: "trash",
                    accessibilityLabel: "清空文本",
                    isEnabled: store.hasEditorText
                ) {
                    store.clearText(preservesActiveInputSession: true)
                }
            }
        }
        .frame(maxWidth: .infinity, minHeight: editorAccessoryHeight)
    }

    private func editorToolButton(
        systemName: String,
        accessibilityLabel: String,
        isEnabled: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            performEditorActionPreservingFocus(action)
        } label: {
            Image(systemName: systemName)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(isEnabled ? Color.primary : Color.secondary.opacity(0.42))
                .frame(width: editorToolButtonSize, height: editorToolButtonSize)
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .accessibilityLabel(accessibilityLabel)
    }

    private func editorStandaloneToolButton(
        systemName: String,
        accessibilityLabel: String,
        isEnabled: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            performEditorActionPreservingFocus(action)
        } label: {
            Image(systemName: systemName)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(isEnabled ? Color.primary : Color.secondary.opacity(0.42))
                .frame(width: editorAccessoryHeight, height: editorAccessoryHeight)
                .glassEffect(.regular.interactive(), in: .circle)
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1 : 0.48)
        .accessibilityLabel(accessibilityLabel)
    }

    private func editorToolGroup<Content: View>(
        @ViewBuilder content: () -> Content
    ) -> some View {
        HStack(spacing: 2) {
            content()
        }
        .padding(.horizontal, 8)
        .frame(minHeight: editorAccessoryHeight)
        .glassEffect(.regular.interactive(), in: .capsule)
    }

    private var footer: some View {
        GlassEffectContainer(spacing: 12) {
            // Draft sits on its own at the leading edge, apart from the send group (Return toggle + Send).
            HStack(spacing: 12) {
                Button {
                    performEditorActionPreservingFocus {
                        store.saveDraft(preservesActiveInputSession: true)
                    }
                } label: {
                    Image(systemName: "tray.and.arrow.down")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(store.canSaveDraft ? Color.primary : Color.secondary.opacity(0.45))
                        .frame(width: footerControlHeight, height: footerControlHeight)
                        .glassEffect(.regular.interactive(), in: .circle)
                }
                .buttonStyle(.plain)
                .disabled(!store.canSaveDraft)
                .accessibilityLabel("保存草稿")

                // Hides the keyboard, which also brings back the full header with the target capsule.
                if showsHideKeyboardButton && (isEditorFocused || isHeaderCollapsed) {
                    Button {
                        pendingEditorRefocus = false
                        isEditorFocused = false
                        restoreHeaderAfterEditing()
                    } label: {
                        Image(systemName: "keyboard.chevron.compact.down")
                            .font(.system(size: 15, weight: .semibold))
                            .frame(width: footerControlHeight, height: footerControlHeight)
                            .glassEffect(.regular.interactive(), in: .circle)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("收起键盘")
                }

                Spacer(minLength: 0)

                if showsKeepScreenOnToggle {
                    KeepScreenOnToggle(isOn: keepsScreenOn, size: footerControlHeight) {
                        keepsScreenOn.toggle()
                        showShortNotice(keepsScreenOn
                                        ? CarrierCopy.Sender.screenKeepOnEnabled
                                        : CarrierCopy.Sender.screenKeepOnDisabled)
                    }
                }

                SendButton(
                    title: store.sendButtonText,
                    isEnabled: store.canSend,
                    readiness: store.sendReadiness,
                    longPressSendsReturn: longPressSendsReturn,
                    returnGesture: sendWithReturnGesture,
                    height: footerControlHeight,
                    onSend: { pressesReturn in
                        performEditorActionPreservingFocus {
                            store.send(
                                preservesActiveInputSession: true,
                                postPasteAction: pressesReturn ? .pressReturn : nil
                            )
                        }
                    }
                )
            }
            .frame(maxWidth: .infinity)
        }
        .shortNotice(shortNotice)
    }

    private var footerControlHeight: CGFloat {
        46
    }

    private var pageTopPadding: CGFloat {
        4
    }

    private var historyAccessibilityLabel: String {
        if store.draftCount > 0 {
            return "历史和草稿，\(store.draftCount) 条草稿"
        }

        return "历史和草稿"
    }

    private func focusEditor() {
        collapseHeaderForEditing()
        isEditorFocused = true
    }

    private func recordEditorDiagnostic(
        _ name: String,
        visibleTextLength: Int,
        visibleTextLengthAfterSync: Int?,
        isFirstResponder: Bool,
        source: String
    ) {
        store.recordEditorDiagnosticMarker(
            name,
            modelTextLength: store.text.count,
            visibleTextLength: visibleTextLength,
            visibleTextLengthAfterSync: visibleTextLengthAfterSync,
            isFocused: isEditorFocused,
            isFirstResponder: isFirstResponder,
            source: source
        )
    }

    @MainActor
    private func requestInitialEditorFocusIfNeeded() async {
        guard launchesIntoInputMode, !hasRequestedInitialEditorFocus else {
            return
        }

        hasRequestedInitialEditorFocus = true
        await Task.yield()
        focusEditor()
    }

    private func performEditorActionPreservingFocus(_ action: () -> Void) {
        let previousGeneration = store.editorResetGeneration
        action()

        if store.editorResetGeneration != previousGeneration {
            restoreEditorFocusAfterRebuild()
        } else {
            focusEditor()
        }
    }

    private func restoreEditorFocusAfterRebuild() {
        guard !pendingEditorRefocus else {
            return
        }

        pendingEditorRefocus = true
        collapseHeaderForEditing()

        Task { @MainActor in
            await Task.yield()
            focusEditor()
            await Task.yield()
            pendingEditorRefocus = false
        }
    }

    private func prepareForChildNavigation() {
        guard isHeaderCollapsed || isEditorFocused || pendingEditorRefocus else {
            return
        }

        pendingEditorRefocus = false
        isEditorFocused = false
        restoreHeaderAfterEditing()
    }

    private func collapseHeaderForEditing() {
        guard !isHeaderCollapsed else {
            return
        }

        isHeaderCollapsed = true
    }

    private func restoreHeaderAfterEditing() {
        guard isHeaderCollapsed else {
            return
        }

        isHeaderCollapsed = false
    }

    private var headerLogoSize: CGFloat {
        48
    }

    /// Every bar button has the same width, so the gaps between glyphs are even; narrow enough
    /// that the group stays compact, while the system still pads each button's tap area.
    private var headerActionWidth: CGFloat {
        24
    }

    private var headerActionHeight: CGFloat {
        36
    }

    private var editorAccessoryHeight: CGFloat {
        40
    }

    private var editorToolButtonSize: CGFloat {
        34
    }

    private var editorAccessoryReservedHeight: CGFloat {
        48
    }

}

/// Sends on a tap. With "手势发送并回车" on, a deliberate gesture sends and then presses Return on
/// the Mac. Return is the weightier action (it can submit a chat or run a command), so it never
/// rides on a tap, and a gesture that falls short sends nothing at all.
/// Both gestures share one shape: a light accent fill grows inside the capsule, and once ready a
/// bubble above the button says that releasing sends with Return. The fill follows the action:
/// - Long press (`SendButtonPressTiming`): time held, past a short safety threshold. The fill
///   spreads out from where the finger pressed, like ink soaking in under it.
/// - Swipe down (`SendButtonSwipeDistance`): distance slid down, frame by frame with no easing.
///   The fill comes down from the top edge with the finger. Downward, so the finger never covers
///   the bubble.
/// The button never moves or changes size during a gesture, so nothing around it moves.
/// With the setting off this is a plain button.
/// Which receiver a send goes to, asked when several are connected (see SendTargetConfirmation).
/// A small card in the middle of the screen (not of the space above the keyboard), moved up only
/// when the keyboard would cover it; sized like a system popover. Only the device name is emphasized: on a line of its own, in bold. Its front app
/// follows below. The buttons are alike; their text decides.
///
/// The app and the reason a send would not land follow the receiver while the card is open: the
/// text goes to whatever is in front once it arrives.
///
/// Always in the view tree, showing nothing without a request. The transitions belong to the dimming
/// and the card, never to the whole: a scale around the whole hides the safe area from it while it
/// runs, so the card would sit in the wrong place and jump when it ends.
private struct SendTargetConfirmationOverlay: View {
    let request: TargetConfirmationRequest?
    let current: CarrierPeer?
    let target: DeliveryTarget?
    let wontLandReason: DeliveryTarget.State?
    let others: [CarrierPeer]
    let label: (CarrierPeer) -> String
    let onPick: (CarrierPeer, TargetConfirmationRequest) -> Void
    let onCancel: () -> Void

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                ZStack {
                    // Keeps this layer full size, so the dimming only fades.
                    Color.clear.allowsHitTesting(false)
                    if request != nil {
                        Color.black.opacity(0.25)
                            .onTapGesture(perform: onCancel)
                            .accessibilityHidden(true)
                            .transition(.opacity)
                    }
                }
                .ignoresSafeArea()

                ConfirmationCardPlacement(safeArea: proxy.safeAreaInsets) {
                    if let request {
                        // Wider than a system popover so long device names have room, with 24pt to each edge.
                        card(request, width: min(proxy.size.width - 48, 340))
                            .transition(.opacity.combined(with: .scale(scale: 0.96)))
                    }
                }
            }
        }
    }

    private func card(_ request: TargetConfirmationRequest, width: CGFloat) -> some View {
        // Text widths inside the card: its 20pt padding, and in a button also the button's 16pt.
        let titleWidth = width - 40
        let choiceWidth = titleWidth - 32
        return VStack(spacing: 16) {
            VStack(spacing: 10) {
                title(request, width: titleWidth)
                if let message = TargetConfirmationRequest.wontLandMessage(wontLandReason) {
                    Label(message, systemImage: SendReadiness.wontLandSymbol)
                        .font(.subheadline)
                        .foregroundStyle(SendReadiness.wontLand.color)
                }
            }
            VStack(spacing: 8) {
                if let current {
                    choice(
                        wontLandReason == nil ? CarrierCopy.Sender.sendConfirmTargetSend : CarrierCopy.Sender.sendConfirmTargetSendAnyway,
                        width: choiceWidth
                    ) { onPick(current, request) }
                }
                ForEach(others) { peer in
                    choice(CarrierCopy.Sender.sendConfirmTargetSwitch(device: label(peer)), width: choiceWidth) { onPick(peer, request) }
                }
                choice(CarrierCopy.Sender.sendConfirmTargetCancel, width: choiceWidth, action: onCancel)
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 22)
        .padding(.bottom, 20)
        .frame(width: width)
        .glassEffect(.regular, in: .rect(cornerRadius: 28))
        .accessibilityAddTraits(.isModal)
    }

    private func choice(_ text: String, width: CGFloat, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HeadAndTailText(text: text, font: .preferredFont(forTextStyle: .body), width: width)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .capsule)
    }

    /// The copy is one sentence with the device in it; the device goes on a line of its own, and
    /// so does what follows it (“并回车”).
    private func title(_ request: TargetConfirmationRequest, width: CGFloat) -> some View {
        let device = current.map(label) ?? ""
        let marker = "\u{0}"
        let parts = request.title(device: marker).components(separatedBy: marker)
        let lead = parts.first?.trimmingCharacters(in: .whitespaces) ?? ""
        let tail = parts.dropFirst().joined().trimmingCharacters(in: .whitespaces)
        return VStack(spacing: 6) {
            Text(lead)
            HeadAndTailText(text: device, font: Self.deviceFont, width: width)
                .lineSpacing(3)
            appLine
            if !tail.isEmpty {
                Text(tail)
            }
        }
        .font(.body)
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    /// The device's front app, or that it is locked unless the reason line already says so.
    @ViewBuilder
    private var appLine: some View {
        if target?.state == .locked {
            if wontLandReason != .locked {
                Label(CarrierCopy.Sender.targetLocked, systemImage: "lock.fill")
                    .foregroundStyle(.secondary)
            }
        } else if let app = target?.appName, !app.isEmpty {
            HStack(spacing: 6) {
                TargetAppBadge(name: app, size: 20)
                Text(app)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .foregroundStyle(.secondary)
        }
    }

    /// Title 3 in bold, as UIKit draws it, so it can be measured.
    private static var deviceFont: UIFont {
        .systemFont(ofSize: UIFont.preferredFont(forTextStyle: .title3).pointSize, weight: .bold)
    }
}

/// Puts the card in the middle of the screen, moved up only as far as needed to clear the keyboard.
/// A layout, so the card's height is known before it is first drawn.
private struct ConfirmationCardPlacement: Layout {
    let safeArea: EdgeInsets

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let screenMiddle = (bounds.height + safeArea.top + safeArea.bottom) / 2 - safeArea.top
        for subview in subviews {
            let lowestMiddle = bounds.height - subview.sizeThatFits(.unspecified).height / 2 - 12
            subview.place(
                at: CGPoint(x: bounds.midX, y: bounds.minY + min(screenMiddle, lowestMiddle)),
                anchor: .center,
                proposal: .unspecified
            )
        }
    }
}

/// Centered text of at most two lines. When it does not fit, line one keeps the start and line two
/// starts with "…" and keeps the end (CarrierDeviceIdentity.twoLineHeadAndTail), so both ends of a
/// device name stay readable. Measured with the font it is drawn in.
private struct HeadAndTailText: View {
    let text: String
    let font: UIFont
    let width: CGFloat
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        Text(Self.layout(text, font: font, width: width))
            .font(Font(font))
            .lineLimit(2)
            .truncationMode(.middle)
            .multilineTextAlignment(.center)
            .accessibilityLabel(text)
    }

    static func layout(_ text: String, font: UIFont, width: CGFloat) -> String {
        // A little slack, as SwiftUI and TextKit can round widths differently.
        let usable = max(width - 2, 1)
        return CarrierDeviceIdentity.twoLineHeadAndTail(
            text,
            fitsTwoLines: { lineCount($0, font: font, width: usable) <= 2 },
            fitsOneLine: { ($0 as NSString).size(withAttributes: [.font: font]).width <= usable }
        )
    }

    private static func lineCount(_ text: String, font: UIFont, width: CGFloat) -> Int {
        let storage = NSTextStorage(string: text, attributes: [.font: font])
        let container = NSTextContainer(size: CGSize(width: width, height: .greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        let manager = NSLayoutManager()
        manager.addTextContainer(container)
        storage.addLayoutManager(manager)
        manager.ensureLayout(for: container)
        var lines = 0
        var glyph = 0
        while glyph < manager.numberOfGlyphs {
            var range = NSRange()
            manager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: &range)
            glyph = NSMaxRange(range)
            lines += 1
        }
        return lines
    }
}

/// Whether the text would land, shown by the send button's icon when input sensing is on. Nil when
/// it is off.
enum SendReadiness: Equatable {
    case willLand
    case unsure
    case wontLand

    /// Also marks the reason line in the send confirmation.
    static let wontLandSymbol = "exclamationmark.circle.fill"

    var color: Color {
        switch self {
        case .willLand: StatusLevel.ok.color
        case .unsure: StatusLevel.warning.color
        case .wontLand: StatusLevel.error.color
        }
    }
}

/// The send button's icon, also shown in the settings legend. Each state has its own shape, not only
/// its own color: a green paper plane, a plain one with an orange dot, or a red "!" in its place.
/// Unsure is common and the send goes ahead, so it stays the lightest mark.
private struct SendReadinessIcon: View {
    let readiness: SendReadiness?

    private let dotSize: CGFloat = 7
    private let dotOffset = CGSize(width: -0.5, height: -1.5)

    var body: some View {
        Group {
            switch readiness {
            case .wontLand:
                Image(systemName: SendReadiness.wontLandSymbol)
                    .font(.system(size: 19))
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(.white, SendReadiness.wontLand.color)
                    .transition(.scale.combined(with: .opacity))
            case .unsure:
                plane
                    .mask {
                        Rectangle()
                            .overlay(alignment: .bottomTrailing) {
                                // A gap around the dot, so it doesn't touch the plane.
                                Circle()
                                    .frame(width: dotSize + 3, height: dotSize + 3)
                                    .offset(x: dotOffset.width + 1.5, y: dotOffset.height + 1.5)
                                    .blendMode(.destinationOut)
                            }
                            .compositingGroup()
                    }
                    .overlay(alignment: .bottomTrailing) {
                        Circle()
                            .fill(SendReadiness.unsure.color)
                            .frame(width: dotSize, height: dotSize)
                            .offset(dotOffset)
                    }
            case .willLand:
                plane.foregroundStyle(SendReadiness.willLand.color)
            case nil:
                plane
            }
        }
        .frame(width: 24, height: 24)
        .animation(.snappy(duration: 0.2), value: readiness)
    }

    private var plane: some View {
        Image(systemName: "paperplane.fill")
            .font(.system(size: 15, weight: .semibold))
            .frame(width: 24, height: 24)
    }
}

private struct SendButton: View {
    let title: String
    let isEnabled: Bool
    let readiness: SendReadiness?
    let longPressSendsReturn: Bool
    let returnGesture: SendWithReturnGesture
    let height: CGFloat
    let onSend: (_ pressesReturn: Bool) -> Void

    private enum PressPhase {
        case idle
        /// Finger down, still short or close enough that releasing sends without Return.
        case pressing
        /// Past the safety threshold: the fill runs and releasing cancels.
        case armed
        /// The fill completed and the bubble shows: releasing sends with Return.
        case returnReady
        /// The finger left the button; releasing does nothing.
        case abandoned
    }

    @State private var phase: PressPhase = .idle
    @State private var holdProgress: CGFloat = 0
    /// Where the finger went down, in the button's space: the centre of the long-press fill.
    @State private var pressPoint: CGPoint = .zero
    @State private var pressTask: Task<Void, Never>?
    @State private var armedFeedback = 0
    @State private var readyFeedback = 0
    @State private var leftReadyFeedback = 0
    @GestureState private var isTouching = false

    private let width: CGFloat = 116
    /// How far the finger may drift outside the button before a long press is abandoned.
    private let touchSlop: CGFloat = 24

    private var swipes: Bool { longPressSendsReturn && returnGesture == .swipeDown }

    var body: some View {
        let returnReady = phase == .returnReady
        HStack(spacing: 8) {
            SendReadinessIcon(readiness: readiness)
            Text(title)
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.86)
        }
        .foregroundStyle(isEnabled ? Color.primary : Color.secondary.opacity(0.45))
        .frame(width: width, height: height)
        // The fill is part of the button's own content, so it moves with the interactive glass
        // instead of drifting off its edge.
        .background(alignment: .topLeading) { fill }
        .clipShape(Capsule())
        .contentShape(Capsule())
        .glassEffect(.regular.interactive(), in: .capsule)
        .overlay(alignment: .topTrailing) {
            if returnReady {
                GlassEffectContainer {
                    ReleaseToSendWithReturnBubble()
                }
                .fixedSize()
                // Right-aligned with the button, its bottom clear of the button's top.
                .offset(y: -(ReleaseToSendWithReturnBubble.height + 14))
                .transition(.scale(scale: 0.8, anchor: .bottomTrailing).combined(with: .opacity))
                .allowsHitTesting(false)
            }
        }
        .animation(.snappy(duration: 0.2), value: phase)
        .gesture(pressGesture)
        .onChange(of: isTouching) { _, touching in
            guard !touching else { return }
            // The gesture ended or was cancelled; onEnded (if any) has already decided.
            Task { @MainActor in
                await Task.yield()
                if !isTouching && phase != .idle { reset() }
            }
        }
        .sensoryFeedback(.impact(weight: .light), trigger: armedFeedback)
        .sensoryFeedback(.impact(weight: .medium), trigger: readyFeedback)
        .sensoryFeedback(.impact(weight: .light, intensity: 0.6), trigger: leftReadyFeedback)
        .accessibilityElement()
        .accessibilityLabel(title)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction {
            if isEnabled { onSend(false) }
        }
        .accessibilityActions {
            if longPressSendsReturn {
                Button("发送并回车") {
                    if isEnabled { onSend(true) }
                }
            }
        }
    }

    @ViewBuilder
    private var fill: some View {
        let color = Color.accentColor.opacity(0.18)
        if swipes {
            Rectangle()
                .fill(color)
                .frame(width: width, height: height * holdProgress)
        } else {
            // Large enough at full progress to reach the corner farthest from the press.
            let reach = [CGPoint(x: 0, y: 0), CGPoint(x: width, y: 0), CGPoint(x: 0, y: height), CGPoint(x: width, y: height)]
                .map { hypot($0.x - pressPoint.x, $0.y - pressPoint.y) }
                .max() ?? width
            let diameter = 2 * reach * holdProgress
            Circle()
                .fill(color)
                .frame(width: diameter, height: diameter)
                .position(pressPoint)
                .frame(width: width, height: height, alignment: .topLeading)
        }
    }

    private var pressGesture: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .local)
            .updating($isTouching) { _, touching, _ in touching = true }
            .onChanged { value in
                if phase == .idle {
                    pressPoint = value.startLocation
                    beginPress()
                }
                if swipes {
                    trackSwipe(value)
                } else {
                    switch phase {
                    case .pressing, .armed, .returnReady:
                        if !isInsideLongPressBounds(value.location) { abandonPress() }
                    case .idle, .abandoned:
                        break
                    }
                }
            }
            .onEnded { value in
                // Lifting outside the button cancels, even without a move reported first.
                let inside = swipes ? isInsideSwipeColumn(value.location) : isInsideLongPressBounds(value.location)
                let endedPhase = inside ? phase : .abandoned
                reset()
                guard isEnabled else { return }
                switch endedPhase {
                case .pressing: onSend(false)
                case .returnReady: onSend(true)
                case .idle, .armed, .abandoned: break
                }
            }
    }

    private func isInsideLongPressBounds(_ location: CGPoint) -> Bool {
        CGRect(x: 0, y: 0, width: width, height: height)
            .insetBy(dx: -touchSlop, dy: -touchSlop)
            .contains(location)
    }

    /// Anywhere below the button, a little above it, and within a generous margin to either side.
    private func isInsideSwipeColumn(_ location: CGPoint) -> Bool {
        let side = CGFloat(SendButtonSwipeDistance.sideSlop)
        return location.x >= -side && location.x <= width + side
            && location.y >= -CGFloat(SendButtonSwipeDistance.upSlop)
    }

    private func trackSwipe(_ value: DragGesture.Value) {
        guard phase != .abandoned else { return }
        guard isInsideSwipeColumn(value.location) else {
            abandonPress()
            return
        }
        guard isEnabled else { return }
        let down = max(0, Double(value.translation.height))
        let moved = hypot(Double(value.translation.width), Double(value.translation.height))

        switch phase {
        case .pressing:
            // Any real move ends the tap; only a downward one can go on to Return.
            guard moved > SendButtonSwipeDistance.tapSlop else { return }
            phase = .armed
            armedFeedback += 1
        case .armed:
            if down >= SendButtonSwipeDistance.returnReady {
                phase = .returnReady
                readyFeedback += 1
            }
        case .returnReady:
            if down < SendButtonSwipeDistance.leaveReady {
                phase = .armed
                leftReadyFeedback += 1
            }
        case .idle, .abandoned:
            break
        }
        // The fill is the finger's distance on this frame, with no easing to lag behind it.
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            holdProgress = phase == .returnReady ? 1 : CGFloat(SendButtonSwipeDistance.progress(forDown: down))
        }
    }

    private func beginPress() {
        phase = .pressing
        pressTask?.cancel()
        // With the setting off, the swipe gesture, or nothing to send, there is no timer.
        guard longPressSendsReturn, !swipes, isEnabled else { return }
        pressTask = Task { @MainActor in
            try? await Task.sleep(for: SendButtonPressTiming.holdArmed)
            guard !Task.isCancelled, phase == .pressing else { return }
            phase = .armed
            armedFeedback += 1
            let fillDuration = SendButtonPressTiming.returnReady - SendButtonPressTiming.holdArmed
            holdProgress = 0
            withAnimation(.linear(duration: fillDuration.seconds)) { holdProgress = 1 }

            try? await Task.sleep(for: fillDuration)
            guard !Task.isCancelled, phase == .armed else { return }
            phase = .returnReady
            readyFeedback += 1
        }
    }

    private func abandonPress() {
        pressTask?.cancel()
        phase = .abandoned
        holdProgress = 0
    }

    private func reset() {
        pressTask?.cancel()
        pressTask = nil
        phase = .idle
        holdProgress = 0
    }
}

/// The target app's mark. Phones cannot read a Mac app's icon, so until the receiver sends one
/// this is the name's first character on a soft tile whose hue comes from the name, so the same
/// app always looks the same.
private struct TargetAppBadge: View {
    let name: String
    var size: CGFloat = 18

    private static let hues: [Double] = [0.58, 0.47, 0.36, 0.08, 0.95, 0.75, 0.66]

    private var hue: Double {
        let sum = name.unicodeScalars.reduce(0) { $0 + Int($1.value) }
        return Self.hues[sum % Self.hues.count]
    }

    var body: some View {
        Text(String(name.prefix(1)).uppercased())
            .font(.system(size: size * 0.6, weight: .bold))
            .foregroundStyle(.white)
            .minimumScaleFactor(0.6)
            .frame(width: size, height: size)
            .background(
                RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                    .fill(Color(hue: hue, saturation: 0.42, brightness: 0.78))
            )
            .accessibilityHidden(true)
    }
}

/// Keep-screen-on toggle beside Send. Off looks like the other footer buttons; on takes the
/// accent colour with a light accent fill, per docs/ui-guidelines.md.
private struct KeepScreenOnToggle: View {
    let isOn: Bool
    let size: CGFloat
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: isOn ? "sun.max.fill" : "sun.max")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(isOn ? Color(uiColor: .systemBlue) : Color.primary)
                .frame(width: size, height: size)
                .glassEffect(
                    isOn
                        ? .regular.tint(Color(uiColor: .systemBlue).opacity(0.18)).interactive()
                        : .regular.interactive(),
                    in: .circle
                )
        }
        .buttonStyle(.plain)
        .accessibilityLabel("屏幕常亮")
        .accessibilityValue(isOn ? "已开启" : "已关闭")
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// A short notice that floats above the footer for a moment: one line, or two when it names an app.
private struct ShortNotice: View {
    let text: String
    /// The part of `text` to stress (the receiving device): bold, in the ok level's soft green.
    var highlight: String?
    /// The app the text went to, on a line of its own under the device, as in the confirmation.
    var app: String?

    private var styledText: AttributedString {
        var styled = AttributedString(text)
        if let highlight, !highlight.isEmpty, let range = styled.range(of: highlight, options: .backwards) {
            styled[range].font = .subheadline.weight(.bold)
            styled[range].foregroundColor = StatusLevel.ok.color
        }
        return styled
    }

    var body: some View {
        VStack(spacing: 7) {
            Text(styledText)
                .truncationMode(.middle)
            if let app {
                HStack(spacing: 6) {
                    TargetAppBadge(name: app, size: 20)
                    Text(app)
                        .fontWeight(.bold)
                        .foregroundStyle(StatusLevel.ok.color)
                        .truncationMode(.tail)
                }
            }
        }
        .font(.subheadline.weight(.medium))
        .foregroundStyle(.primary)
        .lineLimit(1)
        .accessibilityElement(children: .combine)
        .padding(.horizontal, app == nil ? 16 : 24)
        .padding(.vertical, app == nil ? 0 : 13)
        .frame(minHeight: 36)
        // Half the one-line height would look tight around two lines.
        .glassEffect(.regular, in: .rect(cornerRadius: app == nil ? 18 : 24))
        .shadow(color: .black.opacity(0.12), radius: 10, y: 4)
    }
}

/// Shown above the send button once a long press is ready to send with Return.
private struct ReleaseToSendWithReturnBubble: View {
    static let height: CGFloat = 36

    var body: some View {
        // Liquid Glass like the footer buttons, in a container of its own: inside the footer's
        // GlassEffectContainer it would merge into the send button and vanish. Accent only on
        // the icon.
        HStack(spacing: 6) {
            Image(systemName: "return")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color.accentColor)
            Text("松开即发送并回车")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.primary)
        }
        .padding(.horizontal, 14)
        .frame(height: Self.height)
        .glassEffect(.regular, in: .capsule)
        .shadow(color: .black.opacity(0.12), radius: 10, y: 4)
        .accessibilityHidden(true)
    }
}

private extension Duration {
    var seconds: Double {
        Double(components.seconds) + Double(components.attoseconds) / 1e18
    }
}

private enum PlatformDownloadLinks {
    static let appStorePlaceholderURL = URL(string: "https://apps.apple.com/app/typecarrier")!
    static let latestGitHubReleaseURL = URL(string: "https://github.com/AK22AK/TypeCarrier/releases/latest")!
}

private struct TypeCarrierHeaderLogoMark: View {
    var body: some View {
        Image("TypeCarrierLogoMark")
            .resizable()
            .scaledToFit()
            .padding(5)
    }
}

/// Lays out the target capsule: the device on the leading edge, the app on the trailing edge.
/// Whichever name is short keeps its full width and the other takes the rest; when both are long
/// the device gets 55% and the app 45%, so neither collapses to a stub.
private struct TargetSplitLayout: Layout {
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let height = subviews.map { $0.sizeThatFits(.unspecified).height }.max() ?? 0
        if let width = proposal.width { return CGSize(width: width, height: height) }
        let ideal = subviews.map { $0.sizeThatFits(.unspecified).width }.reduce(0, +)
        return CGSize(width: ideal + spacing * CGFloat(max(subviews.count - 1, 0)), height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let device = subviews.first else { return }
        guard subviews.count > 1 else {
            device.place(at: CGPoint(x: bounds.minX, y: bounds.midY), anchor: .leading,
                         proposal: ProposedViewSize(width: bounds.width, height: bounds.height))
            return
        }
        let app = subviews[1]
        let available = max(bounds.width - spacing, 0)
        let deviceIdeal = device.sizeThatFits(.unspecified).width
        let appIdeal = app.sizeThatFits(.unspecified).width
        let deviceShare = available * 0.55

        let deviceWidth: CGFloat
        let appWidth: CGFloat
        if deviceIdeal + appIdeal <= available {
            (deviceWidth, appWidth) = (deviceIdeal, appIdeal)
        } else if deviceIdeal <= deviceShare {
            (deviceWidth, appWidth) = (deviceIdeal, available - deviceIdeal)
        } else if appIdeal <= available - deviceShare {
            (deviceWidth, appWidth) = (available - appIdeal, appIdeal)
        } else {
            (deviceWidth, appWidth) = (deviceShare, available - deviceShare)
        }

        device.place(at: CGPoint(x: bounds.minX, y: bounds.midY), anchor: .leading,
                     proposal: ProposedViewSize(width: deviceWidth, height: bounds.height))
        app.place(at: CGPoint(x: bounds.maxX, y: bounds.midY), anchor: .trailing,
                  proposal: ProposedViewSize(width: appWidth, height: bounds.height))
    }
}

private extension View {
    /// Shows the notice just above this view, the buttons at the bottom of a page.
    func shortNotice(_ notice: ComposerStore.OperationNotice?) -> some View {
        overlay(alignment: .top) {
            // A line at the top edge that the notice grows up from, however many lines it has,
            // 14pt above the buttons.
            ZStack {
                if let notice {
                    // A container of its own, or it would merge into the footer's glass.
                    GlassEffectContainer {
                        ShortNotice(text: notice.text, highlight: notice.highlight, app: notice.app)
                    }
                    // Hugs the text, but a long device name truncates within the footer's width.
                    .fixedSize(horizontal: false, vertical: true)
                    .transition(.opacity.combined(with: .scale(scale: 0.9, anchor: .bottom)))
                }
            }
            .frame(height: 0, alignment: .bottom)
            .offset(y: -14)
            .allowsHitTesting(false)
        }
    }

    /// A bubble below the control with its arrow pointing at it, kept a bubble on iPhone too.
    func targetPopover<Content: View>(isPresented: Binding<Bool>, @ViewBuilder content: @escaping () -> Content) -> some View {
        popover(isPresented: isPresented, attachmentAnchor: .rect(.bounds), arrowEdge: .top) {
            content()
                .presentationCompactAdaptation(.popover)
        }
    }

    /// Cuts a rounded hole where a corner badge sits, plus a thin gap, so the icon under the
    /// badge neither shows through nor touches it.
    func badgeCutout(alignment: Alignment, size: CGSize, offset: CGSize) -> some View {
        mask {
            Rectangle()
                .overlay(alignment: alignment) {
                    // A 1pt gap all round, like the history badge; the corner follows the badge's.
                    RoundedRectangle(cornerRadius: size.height * 0.28 + 1, style: .continuous)
                        .frame(width: size.width + 2, height: size.height + 2)
                        .offset(offset)
                        .blendMode(.destinationOut)
                }
                .compositingGroup()
        }
    }
}

/// Marks an unpaired computer the person has not been told about yet. Soft blue, not a red badge:
/// nothing is wrong and nothing has to be done.
private struct NewReceiverDot: View {
    static let size: CGFloat = 8

    var body: some View {
        Circle()
            .fill(StatusLevel.softBlue)
            .frame(width: Self.size, height: Self.size)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// The same news with room for words beside it; the size of the status mark it sits under.
private struct NewReceiverMark: View {
    var body: some View {
        Image(systemName: "plus.circle.fill")
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(StatusLevel.softBlue)
            .frame(width: 16)
            .accessibilityHidden(true)
    }
}

private extension View {
    /// The dot on an icon's top-trailing corner, with the same 1pt gap cut out as other badges.
    func newReceiverDot(isShown: Bool) -> some View {
        mask {
            Rectangle()
                .padding(-12)
                .overlay(alignment: .topTrailing) {
                    if isShown {
                        Circle()
                            .frame(width: NewReceiverDot.size + 2, height: NewReceiverDot.size + 2)
                            // Centered on the dot below, which is 2pt smaller.
                            .offset(x: 5, y: -4)
                            .blendMode(.destinationOut)
                    }
                }
                .compositingGroup()
        }
        .overlay(alignment: .topTrailing) {
            if isShown { NewReceiverDot().offset(x: 4, y: -3) }
        }
    }
}

/// Glyph size of icon buttons at the trailing end of every navigation bar, so the bars match
/// from page to page. Tap areas keep their own size.
private let navigationBarIconSize: CGFloat = 19

private struct DraftCountBadge: View {
    let count: Int

    var body: some View {
        Text(count > 99 ? "99+" : "\(count)")
            .font(.system(size: 11, weight: .semibold))
            .monospacedDigit()
            .foregroundStyle(.white)
            .lineLimit(1)
            .padding(.horizontal, 4)
            .frame(minWidth: 16, minHeight: 16)
            // 工具栏玻璃会把角标往白色提亮约三成：底色先取接近纯红，提亮后落在系统红附近，白字才清楚。
            .background(Color(red: 1, green: 0.02, blue: 0), in: .capsule)
            .compositingGroup()
            .accessibilityHidden(true)
    }
}

struct ConnectionStatusIndicator: View {
    let status: ComposerStore.ConnectionStatus
    @State private var isBreathing = false

    var body: some View {
        ZStack {
            switch status {
            case .searching:
                Circle()
                    .stroke(StatusLevel.inProgress.color.opacity(isBreathing ? 0.18 : 0.45), lineWidth: 1.6)
                    .frame(width: isBreathing ? 16 : 9, height: isBreathing ? 16 : 9)
                Circle()
                    .fill(StatusLevel.inProgress.color.opacity(0.8))
                    .frame(width: 5, height: 5)
            case .connecting:
                Circle()
                    .fill(StatusLevel.inProgress.color.opacity(isBreathing ? 0.18 : 0.4))
                    .frame(width: isBreathing ? 16 : 10, height: isBreathing ? 16 : 10)
                Circle()
                    .fill(StatusLevel.inProgress.color)
                    .frame(width: 7, height: 7)
            case .connected:
                StatusMark(.ok)
            case .idle:
                Circle()
                    .fill(Color.secondary)
                    .frame(width: 7, height: 7)
            case .notFound:
                StatusMark(.warning)
            }
        }
        .frame(width: 16, height: 16)
        .accessibilityHidden(true)
        .animation(statusAnimation, value: isBreathing)
        .onAppear {
            isBreathing = status.isBreathing
        }
    }

    private var statusAnimation: Animation? {
        guard status.isBreathing else {
            return nil
        }

        return .easeInOut(duration: status == .searching ? 1.35 : 0.95)
            .repeatForever(autoreverses: true)
    }
}

private extension ComposerStore.ConnectionStatus {
    var isBreathing: Bool {
        self == .searching || self == .connecting
    }
}

private struct AboutView: View {
    var body: some View {
        List {
            Section {
                AboutInfoRow(title: "应用", value: "TypeCarrier")
                AboutInfoRow(title: "版本", value: appVersionText)
            }

            Section {
                Link(destination: PlatformDownloadLinks.appStorePlaceholderURL) {
                    PlatformDownloadRow(
                        title: "iOS",
                        detail: "前往 App Store 下载",
                        systemImage: "iphone"
                    )
                }

                Link(destination: PlatformDownloadLinks.latestGitHubReleaseURL) {
                    PlatformDownloadRow(
                        title: "Android",
                        detail: "在 GitHub 最新 Release 下载 APK 侧载包",
                        systemImage: "app"
                    )
                }

                Link(destination: PlatformDownloadLinks.latestGitHubReleaseURL) {
                    PlatformDownloadRow(
                        title: "macOS",
                        detail: "在 GitHub 最新 Release 下载 Mac 侧载包",
                        systemImage: "laptopcomputer"
                    )
                }
            } header: {
                Text("更多平台")
            } footer: {
                Text("iOS App Store 页面尚未上架，当前链接是占位位置；Android 和 macOS 目前通过 GitHub 最新 Release 提供侧载包。")
            }
        }
        .softTopScrollEdge()
        .navigationTitle("关于")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var appVersionText: String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String

        switch (version, build) {
        case let (version?, build?) where !version.isEmpty && !build.isEmpty:
            return "\(version) (\(build))"
        case let (version?, _) where !version.isEmpty:
            return version
        default:
            return "未知"
        }
    }
}

private struct AboutInfoRow: View {
    let title: String
    let value: String

    var body: some View {
        HStack {
            Text(title)
            Spacer(minLength: 16)
            Text(value)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.trailing)
        }
    }
}

private struct PlatformDownloadRow: View {
    let title: String
    let detail: String
    let systemImage: String

    var body: some View {
        Label {
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        } icon: {
            Image(systemName: systemImage)
        }
    }
}

private struct ComposerSettingsView: View {
    @ObservedObject var store: ComposerStore
    @AppStorage(ComposerPreferenceKeys.launchesIntoInputMode) private var launchesIntoInputMode = false
    @AppStorage(ComposerPreferenceKeys.longPressSendsReturn) private var longPressSendsReturn = false
    @AppStorage(ComposerPreferenceKeys.sendWithReturnGesture) private var sendWithReturnGesture = SendWithReturnGesture.longPress
    @AppStorage(ComposerPreferenceKeys.showsKeepScreenOnToggle) private var showsKeepScreenOnToggle = false
    @AppStorage(ComposerPreferenceKeys.showsHideKeyboardButton) private var showsHideKeyboardButton = false
    @AppStorage(ComposerPreferenceKeys.targetWhileTyping) private var targetWhileTyping = TargetWhileTyping.button
    @AppStorage(ComposerPreferenceKeys.appearance) private var appearance = AppAppearance.system

    var body: some View {
        List {
            Section {
                Picker("外观", selection: $appearance) {
                    ForEach(AppAppearance.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .accessibilityIdentifier("appearance")
            }

            Section {
                Toggle("启动时进入输入状态", isOn: $launchesIntoInputMode)
            } footer: {
                Text("打开应用后自动聚焦输入框，并按键盘将要出现的状态显示主界面。")
            }

            Section {
                Picker("输入时的发送目标", selection: $targetWhileTyping) {
                    Text("收成按钮").tag(TargetWhileTyping.button)
                    Text("整条").tag(TargetWhileTyping.bar)
                }
            } footer: {
                Text("键盘弹出时发送目标放在哪里：收成右上角的按钮；或在输入框上方保留整条，输入框会矮一些。")
            }

            Section {
                Toggle("显示收起键盘按钮", isOn: $showsHideKeyboardButton)
            } footer: {
                Text("键盘弹出时在保存草稿旁显示按钮，点一下收起键盘。")
            }

            Section {
                Picker("保留方式", selection: Binding(
                    get: { if case .count = store.historyRetention { true } else { false } },
                    set: { store.setHistoryRetention($0 ? .count(.twoHundred) : .age(.month)) }
                )) {
                    Text("按条数").tag(true)
                    Text("按时间").tag(false)
                }

                switch store.historyRetention {
                case .count(let selected):
                    Picker("保留条数", selection: Binding(
                        get: { selected },
                        set: { store.setHistoryRetention(.count($0)) }
                    )) {
                        ForEach(SendHistoryRetention.Count.allCases, id: \.self) { count in
                            Text("\(count.rawValue) 条").tag(count)
                        }
                    }
                case .age(let selected):
                    Picker("保留时间", selection: Binding(
                        get: { selected },
                        set: { store.setHistoryRetention(.age($0)) }
                    )) {
                        Text("一周").tag(SendHistoryRetention.Age.week)
                        Text("一个月").tag(SendHistoryRetention.Age.month)
                        Text("半年").tag(SendHistoryRetention.Age.halfYear)
                        Text("一年").tag(SendHistoryRetention.Age.year)
                    }
                }
                if let message = store.historyRetentionErrorMessage {
                    Text(message).foregroundStyle(StatusLevel.error.color)
                }
            } header: {
                Text("发送历史")
            } footer: {
                Text("设置变更后立即清理。按时间以首次发送日期计算，不限制条数。草稿单独保存，最多新增到 99 条，不会自动清理。")
            }

            Section {
                Toggle("手势发送并回车", isOn: $longPressSendsReturn)
                if longPressSendsReturn {
                    HStack {
                        Text("手势")
                        Spacer()
                        Picker("手势", selection: $sendWithReturnGesture) {
                            Text("长按").tag(SendWithReturnGesture.longPress)
                            Text("下滑").tag(SendWithReturnGesture.swipeDown)
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .fixedSize()
                    }
                }
            } footer: {
                Text(sendWithReturnFooter)
            }

            Section {
                Toggle("显示屏幕常亮开关", isOn: $showsKeepScreenOnToggle)
            } footer: {
                Text("在发送按钮旁显示开关，开启后停留在应用内时屏幕不会熄灭。")
            }

            Section {
                Toggle("输入状态感知", isOn: Binding(
                    get: { store.inputSensingEnabled },
                    set: { store.setInputSensingEnabled($0) }
                ))
                InputSensingLegendRow(readiness: .willLand, text: "光标在输入框")
                InputSensingLegendRow(readiness: .unsure, text: "无法判断，照常发送")
                InputSensingLegendRow(readiness: .wontLand, text: "粘贴不进去，发送前先确认")
            } header: {
                Text("实验功能")
            } footer: {
                Text("在发送按钮上标出 Mac 的光标能否接收文字。要判断 Chrome、ChatGPT 等应用，可在 Mac 的设置里打开「增强检测」。")
            }
        }
        .softTopScrollEdge()
        .navigationTitle("设置")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// One line of the input sensing legend: the mark as the send button shows it, and what it means.
private struct InputSensingLegendRow: View {
    let readiness: SendReadiness
    let text: String

    var body: some View {
        Label {
            Text(text).foregroundStyle(.secondary)
        } icon: {
            SendReadinessIcon(readiness: readiness).foregroundStyle(.primary)
        }
        .accessibilityElement(children: .combine)
    }
}

private extension ComposerSettingsView {
    var sendWithReturnFooter: String {
        guard longPressSendsReturn else {
            return "打开后，长按或下滑发送按钮到出现提示再松开，文本粘贴到 Mac 后会再按一次回车。"
        }
        switch sendWithReturnGesture {
        case .longPress: return "长按发送按钮到出现提示再松开，文本粘贴到 Mac 后会再按一次回车。"
        case .swipeDown: return "按住发送按钮向下滑到出现提示再松开，文本粘贴到 Mac 后会再按一次回车。"
        }
    }
}

private struct DebugFeaturesView: View {
    @ObservedObject var store: ComposerStore

    var body: some View {
        List {
            Section {
                NavigationLink {
                    DebugDiagnosticsView(store: store)
                } label: {
                    Label {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("调试日志")
                            Text("查看连接、输入框等调试事件并导出日志")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    } icon: {
                        Image(systemName: "info.circle")
                    }
                }
            }
        }
        .softTopScrollEdge()
        .navigationTitle("调试功能")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct DebugDiagnosticsView: View {
    @ObservedObject var store: ComposerStore
    @State private var diagnosticExportShareItem: DiagnosticExportShareItem?
    @State private var diagnosticExportErrorMessage: String?

    var body: some View {
        List {
            Section("连接自检") {
                ForEach(ConnectionSelfCheck.findings(diagnostics: store.diagnostics)) { finding in
                    SelfCheckFindingRow(finding: finding)
                }
            }

            Section("会话") {
                diagnosticRow("角色", store.diagnostics.role.localizedRoleText)
                diagnosticRow("本机设备", store.diagnostics.localPeerName)
                diagnosticRow("服务", store.diagnostics.serviceType)
                diagnosticRow("状态", store.diagnostics.connectionState.localizedDisplayText)
                diagnosticRow("已发现设备", store.diagnostics.discoveredPeers.localizedPeerListText)
                diagnosticRow("已邀请设备", store.diagnostics.invitedPeers.localizedPeerListText)
                diagnosticRow("已连接设备", store.diagnostics.connectedPeers.localizedPeerListText)

                if let error = store.diagnostics.lastErrorMessage {
                    diagnosticRow("最近错误", error.localizedDiagnosticMessageText)
                }

                if let logURL = store.debugDiagnosticLogFileURL {
                    diagnosticRow("日志文件", logURL.lastPathComponent)
                }
            }

            Section("最近调试事件") {
                ForEach(Array(store.diagnostics.events.suffix(20).reversed())) { event in
                    DiagnosticEventRow(event: event)
                }
            }
        }
        .softTopScrollEdge()
        .navigationTitle("调试日志")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if store.debugDiagnosticLogFileURL != nil {
                    Button {
                        exportLog()
                    } label: {
                        Label("导出日志", systemImage: "square.and.arrow.up")
                            .font(.system(size: navigationBarIconSize, weight: .medium))
                    }
                }
            }
        }
        .sheet(item: $diagnosticExportShareItem) { shareItem in
            ActivityView(activityItems: [shareItem.url])
        }
        .alert(
            "导出失败",
            isPresented: Binding(
                get: { diagnosticExportErrorMessage != nil },
                set: { isPresented in
                    if !isPresented {
                        diagnosticExportErrorMessage = nil
                    }
                }
            )
        ) {
            Button("好", role: .cancel) {}
        } message: {
            Text(diagnosticExportErrorMessage ?? "")
        }
    }

    private func diagnosticRow(_ title: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .foregroundStyle(.secondary)
            Spacer(minLength: 16)
            Text(value)
                .multilineTextAlignment(.trailing)
                .textSelection(.enabled)
        }
    }

    private func exportLog() {
        do {
            let exportURL = try store.makeDebugDiagnosticExportURL()
            diagnosticExportShareItem = DiagnosticExportShareItem(url: exportURL)
        } catch {
            diagnosticExportErrorMessage = error.localizedDescription
        }
    }
}

private struct DiagnosticExportShareItem: Identifiable {
    let id = UUID()
    let url: URL
}

private struct ActivityView: UIViewControllerRepresentable {
    let activityItems: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: activityItems, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

private struct SelfCheckFindingRow: View {
    let finding: SelfCheckFinding

    var body: some View {
        Label {
            VStack(alignment: .leading, spacing: 3) {
                Text(finding.title.localizedDiagnosticMessageText)
                    .font(.body.weight(.semibold))
                Text(finding.detail.localizedDiagnosticMessageText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if let actionTitle = finding.actionTitle {
                    Text(actionTitle.localizedDiagnosticMessageText)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                }
            }
        } icon: {
            Image(systemName: finding.systemImageName)
                .foregroundStyle(finding.tint)
        }
    }
}

private struct DiagnosticEventRow: View {
    let event: CarrierDiagnosticEvent

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(event.name)
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Text(event.timestamp, style: .time)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Text(event.message.localizedDiagnosticMessageText)
                .font(.caption)
                .foregroundStyle(.secondary)

            if let peerName = event.peerName {
                Text(peerName)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .textSelection(.enabled)
            }
        }
    }
}

private extension SelfCheckFinding {
    var systemImageName: String { severity.symbolName }
    var tint: Color { severity.statusLevel.color }
}

/// Drafts on top, then what was sent, by day.
private struct CarrierHistoryView: View {
    private enum Part: CaseIterable {
        case drafts, history

        var title: String { self == .drafts ? "草稿" : "历史" }
    }

    /// Drafts shown until the rest is asked for, so that many of them do not push the history down.
    private static let foldedDraftCount = 3
    /// The system's top bar without a large title, and the buttons at its top.
    private static let barHeight: CGFloat = 54
    private static let barButtonHeight: CGFloat = 44

    @ObservedObject var store: ComposerStore
    let notice: ComposerStore.OperationNotice?
    let onEdit: (CarrierRecord) -> Void
    @State private var showsAllDrafts = false
    /// Searches drafts and history together; gone once this page is left.
    @State private var searchText = ""
    @State private var isSearchOpen = false
    @State private var openedSearchWithSmallTitle = false
    /// What the clear confirmation is about; kept while its alert fades out.
    @State private var partToClear = Part.history
    @State private var showsClearConfirmation = false
    /// The bottom of the top bar on screen, where records slide under it.
    @State private var topBarBottom: CGFloat = 0
    /// Whether the first section header has slid under the top bar.
    @State private var isScrolled = false
    /// The section at the bottom of the top bar.
    @State private var topSection: String?
    /// Results start at the top; closing search goes back to where the list was.
    @State private var position = ListPosition()

    var body: some View {
        let search = RecordSearch(searchText)
        let results = search.isActive ? results(of: search) : []
        let title = search.isActive ? CarrierCopy.Shared.historySearchResultsTitle : "历史"
        let subtitle = search.isActive ? resultsSubtitle(results) : listSubtitle
        // One list for both, because the large title can only follow one.
        List {
            if search.isActive { searchResults(results, search) } else { allRecords }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .softTopScrollEdge()
        .scrollDismissesKeyboard(.immediately)
        .listPosition(position)
        .onScrollGeometryChange(for: Bool.self) { geometry in
            geometry.contentOffset.y + geometry.contentInsets.top > 30
        } action: { _, isScrolled in
            self.isScrolled = isScrolled
        }
        .onScrollPhaseChange { _, phase in
            if phase == .idle, search.isActive, !openedSearchWithSmallTitle { position.settleLargeTitle() }
        }
        .onChange(of: isSearchOpen) { _, isOpen in
            if isOpen { openedSearchWithSmallTitle = position.isTitleCollapsed }
        }
        .onChange(of: search.isActive) { _, isActive in
            if isActive { position.scrollToTop() } else { position.restore() }
        }
        .overlay {
            if !search.isActive, Part.allCases.allSatisfy({ records(for: $0).isEmpty }) {
                ContentUnavailableView("暂无记录", systemImage: "clock.arrow.circlepath")
            }
        }
        .overlay(alignment: .top) {
            // Search opened with the large title: the system lets it scroll away and hides anything else
            // in the middle of the bar, so the small title is drawn here, where the bar would have it.
            let isShown = search.isActive && !openedSearchWithSmallTitle && isScrolled
            smallTitle(title, subtitle: subtitle)
                .frame(height: Self.barButtonHeight)
                .offset(y: -Self.barHeight)
                .opacity(isShown ? 1 : 0)
                .animation(.easeOut(duration: 0.2), value: isShown)
                .accessibilityHidden(!isShown)
                .allowsHitTesting(false)
        }
        .overlay(alignment: .bottom) {
            // The bottom bar with the search button is right below.
            Color.clear.frame(height: 0).shortNotice(notice)
        }
        .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: { topBarBottom = $0 }
        .background(Color(uiColor: .systemGroupedBackground))
        .navigationTitle(title)
        .navigationSubtitle(subtitle)
        // While the search field is open, the system keeps the title large or small, as it was.
        .navigationBarTitleDisplayMode(search.isActive && openedSearchWithSmallTitle ? .inline : .large)
        .expandsLargeTitleOnPush()
        .searchable(text: searchTextSavingPosition, isPresented: $isSearchOpen, prompt: CarrierCopy.Shared.historySearchPrompt)
        .searchToolbarBehavior(.minimize)
        // Keep the top bar in place, so the list does not move when search opens or closes.
        .searchPresentationToolbarBehavior(.avoidHidingContent)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                clearMenu(isSearching: search.isActive)
            }
            ToolbarSpacer(.flexible, placement: .bottomBar)
            DefaultToolbarItem(kind: .search, placement: .bottomBar)
        }
        .alert(partToClear == .drafts ? "清空草稿箱？" : "清空历史记录？", isPresented: $showsClearConfirmation) {
            Button("取消", role: .cancel) {}
            Button("清空", role: .destructive) {
                switch partToClear {
                case .drafts: store.deleteAllDrafts()
                case .history: store.deleteAllOutgoingHistory()
                }
            }
        } message: {
            Text("这会删除 \(records(for: partToClear).count) 条\(partToClear == .drafts ? "草稿" : "历史记录")，无法撤销。")
        }
    }

    private var searchTextSavingPosition: Binding<String> {
        Binding { searchText } set: { text in
            if !RecordSearch(searchText).isActive, RecordSearch(text).isActive { position.save() }
            searchText = text
        }
    }

    /// The counts, or the section being read once its header is out of sight.
    private var listSubtitle: String {
        if isScrolled, let topSectionSubtitle { return topSectionSubtitle }
        return countsText(Part.allCases.map { ($0, records(for: $0)) })
    }

    /// The same for the matches.
    private func resultsSubtitle(_ results: [(part: Part, records: [CarrierRecord])]) -> String {
        if isScrolled, let top = results.first(where: { $0.part.title == topSection }) {
            return "\(top.part.title) \(top.records.count) 条"
        }
        return countsText(results)
    }

    private func countsText(_ parts: [(part: Part, records: [CarrierRecord])]) -> String {
        parts.filter { !$0.records.isEmpty }.map { "\($0.records.count) 条\($0.part.title)" }.joined(separator: "和 ")
    }

    /// Looks like the system's small title and subtitle.
    private func smallTitle(_ title: String, subtitle: String) -> some View {
        VStack(spacing: 0) {
            Text(title).font(.headline)
            if !subtitle.isEmpty {
                Text(subtitle).font(.caption).foregroundStyle(.secondary)
            }
        }
        .lineLimit(1)
        // Clear of the buttons on both sides.
        .padding(.horizontal, 72)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    /// How much of the history the section holds; all drafts are in one, so there the total says nothing more.
    private var topSectionSubtitle: String? {
        guard let topSection else { return nil }
        if topSection == Part.drafts.title {
            return store.drafts.isEmpty ? nil : "\(topSection) \(store.drafts.count) 条"
        }
        let history = store.outgoingHistory
        guard let group = RecordTimeGroup.group(history).first(where: { $0.title == topSection }) else { return nil }
        return "\(topSection) \(group.records.count) 条/共 \(history.count) 条"
    }

    private func records(for part: Part) -> [CarrierRecord] {
        part == .drafts ? store.drafts : store.outgoingHistory
    }

    @ViewBuilder
    private var allRecords: some View {
        let drafts = store.drafts
        if !drafts.isEmpty {
            let isFolded = !showsAllDrafts && drafts.count > Self.foldedDraftCount
            Section {
                rows(isFolded ? Array(drafts.prefix(Self.foldedDraftCount)) : drafts, in: Part.drafts.title)
                if isFolded {
                    Button("显示全部 \(drafts.count) 条草稿") {
                        withAnimation { showsAllDrafts = true }
                    }
                    .onGeometryChange(for: Bool.self, of: isAtTopBar) { if $0 { topSection = Part.drafts.title } }
                }
            } header: {
                header(Part.drafts.title)
            }
        }
        ForEach(RecordTimeGroup.group(store.outgoingHistory)) { group in
            Section {
                rows(group.records, in: group.title)
            } header: {
                header(group.title)
            }
        }
    }

    private func header(_ title: String) -> some View {
        Text(title)
            .onGeometryChange(for: Bool.self, of: isAtTopBar) { if $0 { topSection = title } }
    }

    /// Asked of every row rather than only the headers, which a fast scroll can skip.
    private var isAtTopBar: @Sendable (GeometryProxy) -> Bool {
        { [topBarBottom] geometry in
            let frame = geometry.frame(in: .global)
            return frame.minY <= topBarBottom && frame.maxY > topBarBottom
        }
    }

    /// Both parts at once: people often do not remember whether a text was sent.
    private func results(of search: RecordSearch) -> [(part: Part, records: [CarrierRecord])] {
        Part.allCases.map { ($0, search.filter(records(for: $0))) }.filter { !$0.1.isEmpty }
    }

    @ViewBuilder
    private func searchResults(_ results: [(part: Part, records: [CarrierRecord])], _ search: RecordSearch) -> some View {
        if results.isEmpty {
            ContentUnavailableView(CarrierCopy.Shared.historySearchNoResults, systemImage: "magnifyingglass")
                .listRowBackground(Color.clear)
        } else {
            ForEach(results, id: \.part) { part, records in
                Section {
                    rows(records, in: part.title, search: search)
                } header: {
                    header(part.title)
                }
            }
        }
    }

    private func rows(_ records: [CarrierRecord], in section: String, search: RecordSearch = RecordSearch("")) -> some View {
        ForEach(records) { record in
            NavigationLink(value: Route.record(record)) {
                CarrierRecordRow(record: record, search: search)
                    .onGeometryChange(for: Bool.self, of: isAtTopBar) { if $0 { topSection = section } }
            }
            .swipeActions(edge: .trailing) {
                Button("删除", systemImage: "trash", role: .destructive) { store.delete(record) }
                Button(record.editTitle, systemImage: "square.and.pencil") { onEdit(record) }
                    .tint(.accentColor)
            }
        }
    }

    private func clearMenu(isSearching: Bool) -> some View {
        Menu {
            ForEach(Part.allCases, id: \.self) { part in
                Button(role: .destructive) {
                    partToClear = part
                    showsClearConfirmation = true
                } label: {
                    Label("清空\(part.title)", systemImage: "trash")
                }
                // Clearing takes everything, not the matches.
                .disabled(records(for: part).isEmpty || isSearching)
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: navigationBarIconSize, weight: .bold))
                .foregroundStyle(.primary)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("历史操作")
    }
}

private struct CarrierRecordRow: View {
    let record: CarrierRecord
    let search: RecordSearch

    var body: some View {
        rowContent
            .padding(.vertical, 4)
    }

    @ViewBuilder
    private var rowContent: some View {
        switch record.kind {
        case .draft:
            draftContent
        default:
            historyContent
        }
    }

    private var draftContent: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(rowText)
                .font(.body)
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)

            Text(timeText)
                .font(.caption)
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
    }

    private var historyContent: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(rowText)
                .font(.body)
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)

            historyMetadataRow
        }
    }

    /// The time, and on the trailing side a status tag unless the record was delivered.
    private var historyMetadataRow: some View {
        HStack(spacing: 7) {
            // Same marks as the header: only a record that is not delivered gets one, and the
            // detail page says what happened. The trailing side stays for the chevron.
            if let level = record.status.senderMarkLevel {
                StatusMark(level, size: 12)
                    .accessibilityLabel(record.status.senderLabel)
            }

            Text(timeText)
                .font(.caption)
                .monospacedDigit()
                .foregroundStyle(.secondary)

            Spacer(minLength: 0)
        }
    }

    /// While searching, the matches are highlighted and the row starts near the first one.
    private var rowText: AttributedString {
        guard search.isActive else { return AttributedString(record.text) }
        return search.excerpt(of: record.text).reduce(into: AttributedString()) { result, segment in
            var piece = AttributedString(segment.text)
            if segment.isMatch { piece.backgroundColor = Color.accentColor.opacity(0.18) }
            result += piece
        }
    }

    /// Drafts and search results are not under day headers, so there the time names the day itself.
    private var timeText: String {
        record.kind == .draft || search.isActive ? RecordTimeText.full(record.listDate) : RecordTimeText.grouped(record.listDate)
    }
}

/// A system alert ignores `lineLimit`, so a preview in its message is cut to two lines beforehand.
private enum AlertPreview {
    /// The message column is 260 pt wide; a little less, so the last word cannot wrap to a third line.
    private static let width: CGFloat = 250

    static func text(_ text: String) -> String {
        // Two lines never hold more than this, and the measuring below stays quick.
        let start = text.prefix(300)
        let line = start.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        if start.endIndex == text.endIndex, fits(line) { return line }
        var low = 0, high = line.count
        while low < high {
            let middle = (low + high + 1) / 2
            if fits(line.prefix(middle) + "…") { low = middle } else { high = middle - 1 }
        }
        return line.prefix(low).trimmingCharacters(in: .whitespaces.union(.punctuationCharacters)) + "…"
    }

    private static func fits(_ text: some StringProtocol) -> Bool {
        let font = UIFont.preferredFont(forTextStyle: .subheadline)
        let height = (String(text) as NSString).boundingRect(
            with: CGSize(width: width, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            attributes: [.font: font],
            context: nil
        ).height
        return height < font.lineHeight * 2.5
    }
}

/// A draft or a sent record, read only: editing and sending happen only in the home editor, so a sent
/// record keeps what was really sent.
private struct RecordDetailView: View {
    let record: CarrierRecord
    @ObservedObject var store: ComposerStore
    let notice: ComposerStore.OperationNotice?
    let onEdit: (CarrierRecord) -> Void
    @Environment(\.dismiss) private var dismiss

    /// The live record: a receipt may arrive while it is open. The passed one stays while the
    /// page closes after it left the list.
    private var currentRecord: CarrierRecord {
        store.records.first { $0.id == record.id } ?? record
    }

    var body: some View {
        let record = currentRecord
        VStack(spacing: 14) {
            if record.status == .failed, let reason = record.detail {
                StatusNote(reason.localizedDiagnosticMessageText, level: .warning)
            }
            if record.kind == .outgoing {
                targetCard(record)
            }
            RecordText(text: record.text)
                .background(Self.cardFill, in: .rect(cornerRadius: 30, style: .continuous))
                .clipShape(.rect(cornerRadius: 30, style: .continuous))
            footer(record)
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .padding(.bottom, 18)
        .background(Color(uiColor: .systemGroupedBackground))
        .navigationTitle(record.status.senderLabel)
        .navigationSubtitle("\(RecordTimeText.full(record.listDate))，共 \(record.text.count) 字")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button(role: .destructive) {
                        store.delete(record)
                        dismiss()
                    } label: {
                        Label("删除", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: navigationBarIconSize, weight: .bold))
                        .foregroundStyle(.primary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("记录操作")
            }
        }
    }

    private static let cardFill = Color(uiColor: .secondarySystemGroupedBackground)

    /// Where it went: the device, and the app in front there when it was sent.
    private func targetCard(_ record: CarrierRecord) -> some View {
        VStack(spacing: 10) {
            LabeledContent(CarrierCopy.Sender.recordSentTo) {
                Text(record.targetDeviceName ?? CarrierCopy.Sender.recordTargetUnknown)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            // A text that did not arrive was not pasted anywhere.
            if record.status != .failed, let app = record.targetAppName {
                Divider()
                LabeledContent(CarrierCopy.Sender.targetPasteInto) {
                    HStack(spacing: 6) {
                        TargetAppBadge(name: app, size: 20)
                        Text(app).lineLimit(1)
                    }
                }
            }
        }
        .font(.subheadline)
        .padding(.horizontal, 18)
        .padding(.vertical, 13)
        .background(Self.cardFill, in: .rect(cornerRadius: 22, style: .continuous))
    }

    /// Two wide buttons of the same size; the main one has the accent color.
    private func footer(_ record: CarrierRecord) -> some View {
        GlassEffectContainer(spacing: 12) {
            HStack(spacing: 12) {
                Button {
                    store.copy(record)
                } label: {
                    footerLabel("复制", systemImage: "doc.on.doc")
                        .foregroundStyle(.primary)
                        .glassEffect(.regular.interactive(), in: .capsule)
                }
                Button {
                    onEdit(record)
                } label: {
                    footerLabel(record.editTitle, systemImage: "square.and.pencil")
                        .foregroundStyle(.white)
                        .glassEffect(.regular.tint(.accentColor).interactive(), in: .capsule)
                }
            }
            .buttonStyle(.plain)
        }
        .shortNotice(notice)
    }

    private func footerLabel(_ title: String, systemImage: String) -> some View {
        Label(title, systemImage: systemImage)
            .font(.body.weight(.semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .frame(maxWidth: .infinity, minHeight: 52)
            .contentShape(.capsule)
    }
}

private extension CarrierRecord {
    var editTitle: String {
        kind == .draft ? CarrierCopy.Sender.reuseContinueDraft : CarrierCopy.Sender.reuseEditAgain
    }
}

/// Text to read, scroll and select from; `Text` only selects as a whole and is slow when long.
private struct RecordText: UIViewRepresentable {
    let text: String

    func makeUIView(context: Context) -> UITextView {
        let view = UITextView()
        view.isEditable = false
        view.backgroundColor = .clear
        view.textColor = .label
        view.textContainerInset = UIEdgeInsets(top: 18, left: 12, bottom: 18, right: 12)
        view.adjustsFontForContentSizeCategory = true
        let body = UIFont.preferredFont(forTextStyle: .body)
        view.font = body.fontDescriptor.withDesign(.rounded).map { UIFont(descriptor: $0, size: 0) } ?? body
        return view
    }

    func updateUIView(_ view: UITextView, context: Context) {
        if view.text != text { view.text = text }
    }
}

private struct ComposerTextView: UIViewRepresentable {
    @Binding var text: String
    @Binding var isFocused: Bool
    let onDiagnostic: (
        _ name: String,
        _ visibleTextLength: Int,
        _ visibleTextLengthAfterSync: Int?,
        _ isFirstResponder: Bool,
        _ source: String
    ) -> Void

    func makeUIView(context: Context) -> UITextView {
        let textView = UITextView()
        textView.delegate = context.coordinator
        textView.backgroundColor = .clear
        textView.font = Self.editorFont
        textView.textColor = .label
        textView.tintColor = .systemBlue
        textView.adjustsFontForContentSizeCategory = true
        textView.textContainerInset = .zero
        textView.textContainer.lineFragmentPadding = 0
        textView.keyboardDismissMode = .interactive
        textView.isScrollEnabled = true
        textView.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        textView.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        return textView
    }

    func updateUIView(_ textView: UITextView, context: Context) {
        context.coordinator.parent = self

        if textView.text != text {
            let visibleTextLength = textView.text.count
            context.coordinator.replaceTextKeepingInputSession(textView, with: text)
            context.coordinator.recordDiagnosticAfterViewUpdate(
                name: "editor.textSync",
                visibleTextLength: visibleTextLength,
                visibleTextLengthAfterSync: textView.text.count,
                isFirstResponder: textView.isFirstResponder,
                source: "updateUIView"
            )
        }

        textView.font = Self.editorFont
        textView.textColor = .label

        if isFocused, !textView.isFirstResponder {
            textView.becomeFirstResponder()
        } else if !isFocused, textView.isFirstResponder {
            textView.resignFirstResponder()
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    private static var editorFont: UIFont {
        let descriptor = UIFontDescriptor.preferredFontDescriptor(withTextStyle: .body)
        return UIFont(descriptor: descriptor.withDesign(.rounded) ?? descriptor, size: 0)
    }

    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: ComposerTextView
        private var isReplacingText = false

        init(parent: ComposerTextView) {
            self.parent = parent
        }

        /// Replaces the text from the store (saving a draft or sending clears it) without
        /// rebuilding the view, so focus and the keyboard stay. The keyboard may still be composing
        /// a word (pinyin marked text, an English word with a pending autocorrection); unless the
        /// view ends that composition and tells the keyboard its text changed, the keyboard later
        /// commits the stale word into the new text. Edits made while replacing are not echoed back
        /// to the binding.
        func replaceTextKeepingInputSession(_ textView: UITextView, with newText: String) {
            isReplacingText = true
            defer { isReplacingText = false }

            if textView.markedTextRange != nil {
                textView.unmarkText()
            }
            textView.inputDelegate?.selectionWillChange(textView)
            textView.inputDelegate?.textWillChange(textView)
            textView.text = newText
            textView.inputDelegate?.textDidChange(textView)
            textView.inputDelegate?.selectionDidChange(textView)
        }

        func textViewDidBeginEditing(_ textView: UITextView) {
            setFocusAfterViewUpdate(true)
            recordDiagnosticAfterViewUpdate(
                name: "editor.focusChanged",
                visibleTextLength: textView.text.count,
                visibleTextLengthAfterSync: nil,
                isFirstResponder: textView.isFirstResponder,
                source: "didBeginEditing"
            )
        }

        func textViewDidEndEditing(_ textView: UITextView) {
            setFocusAfterViewUpdate(false)
            recordDiagnosticAfterViewUpdate(
                name: "editor.focusChanged",
                visibleTextLength: textView.text.count,
                visibleTextLengthAfterSync: nil,
                isFirstResponder: textView.isFirstResponder,
                source: "didEndEditing"
            )
        }

        func textViewDidChange(_ textView: UITextView) {
            guard !isReplacingText, parent.text != textView.text else {
                return
            }

            parent.text = textView.text
        }

        func recordDiagnosticAfterViewUpdate(
            name: String,
            visibleTextLength: Int,
            visibleTextLengthAfterSync: Int?,
            isFirstResponder: Bool,
            source: String
        ) {
            Task { @MainActor [weak self] in
                self?.parent.onDiagnostic(
                    name,
                    visibleTextLength,
                    visibleTextLengthAfterSync,
                    isFirstResponder,
                    source
                )
            }
        }

        private func setFocusAfterViewUpdate(_ isFocused: Bool) {
            Task { @MainActor [weak self] in
                guard let self, self.parent.isFocused != isFocused else {
                    return
                }

                self.parent.isFocused = isFocused
            }
        }
    }
}

#Preview {
    ComposerView()
}

/// Edits this device's name: the same fields and actions as the Mac and Android editors. The field
/// starts with the name in use. "使用系统名称" (only while a custom name is set) only fills the field;
/// like any edit, it takes effect on 保存, and leaving the page keeps the old name.
struct DeviceNameEditorView: View {
    let effectiveName: String
    let customName: String
    let systemName: String
    let onSave: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var editor = DeviceNameEditState()
    @FocusState private var isFocused: Bool

    var body: some View {
        Form {
            Section {
                HStack {
                    TextField(systemName, text: $editor.draft)
                        .focused($isFocused)
                        .submitLabel(.done)
                        .onSubmit(save)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .accessibilityIdentifier("senderNameDraft")
                    if !editor.draft.isEmpty {
                        Button {
                            editor.draft = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(.tertiary)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("清空")
                    }
                }
            } footer: {
                Text(CarrierCopy.Shared.deviceNameLengthHint)
            }

            if !customName.isEmpty {
                Section {
                    Button("使用系统名称") {
                        editor.selectSystemName(systemName)
                    }
                    .disabled(editor.pendingSource == .system)
                } footer: {
                    Text("系统名称：\(systemName)")
                }
            }
        }
        .navigationTitle("本机名称")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("保存", action: save).disabled(!editor.canSave)
            }
        }
        .onAppear {
            editor.begin(effectiveName: effectiveName, hasCustomName: !customName.isEmpty)
            isFocused = true
        }
    }

    private func save() {
        guard let name = editor.savedName() else { return }
        onSave(name)
        dismiss()
    }
}
