import SwiftUI
import TypeCarrierCore
import UIKit

enum ComposerPreferenceKeys {
    static let launchesIntoInputMode = "launchesIntoInputMode"
    static let senderDisplayName = "senderDisplayName"
    static let sendsReturnAfterPaste = "sendsReturnAfterPaste"
    static let showsReturnSwitch = "showsReturnSwitch"
}

struct ComposerView: View {
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage(ComposerPreferenceKeys.launchesIntoInputMode) private var launchesIntoInputMode = true
    @AppStorage(ComposerPreferenceKeys.sendsReturnAfterPaste) private var sendsReturnAfterPaste = false
    @AppStorage(ComposerPreferenceKeys.showsReturnSwitch) private var showsReturnSwitch = false
    @StateObject private var store = ComposerStore()
    @State private var isEditorFocused = false
    private enum Route: Hashable {
        case history, settings, about, debugFeatures, macs
    }

    @State private var navigationPath: [Route] = []
    @State private var contentWidth: CGFloat = 0
    @State private var isHeaderCollapsed = false
    @State private var pendingEditorRefocus = false
    @State private var hasRequestedInitialEditorFocus = false
    @State private var isSendModeMenuPresented = false
    @State private var isSendModeMenuInteractive = false

    init() {
        let launchesIntoInputMode = UserDefaults.standard.object(
            forKey: ComposerPreferenceKeys.launchesIntoInputMode
        ) as? Bool ?? true
        _isHeaderCollapsed = State(initialValue: launchesIntoInputMode)
    }

    var body: some View {
        NavigationStack(path: $navigationPath) {
            ZStack {
                Color(uiColor: .systemGroupedBackground)
                    .ignoresSafeArea()

                VStack(spacing: 18) {
                    header
                    pairingPrompt
                    connectionFailureNotice
                    editor
                    footer
                }
                .padding(.horizontal, 20)
                .padding(.top, pageTopPadding)
                .padding(.bottom, 18)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { contentWidth = $0 }

                sendModeMenuLayer
            }
            .navigationDestination(for: Route.self) { route in
                switch route {
                case .history:
                    CarrierHistoryView(store: store)
                case .settings:
                    ComposerSettingsView(store: store)
                case .about:
                    AboutView()
                case .debugFeatures:
                    DebugFeaturesView(store: store)
                case .macs:
                    MacPairingView(client: store.carrierService)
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
            } else if !pendingEditorRefocus {
                restoreHeaderAfterEditing()
            }
        }
        .onChange(of: store.editorResetGeneration) { oldValue, newValue in
            guard oldValue != newValue, isEditorFocused || pendingEditorRefocus else {
                return
            }

            restoreEditorFocusAfterRebuild()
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

                VStack(alignment: .leading, spacing: 2) {
                    Text("TypeCarrier")
                        .font(.system(size: 34, weight: .bold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.82)

                    targetRow(fontSize: 17)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// 编辑时 header 收起，品牌和设备行移到系统导航栏的标题位。
    @ToolbarContentBuilder
    private var homeToolbar: some ToolbarContent {
        if navigationPath.isEmpty {
            ToolbarItem(placement: .title) {
                Text("TypeCarrier")
                    .font(.system(size: 22, weight: .bold))
                    .lineLimit(1)
                    .opacity(isHeaderCollapsed ? 1 : 0)
                    .allowsHitTesting(isHeaderCollapsed)
                    .accessibilityHidden(!isHeaderCollapsed)
            }

            ToolbarItem(placement: .subtitle) {
                targetRow(fontSize: 13)
                    .frame(width: compactTargetRowWidth, alignment: .leading)
                    .opacity(isHeaderCollapsed ? 1 : 0)
                    .allowsHitTesting(isHeaderCollapsed)
                    .accessibilityHidden(!isHeaderCollapsed)
            }
        }

        ToolbarItemGroup(placement: .topBarTrailing) {
            headerActions
        }
        .sharedBackgroundVisibility(.visible)
    }

    private var compactTargetRowWidth: CGFloat {
        max(0, contentWidth - (store.canRestartConnection ? 212 : 168))
    }

    private func targetRow(fontSize: CGFloat) -> some View {
        HStack(spacing: fontSize > 15 ? 7 : 5) {
            ConnectionStatusIndicator(status: store.connectionStatus)
                .id(store.connectionStatus)
                .fixedSize()

            Group {
                if store.showsTargetPicker {
                    Menu {
                        ForEach(store.connectedReceivers) { peer in
                            Button {
                                store.selectReceiver(peer)
                            } label: {
                                Label(receiverLabel(peer), systemImage: store.targetSelection.selectedID == peer.id ? "checkmark" : "desktopcomputer")
                            }
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Text(store.headerStatusText)
                                .lineLimit(1)
                                .truncationMode(.tail)
                            Image(systemName: "chevron.right")
                                .font(.system(size: 11, weight: .semibold))
                                .fixedSize()
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("发送目标，\(store.headerAccessibilityText)")
                    .accessibilityHint("切换已连接的设备")
                    .accessibilityIdentifier("receiverTargetPicker")
                } else {
                    Text(store.headerStatusText)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .accessibilityLabel(store.headerAccessibilityText)
                        .accessibilityIdentifier("connectionStatusText")
                }
            }
            .font(.system(size: fontSize, weight: .medium))
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .truncationMode(.tail)
            .layoutPriority(1)
        }
    }

    private func receiverLabel(_ peer: CarrierPeer) -> String {
        let duplicateName = store.connectedReceivers.filter { $0.displayName == peer.displayName }.count > 1
        let variant = peer.id.contains("appVariant=debug") ? " · Debug" : ""
        guard duplicateName else { return peer.displayName + variant }
        let deviceID = peer.id.split(separator: "|").first?.split(separator: "=").last.map(String.init) ?? peer.id
        return peer.displayName + variant + " · " + String(deviceID.suffix(6))
    }

    @ViewBuilder
    private var headerActions: some View {
        if store.canRestartConnection {
            Button {
                store.restartConnection()
            } label: {
                Image(systemName: "arrow.clockwise")
            }
            .accessibilityLabel("重试连接")
        }

        Button {
            open(.history)
        } label: {
            HeaderHistoryButtonLabel(
                badgeText: store.draftBadgeText,
                width: headerActionWidth,
                height: headerActionHeight
            )
        }
        .accessibilityLabel(historyAccessibilityLabel)

        Menu {
            Button {
                open(.macs)
            } label: {
                Label("设备", systemImage: "desktopcomputer")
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
                .font(.system(size: 21))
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

    /// Shown until the first Mac is paired, and whenever no paired Mac is connected but an unpaired
    /// one was seen nearby, so a new Mac can be paired without digging through the menu.
    @ViewBuilder
    private var pairingPrompt: some View {
        let nearby = store.nearbyUnpairedMacs
        let hasNoPairedMac = store.carrierService.pairedReceivers.isEmpty
        let isDisconnected = store.connectedReceivers.isEmpty && store.connectingReceivers.isEmpty
        if hasNoPairedMac || (isDisconnected && !nearby.isEmpty) {
            Button {
                open(.macs)
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "desktopcomputer")
                        .font(.footnote.weight(.semibold))
                    VStack(alignment: .leading, spacing: 3) {
                        Text(Self.pairingPromptTitle(nearby: nearby))
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        Text(nearby.isEmpty ? "首次使用需要和设备核对一次 4 位数字" : "点此配对，需要和设备核对一次 4 位数字")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .glassEffect(.regular, in: .rect(cornerRadius: 18))
            .accessibilityIdentifier("pairMacPrompt")
        }
    }

    private static func pairingPromptTitle(nearby: [CarrierV2DiscoveredReceiver]) -> String {
        switch nearby.count {
        case 0: "还没有配对设备"
        case 1: "发现未配对的设备 \(nearby[0].name)"
        default: "发现 \(nearby.count) 台未配对的设备"
        }
    }

    /// One short explanation under the header. The header already shows the status with its
    /// warning mark (such as "未找到设备") and the retry button, so the notice repeats none of them.
    @ViewBuilder
    private var connectionFailureNotice: some View {
        if let text = connectionFailureNoticeText {
            // Warning tone without a second icon: the header's orange mark, carried by the text
            // and a light tint of the glass, so it reads as an alert but stays quiet.
            Text(text)
                .font(.footnote.weight(.medium))
                .foregroundStyle(.orange)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .glassEffect(.regular.tint(.orange.opacity(0.14)), in: .rect(cornerRadius: 18))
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
                    onDiagnostic: recordEditorDiagnostic,
                    onSubmit: {
                        guard store.canSend else {
                            return
                        }

                        // The keyboard's send key follows the same send mode as the send button.
                        performEditorActionPreservingFocus {
                            store.send(
                                preservesActiveInputSession: true,
                                postPasteAction: sendsReturnAfterPaste ? .pressReturn : nil
                            )
                        }
                    }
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
                        .foregroundStyle(isOverLimit ? Color.red : Color.secondary)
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

                Spacer(minLength: 0)

                if showsReturnSwitch {
                    ReturnSwitch(isOn: $sendsReturnAfterPaste, height: footerControlHeight)
                        .transition(.scale(scale: 0.85).combined(with: .opacity))
                }

                SendButton(
                    title: store.sendButtonText,
                    includesReturn: sendsReturnAfterPaste,
                    isEnabled: store.canSend,
                    // With the separate switch shown, switching lives there and Send only sends.
                    opensModeMenuOnLongPress: !showsReturnSwitch,
                    height: footerControlHeight,
                    onSend: {
                        performEditorActionPreservingFocus {
                            store.send(
                                preservesActiveInputSession: true,
                                postPasteAction: sendsReturnAfterPaste ? .pressReturn : nil
                            )
                        }
                    },
                    onOpenModeMenu: {
                        isSendModeMenuInteractive = false
                        withAnimation(.snappy(duration: 0.22)) { isSendModeMenuPresented = true }
                    },
                    onPressEnded: {
                        isSendModeMenuInteractive = true
                    }
                )
            }
            .frame(maxWidth: .infinity)
            .animation(.snappy(duration: 0.22), value: showsReturnSwitch)
        }
    }

    /// Drawn in place rather than presented, so the editor keeps focus and the keyboard stays up.
    /// While it is open a full-screen catcher takes every tap, so a tap meant to dismiss it can
    /// never reach the send button underneath. Both take touches only after the finger that
    /// opened the menu lifts: covering a gesture still in progress swallows the next touch.
    @ViewBuilder
    private var sendModeMenuLayer: some View {
        if isSendModeMenuPresented {
            Color.clear
                .contentShape(.rect)
                .ignoresSafeArea()
                .onTapGesture { dismissSendModeMenu() }
                .allowsHitTesting(isSendModeMenuInteractive)

            SendModeMenu(sendsReturnAfterPaste: $sendsReturnAfterPaste) {
                dismissSendModeMenu()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
            .padding(.trailing, 20)
            .padding(.bottom, 18 + footerControlHeight + 10)
            .allowsHitTesting(isSendModeMenuInteractive)
            .transition(.scale(scale: 0.9, anchor: .bottomTrailing).combined(with: .opacity))
        }
    }

    private func dismissSendModeMenu() {
        withAnimation(.snappy(duration: 0.2)) { isSendModeMenuPresented = false }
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

    private var headerActionWidth: CGFloat {
        36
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

/// Optional one-tap switch for the sticky send mode, shown beside the send button when the
/// person turns it on in Settings. The Return icon rides on the thumb: thumb at the leading
/// end on a plain track is off; a white thumb with an accent Return at the trailing end on a
/// faintly tinted track is on. Mirrors `ReturnSwitch` on Android.
private struct ReturnSwitch: View {
    @Binding var isOn: Bool
    let height: CGFloat

    private let width: CGFloat = 72
    private let inset: CGFloat = 4

    var body: some View {
        let thumbSize = height - inset * 2
        Button {
            isOn.toggle()
        } label: {
            ZStack(alignment: isOn ? .trailing : .leading) {
                // Only a faint accent wash when on; the accent itself stays on the small Return
                // icon, like the send button's keycap.
                Capsule()
                    .fill(isOn ? Color.accentColor.opacity(0.15) : Color.clear)
                // Off: a small grey thumb; on: a full white thumb carrying an accent Return,
                // so position, size and icon all change together.
                Circle()
                    .fill(isOn ? Color(uiColor: .systemBackground) : Color(uiColor: .systemGray3))
                    .shadow(color: .black.opacity(isOn ? 0.12 : 0), radius: 2, y: 1)
                    .overlay {
                        if isOn {
                            Image(systemName: "return")
                                .font(.system(size: 14, weight: .bold))
                                .foregroundStyle(Color.accentColor)
                        }
                    }
                    .frame(width: isOn ? thumbSize : thumbSize * 0.6, height: isOn ? thumbSize : thumbSize * 0.6)
                    .frame(width: thumbSize, height: thumbSize)
                    .padding(inset)
            }
            .frame(width: width, height: height)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .capsule)
        .animation(.spring(response: 0.28, dampingFraction: 0.78), value: isOn)
        .sensoryFeedback(.selection, trigger: isOn)
        .accessibilityLabel("发送后回车")
        .accessibilityValue(isOn ? "开" : "关")
        .accessibilityAddTraits(.isToggle)
    }
}

/// Sends on a short tap and shows whether this send ends with Return. A long press opens the
/// send-mode menu instead; see `SendButtonPressTiming` for why a press held past the safety
/// threshold can never send. Fixed width, so switching mode never shifts the layout.
private struct SendButton: View {
    let title: String
    let includesReturn: Bool
    let isEnabled: Bool
    /// Off while the separate Return switch is shown: then Send only sends, however long the press.
    let opensModeMenuOnLongPress: Bool
    let height: CGFloat
    let onSend: () -> Void
    let onOpenModeMenu: () -> Void
    /// Called once the finger lifts or the touch is cancelled, whatever the press did.
    let onPressEnded: () -> Void

    private enum PressPhase {
        case idle
        /// Finger down, still short enough that releasing sends.
        case pressing
        /// Past the safety threshold: the hold ring runs and releasing cancels.
        case armed
        /// The menu opened or the finger left the button; releasing does nothing.
        case finished
    }

    @State private var phase: PressPhase = .idle
    @State private var ringProgress: CGFloat = 0
    @State private var pressTask: Task<Void, Never>?
    @State private var armedFeedback = 0
    @State private var menuFeedback = 0
    @GestureState private var isTouching = false

    private let width: CGFloat = 116
    /// How far the finger may drift outside the button before the press is abandoned.
    private let touchSlop: CGFloat = 24

    var body: some View {
        HStack(spacing: 8) {
            modeIcon
            Text(title)
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.86)
        }
        .foregroundStyle(foregroundStyle)
        .frame(width: width, height: height)
        .contentShape(Capsule())
        // Glass like the other footer buttons in both modes; the mode shows only in the icon slot
        // (paper plane, or an accent Return keycap), so the accent stays small.
        .glassEffect(.regular.interactive(), in: .capsule)
        .overlay {
            Capsule()
                .inset(by: -4)
                .trim(from: 0, to: ringProgress)
                .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                .opacity(phase == .armed ? 1 : 0)
                .allowsHitTesting(false)
        }
        .scaleEffect(phase == .armed ? 0.95 : 1)
        .animation(.snappy(duration: 0.15), value: phase)
        .animation(.snappy(duration: 0.2), value: includesReturn)
        .gesture(pressGesture)
        .onChange(of: isTouching) { _, touching in
            guard !touching else { return }
            // The gesture ended or was cancelled; onEnded (if any) has already decided.
            Task { @MainActor in
                await Task.yield()
                if !isTouching { reset() }
                onPressEnded()
            }
        }
        .sensoryFeedback(.impact(weight: .light), trigger: armedFeedback)
        .sensoryFeedback(.impact(weight: .medium), trigger: menuFeedback)
        .accessibilityElement()
        .accessibilityLabel(includesReturn ? "发送并回车" : title)
        .accessibilityAddTraits(.isButton)
        .accessibilityHint(opensModeMenuOnLongPress ? "长按切换发送方式" : "")
        .accessibilityAction {
            if isEnabled { onSend() }
        }
        .accessibilityActions {
            if opensModeMenuOnLongPress {
                Button("发送方式") { onOpenModeMenu() }
            }
        }
    }

    @ViewBuilder
    private var modeIcon: some View {
        ZStack {
            if includesReturn {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(isEnabled ? Color.accentColor : Color.secondary.opacity(0.4))
                Image(systemName: "return")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(.white)
            } else {
                Image(systemName: "paperplane.fill")
                    .font(.system(size: 15, weight: .semibold))
            }
        }
        .frame(width: 24, height: 24)
        .transition(.scale(scale: 0.6).combined(with: .opacity))
    }

    private var pressGesture: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .local)
            .updating($isTouching) { _, touching, _ in touching = true }
            .onChanged { value in
                switch phase {
                case .idle:
                    beginPress()
                case .pressing, .armed:
                    let bounds = CGRect(x: 0, y: 0, width: width, height: height)
                        .insetBy(dx: -touchSlop, dy: -touchSlop)
                    if !bounds.contains(value.location) { abandonPress() }
                case .finished:
                    break
                }
            }
            .onEnded { _ in
                let endedWhileShort = phase == .pressing
                reset()
                if endedWhileShort, isEnabled { onSend() }
            }
    }

    private func beginPress() {
        phase = .pressing
        pressTask?.cancel()
        // Without the long-press menu this is a plain button: any release on it sends.
        guard opensModeMenuOnLongPress else { return }
        pressTask = Task { @MainActor in
            try? await Task.sleep(for: SendButtonPressTiming.holdArmed)
            guard !Task.isCancelled, phase == .pressing else { return }
            phase = .armed
            armedFeedback += 1
            let ringDuration = SendButtonPressTiming.menuOpens - SendButtonPressTiming.holdArmed
            ringProgress = 0
            withAnimation(.linear(duration: ringDuration.seconds)) { ringProgress = 1 }

            try? await Task.sleep(for: ringDuration)
            guard !Task.isCancelled, phase == .armed else { return }
            phase = .finished
            menuFeedback += 1
            onOpenModeMenu()
        }
    }

    private func abandonPress() {
        pressTask?.cancel()
        phase = .finished
        ringProgress = 0
    }

    private func reset() {
        pressTask?.cancel()
        pressTask = nil
        phase = .idle
        ringProgress = 0
    }

    private var foregroundStyle: Color {
        isEnabled ? .primary : Color.secondary.opacity(0.45)
    }
}

private extension Duration {
    var seconds: Double {
        Double(components.seconds) + Double(components.attoseconds) / 1e18
    }
}

/// The send-mode menu opened by a long press on the send button. The choice is sticky.
private struct SendModeMenu: View {
    @Binding var sendsReturnAfterPaste: Bool
    let onDone: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            row("只发送", systemImage: "paperplane", selected: !sendsReturnAfterPaste) {
                sendsReturnAfterPaste = false
            }
            Divider()
            row("发送并回车", systemImage: "return", selected: sendsReturnAfterPaste) {
                sendsReturnAfterPaste = true
            }
        }
        .frame(width: 220)
        .glassEffect(.regular, in: .rect(cornerRadius: 22, style: .continuous))
        .sensoryFeedback(.selection, trigger: sendsReturnAfterPaste)
    }

    private func row(
        _ title: String,
        systemImage: String,
        selected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            action()
            onDone()
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "checkmark")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
                    .opacity(selected ? 1 : 0)
                    .frame(width: 18)
                Text(title)
                    .font(.body)
                    .foregroundStyle(.primary)
                Spacer(minLength: 8)
                Image(systemName: systemImage)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 50)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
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

private struct HeaderHistoryButtonLabel: View {
    let badgeText: String?
    let width: CGFloat
    let height: CGFloat

    var body: some View {
        Image(systemName: "clock.arrow.circlepath")
            .font(.system(size: 22, weight: .medium))
            .frame(width: width, height: height)
            .overlay(alignment: .topTrailing) {
                if let badgeText {
                    Text(badgeText)
                        .font(.system(size: 9, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.78)
                        .padding(.horizontal, 5)
                        .frame(minWidth: 17, minHeight: 17)
                        .background(Color.red, in: .capsule)
                        .accessibilityHidden(true)
                        .padding(.top, 1)
                        .padding(.trailing, 1)
                }
            }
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
                    .stroke(Color.blue.opacity(isBreathing ? 0.18 : 0.45), lineWidth: 1.6)
                    .frame(width: isBreathing ? 16 : 9, height: isBreathing ? 16 : 9)
                Circle()
                    .fill(Color.blue.opacity(0.8))
                    .frame(width: 5, height: 5)
            case .connecting:
                Circle()
                    .fill(Color.orange.opacity(isBreathing ? 0.18 : 0.4))
                    .frame(width: isBreathing ? 16 : 10, height: isBreathing ? 16 : 10)
                Circle()
                    .fill(Color.orange)
                    .frame(width: 7, height: 7)
            case .connected:
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.green)
            case .idle:
                Circle()
                    .fill(Color.secondary)
                    .frame(width: 7, height: 7)
            case .notFound:
                Image(systemName: "exclamationmark.circle.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.orange)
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
    @AppStorage(ComposerPreferenceKeys.launchesIntoInputMode) private var launchesIntoInputMode = true
    @AppStorage(ComposerPreferenceKeys.sendsReturnAfterPaste) private var sendsReturnAfterPaste = false
    @AppStorage(ComposerPreferenceKeys.showsReturnSwitch) private var showsReturnSwitch = false
    @State private var nameEditor = DeviceNameEditState()
    @State private var showsNameGuidance = false

    var body: some View {
        List {
            Section {
                if nameEditor.isEditing {
                    TextField("设备显示名称", text: $nameEditor.draft)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .accessibilityIdentifier("senderNameDraft")
                    HStack {
                        Button("取消") { nameEditor.cancel() }
                        Button("保存") {
                            guard store.sendState != .sending else { return }
                            if let name = nameEditor.savedName() { store.setCustomSenderDisplayName(name) }
                        }
                        .disabled(store.sendState == .sending || !nameEditor.canSave)
                        Button("使用系统名称") {
                            guard store.sendState != .sending else { return }
                            nameEditor.selectSystemName(store.systemSenderDisplayName)
                        }
                        .disabled(store.sendState == .sending || store.customSenderDisplayName.isEmpty || nameEditor.pendingSource == .system)
                    }
                    .buttonStyle(.borderless)
                } else {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(alignment: .top) {
                            Text(store.senderDisplayName)
                                .font(.headline)
                                .fixedSize(horizontal: false, vertical: true)
                                .layoutPriority(1)
                                .accessibilityIdentifier("senderEffectiveName")
                            Spacer(minLength: 8)
                            Button("编辑") {
                                nameEditor.begin(effectiveName: store.senderDisplayName, hasCustomName: !store.customSenderDisplayName.isEmpty)
                            }
                            .buttonStyle(.borderless)
                            .fixedSize()
                            .disabled(store.sendState == .sending)
                        }
                        Text(store.customSenderDisplayName.isEmpty ? "系统名称" : "自定义名称")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            } header: {
                HStack {
                    Text("发送端名称")
                    Button { showsNameGuidance = true } label: {
                        Image(systemName: "info.circle")
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("名称长度建议")
                    .accessibilityIdentifier("senderNameHelp")
                }
            }
            .alert("设备显示名称", isPresented: $showsNameGuidance) {
                Button("好", role: .cancel) {}
            } message: {
                Text("建议中文 10 字、英文 18 字符；过长会省略显示。")
            }

            Section {
                Toggle("启动时进入输入状态", isOn: $launchesIntoInputMode)
            } footer: {
                Text("打开应用后自动聚焦输入框，并按键盘将要出现的状态显示主界面。")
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
                    Text(message).foregroundStyle(.red)
                }
            } header: {
                Text("发送历史")
            } footer: {
                Text("设置变更后立即清理。按时间以首次发送日期计算，不限制条数。草稿单独保存，最多新增到 99 条，不会自动清理。")
            }

            Section {
                Toggle("发送后回车", isOn: $sendsReturnAfterPaste)
                Toggle("显示独立回车开关", isOn: $showsReturnSwitch)
            } footer: {
                Text("发送后回车：文本粘贴到 Mac 后再按一次回车。平时长按发送按钮切换；打开独立开关后，改用发送按钮旁的开关。")
            }
        }
        .onDisappear { nameEditor.cancel() }
        .softTopScrollEdge()
        .navigationTitle("设置")
        .navigationBarTitleDisplayMode(.inline)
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
    var systemImageName: String {
        switch severity {
        case .ok:
            "checkmark.circle.fill"
        case .warning:
            "exclamationmark.triangle.fill"
        case .blocking:
            "xmark.octagon.fill"
        case .unknown:
            "questionmark.circle.fill"
        }
    }

    var tint: Color {
        switch severity {
        case .ok:
            .green
        case .warning:
            .orange
        case .blocking:
            .red
        case .unknown:
            .secondary
        }
    }
}

private struct CarrierHistoryView: View {
    private enum HistoryTab {
        case drafts
        case history

        var title: String {
            switch self {
            case .drafts:
                "草稿"
            case .history:
                "历史"
            }
        }
    }

    @ObservedObject var store: ComposerStore
    @State private var selectedTab: HistoryTab
    @State private var showsClearConfirmation = false

    init(store: ComposerStore) {
        self.store = store
        _selectedTab = State(initialValue: store.drafts.isEmpty ? .history : .drafts)
    }

    var body: some View {
        List {
            switch selectedTab {
            case .drafts:
                draftsContent
            case .history:
                historyContent
            }
        }
        .contentMargins(.top, 0, for: .scrollContent)
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Color(uiColor: .systemGroupedBackground))
        .softTopScrollEdge()
        .navigationTitle(selectedTab.title)
        .navigationSubtitle(currentSubtitle)
        .navigationBarTitleDisplayMode(.large)
        .expandsLargeTitleOnPush()
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                historyActionMenu
            }
        }
        .alert(clearConfirmationTitle, isPresented: $showsClearConfirmation) {
            Button("取消", role: .cancel) {}
            Button("清空", role: .destructive) {
                clearCurrentTab()
            }
        } message: {
            Text(clearConfirmationMessage)
        }
    }

    private var historyScrollableHeader: some View {
        VStack(alignment: .leading, spacing: 0) {
            historyTabControl
        }
        .padding(.bottom, 8)
        .listRowInsets(EdgeInsets())
        .listRowSeparator(.hidden)
        .listRowBackground(Color.clear)
        .animation(.snappy(duration: 0.18), value: selectedTab)
    }

    private var historyActionMenu: some View {
        Menu {
            Button(role: .destructive) {
                showsClearConfirmation = true
            } label: {
                Label(clearActionTitle, systemImage: "trash")
            }
            .disabled(!canClearCurrentTab)
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 21, weight: .bold))
                .foregroundStyle(.primary)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("历史操作")
    }

    private var historyTabControl: some View {
        Picker("历史视图", selection: $selectedTab) {
            Text("")
                .tag(HistoryTab.drafts)
            Text("")
                .tag(HistoryTab.history)
        }
        .pickerStyle(.segmented)
        .frame(maxWidth: .infinity)
        .overlay(alignment: .center) {
            HistoryTabLabelOverlay(
                isDraftsSelected: selectedTab == .drafts,
                isHistorySelected: selectedTab == .history
            )
            .allowsHitTesting(false)
        }
        .padding(.horizontal, historyHorizontalPadding)
    }

    @ViewBuilder
    private var draftsContent: some View {
        if store.drafts.isEmpty {
            Section {
                ContentUnavailableView("暂无草稿", systemImage: "tray")
            } header: {
                historyScrollableHeader
            }
            .textCase(nil)
        } else {
            Section {
                ForEach(store.drafts) { record in
                    NavigationLink {
                        CarrierRecordDetailView(record: record, store: store)
                    } label: {
                        CarrierRecordRow(record: record)
                    }
                }
                .onDelete { offsets in
                    delete(offsets, from: store.drafts)
                }
            } header: {
                historyScrollableHeader
            }
            .textCase(nil)
        }
    }

    @ViewBuilder
    private var historyContent: some View {
        if store.outgoingHistory.isEmpty {
            Section {
                ContentUnavailableView("暂无发送记录", systemImage: "paperplane")
            } header: {
                historyScrollableHeader
            }
            .textCase(nil)
        } else {
            Section {
                ForEach(store.outgoingHistory) { record in
                    NavigationLink {
                        CarrierRecordDetailView(record: record, store: store)
                    } label: {
                        CarrierRecordRow(record: record)
                    }
                }
                .onDelete { offsets in
                    delete(offsets, from: store.outgoingHistory)
                }
            } header: {
                historyScrollableHeader
            }
            .textCase(nil)
        }
    }

    private var canClearCurrentTab: Bool {
        switch selectedTab {
        case .drafts:
            !store.drafts.isEmpty
        case .history:
            !store.outgoingHistory.isEmpty
        }
    }

    private var currentSubtitle: String {
        switch selectedTab {
        case .drafts:
            return "\(store.draftCount) 条草稿"
        case .history:
            return "\(store.outgoingHistory.count) 条发送记录"
        }
    }

    private var clearActionAccessibilityLabel: String {
        switch selectedTab {
        case .drafts:
            "清空所有草稿"
        case .history:
            "清空发送历史"
        }
    }

    private var clearActionTitle: String {
        switch selectedTab {
        case .drafts:
            "清空草稿"
        case .history:
            "清空历史"
        }
    }

    private var clearConfirmationTitle: String {
        switch selectedTab {
        case .drafts:
            "清空草稿箱？"
        case .history:
            "清空历史记录？"
        }
    }

    private var clearConfirmationMessage: String {
        switch selectedTab {
        case .drafts:
            "这会删除 \(store.draftCount) 条草稿，无法撤销。"
        case .history:
            "这会删除 \(store.outgoingHistory.count) 条历史记录，无法撤销。"
        }
    }

    private func clearCurrentTab() {
        switch selectedTab {
        case .drafts:
            store.deleteAllDrafts()
        case .history:
            store.deleteAllOutgoingHistory()
        }
    }

    private func delete(_ offsets: IndexSet, from records: [CarrierRecord]) {
        for index in offsets {
            store.delete(records[index])
        }
    }

    private var historyHorizontalPadding: CGFloat {
        20
    }
}

private struct HistoryTabLabelOverlay: View {
    let isDraftsSelected: Bool
    let isHistorySelected: Bool

    var body: some View {
        HStack(spacing: 0) {
            SegmentTabLabel(title: "草稿", isSelected: isDraftsSelected)
                .frame(maxWidth: .infinity)

            SegmentTabLabel(title: "历史", isSelected: isHistorySelected)
                .frame(maxWidth: .infinity)
        }
        .padding(.horizontal, 6)
    }
}

private struct SegmentTabLabel: View {
    let title: String
    let isSelected: Bool

    var body: some View {
        Text(title)
            .font(.footnote)
        .foregroundStyle(Color.primary)
    }
}

private struct CarrierRecordRow: View {
    let record: CarrierRecord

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
            Text(record.text)
                .font(.body)
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)

            Text(updatedTimestampText)
                .font(.caption)
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
    }

    private var historyContent: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(record.text)
                .font(.body)
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)

            historyMetadataRow
        }
    }

    private var historyMetadataRow: some View {
        HStack(spacing: 7) {
            if !record.status.isCompactSuccess {
                Text(record.status.localizedDisplayText)
                    .foregroundStyle(record.status.tint)
            }

            Text(updatedTimestampText)
                .monospacedDigit()

            Spacer(minLength: 0)
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }

    private var updatedTimestampText: String {
        CarrierRecordTimestampFormatter.historyListText(for: record.updatedAt)
    }
}

private struct CarrierRecordDetailView: View {
    let record: CarrierRecord
    @ObservedObject var store: ComposerStore
    @Environment(\.dismiss) private var dismiss
    @State private var editedText: String

    init(record: CarrierRecord, store: ComposerStore) {
        self.record = record
        self.store = store
        _editedText = State(initialValue: record.text)
    }

    var body: some View {
        Form {
            Section("文本") {
                TextEditor(text: $editedText)
                    .font(.system(.body, design: .rounded))
                    .frame(minHeight: 220)
            }

            Section("状态") {
                LabeledContent("类型", value: record.kind.localizedDisplayText)
                LabeledContent("状态", value: record.status.localizedDisplayText)
                LabeledContent("更新时间", value: record.updatedAt.formatted(date: .abbreviated, time: .shortened))
                if let detail = record.detail {
                    Text(detail.localizedDiagnosticMessageText)
                        .foregroundStyle(.secondary)
                }
            }

            Section {
                Button {
                    store.updateText(for: record, text: editedText)
                    store.loadIntoEditor(recordWithEditedText)
                    dismiss()
                } label: {
                    Label("载入编辑器", systemImage: "square.and.pencil")
                }

                Button {
                    store.updateText(for: record, text: editedText)
                    store.send(record: recordWithEditedText)
                    dismiss()
                } label: {
                    Label("再次发送", systemImage: "paperplane.fill")
                }
                .disabled(!CarrierPayload.canSend(editedText))

                Button {
                    UIPasteboard.general.string = editedText
                } label: {
                    Label("复制", systemImage: "doc.on.doc")
                }

                Button(role: .destructive) {
                    store.delete(record)
                    dismiss()
                } label: {
                    Label("删除", systemImage: "trash")
                }
            }
        }
        .softTopScrollEdge()
        .navigationTitle(record.kind == .draft ? "草稿" : "已发送文本")
    }

    private var recordWithEditedText: CarrierRecord {
        var copy = record
        copy.text = editedText
        copy.updatedAt = Date()
        return copy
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
    let onSubmit: () -> Void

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
        textView.returnKeyType = .send
        textView.isScrollEnabled = true
        textView.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        textView.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        return textView
    }

    func updateUIView(_ textView: UITextView, context: Context) {
        context.coordinator.parent = self

        if textView.text != text {
            let visibleTextLength = textView.text.count
            textView.text = text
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

        init(parent: ComposerTextView) {
            self.parent = parent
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
            guard parent.text != textView.text else {
                return
            }

            parent.text = textView.text
        }

        func textView(
            _ textView: UITextView,
            shouldChangeTextIn range: NSRange,
            replacementText text: String
        ) -> Bool {
            guard text == "\n" else {
                return true
            }

            parent.onDiagnostic(
                "editor.submitKey",
                textView.text.count,
                nil,
                textView.isFirstResponder,
                "shouldChangeText"
            )
            parent.onSubmit()
            return false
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

private extension CarrierRecord.Kind {
    var localizedDisplayText: String {
        switch self {
        case .draft:
            "草稿"
        case .outgoing:
            "已发送"
        case .incoming:
            "已接收"
        }
    }
}

private extension CarrierRecord.Status {
    var isCompactSuccess: Bool {
        switch self {
        case .received:
            true
        default:
            false
        }
    }

    var localizedDisplayText: String {
        switch self {
        case .draft:
            "草稿"
        case .queued:
            "排队中"
        case .sent:
            "已发送"
        case .received:
            "已接收"
        case .pastePosted, .pasteUnverified, .pasteFailed:
            "已接收"
        case .failed:
            "失败"
        }
    }

    var systemImage: String {
        switch self {
        case .draft:
            "tray"
        case .queued:
            "clock"
        case .sent:
            "paperplane"
        case .received, .pastePosted, .pasteUnverified, .pasteFailed:
            "checkmark.circle"
        case .failed:
            "exclamationmark.triangle.fill"
        }
    }

    var tint: Color {
        switch self {
        case .failed:
            .red
        case .received, .pastePosted, .pasteUnverified, .pasteFailed:
            .green
        case .queued:
            .orange
        default:
            .secondary
        }
    }
}

#Preview {
    ComposerView()
}
