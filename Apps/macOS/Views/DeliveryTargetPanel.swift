import AppKit
import SwiftUI
import TypeCarrierCore

/// A floating panel, switched on from 诊断 in the settings window, that shows the current delivery target without
/// taking focus, so detection can be checked by clicking around other apps. Not remembered across
/// launches. Debug builds also append each change to ~/Library/Logs/TypeCarrier/delivery-target.jsonl
/// (no text content) and open it at launch with TYPECARRIER_TARGET_PANEL=1.
@MainActor
final class DeliveryTargetPanelController: ObservableObject {
    static let shared = DeliveryTargetPanelController()

    @Published private(set) var isShown = false
    @Published private(set) var reading: DeliveryTargetInspector.Reading?
    @Published fileprivate var isHovering = false

    private let inspector = DeliveryTargetInspector.shared
    private var panel: NSPanel?
    private var timer: Timer?
    #if DEBUG
    private let logURL: URL = {
        let directory = FileManager.default.homeDirectoryForCurrentUser
            .appending(path: "Library/Logs/TypeCarrier", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory.appending(path: "delivery-target.jsonl")
    }()
    #endif

    #if DEBUG
    static func installIfRequested() {
        if ProcessInfo.processInfo.environment["TYPECARRIER_TARGET_PANEL"] == "1" {
            shared.setShown(true)
        }
    }
    #endif

    /// The card plus a transparent margin, so the close button can sit on its corner like a
    /// notification's.
    fileprivate static let cardWidth: CGFloat = 260
    fileprivate static let detailHeight: CGFloat = 16
    fileprivate static let margin: CGFloat = 8

    /// Grows with the number of facts shown.
    fileprivate var cardHeight: CGFloat { 42 + Self.detailHeight * CGFloat(max(reading?.details.count ?? 1, 1)) }
    private var panelSize: CGSize { CGSize(width: Self.cardWidth + Self.margin * 2, height: cardHeight + Self.margin * 2) }

    func setShown(_ shown: Bool) {
        guard shown != isShown else { return }
        isShown = shown
        if shown {
            showPanel()
            refresh()
            timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { _ in
                MainActor.assumeIsolated { DeliveryTargetPanelController.shared.refresh() }
            }
        } else {
            timer?.invalidate()
            timer = nil
            isHovering = false
            panel?.orderOut(nil)
        }
    }

    private func refresh() {
        let next = inspector.read()
        guard next != reading else { return }
        reading = next
        resizePanel()
        #if DEBUG
        log(next)
        #endif
    }

    /// The top edge stays where it is.
    private func resizePanel() {
        guard let panel, panel.frame.height != panelSize.height else { return }
        var frame = panel.frame
        frame.origin.y = frame.maxY - panelSize.height
        frame.size = panelSize
        panel.setFrame(frame, display: true)
    }

    private func showPanel() {
        if panel == nil {
            let panel = NonActivatingPanel(
                contentRect: NSRect(x: 0, y: 0, width: panelSize.width, height: panelSize.height),
                styleMask: [.nonactivatingPanel, .borderless],
                backing: .buffered,
                defer: false
            )
            panel.level = .floating
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
            panel.isMovableByWindowBackground = true
            panel.hidesOnDeactivate = false
            panel.backgroundColor = .clear
            panel.isOpaque = false
            panel.hasShadow = true
            let hostingView = HoverTrackingHostingView(rootView: DeliveryTargetPanelView(controller: self))
            hostingView.onHoverChange = { [weak self] hovering in self?.isHovering = hovering }
            panel.contentView = hostingView
            if let screen = NSScreen.main {
                let frame = screen.visibleFrame
                panel.setFrameOrigin(NSPoint(x: frame.maxX - panelSize.width - 8, y: frame.maxY - panelSize.height - 8))
            }
            self.panel = panel
        }
        panel?.orderFrontRegardless()
    }

    #if DEBUG
    /// Shows the panel (optionally as if hovered) and saves it as a PNG, for DebugScreenCapture.
    func captureForDebug(hovering: Bool, to path: String) {
        setShown(true)
        isHovering = hovering
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
            MainActor.assumeIsolated {
                guard let view = self.panel?.contentView,
                      let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
                view.cacheDisplay(in: view.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
            }
        }
    }

    private func log(_ reading: DeliveryTargetInspector.Reading) {
        let facts = reading.facts
        let record: [String: Any] = [
            "t": ISO8601DateFormatter().string(from: Date()),
            "state": reading.target.state.rawValue,
            "warmingUp": reading.isWarmingUp,
            "app": reading.target.appName ?? "",
            "bundle": reading.target.bundleIdentifier ?? "",
            "engine": facts.engine.rawValue,
            "role": facts.role ?? "",
            "subrole": facts.subrole ?? "",
            "valueSettable": facts.valueSettable,
            "selectedRange": facts.hasSelectedTextRange,
            "editableAncestor": facts.hasEditableAncestor,
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: record, options: [.sortedKeys]) else { return }
        let line = data + Data("\n".utf8)
        if let handle = try? FileHandle(forWritingTo: logURL) {
            handle.seekToEndOfFile()
            handle.write(line)
            try? handle.close()
        } else {
            try? line.write(to: logURL)
        }
    }
    #endif
}

/// Reports the pointer entering and leaving even though the panel is never key, and takes the first
/// click, so the close button works without activating the app.
private final class HoverTrackingHostingView<Content: View>: NSHostingView<Content> {
    var onHoverChange: ((Bool) -> Void)?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.filter { $0.owner === self && $0.userInfo?["hover"] != nil }.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: ["hover": true]
        ))
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        onHoverChange?(true)
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        onHoverChange?(false)
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Never becomes key, so clicking or dragging it leaves the focus where it was.
private final class NonActivatingPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

extension DeliveryTargetInspector.Reading {
    var stateText: String {
        if isWarmingUp {
            "正在读取"
        } else {
            switch target.state {
            case .editable: "可输入"
            case .notEditable: "不在输入框"
            case .secureField: "密码框"
            case .locked: "屏幕已锁定"
            case .unknown: "无法判断"
            }
        }
    }

    /// What the state was judged from, one "name：value" per line.
    var details: [String] {
        var lines = ["应用类型：\(facts.engine == .chromium ? "Chromium" : "原生")"]
        lines.append("控件类型：\(facts.role.map(Self.controlName) ?? "未上报")")
        if let subrole = facts.subrole { lines.append("控件子类：\(Self.controlName(subrole))") }
        if facts.hasEditableAncestor { lines.append("可编辑区域：是") }
        return lines
    }

    /// The control's name before the raw one; rare controls have only the raw one.
    private static func controlName(_ raw: String) -> String {
        controlNames[raw].map { "\($0) \(raw)" } ?? raw
    }

    private static let controlNames = [
        "AXApplication": "应用",
        "AXBrowser": "分栏列表",
        "AXButton": "按钮",
        "AXCell": "单元格",
        "AXCheckBox": "复选框",
        "AXComboBox": "组合框",
        "AXDialog": "对话框",
        "AXGroup": "分组",
        "AXImage": "图片",
        "AXLink": "链接",
        "AXList": "列表",
        "AXOutline": "大纲列表",
        "AXPopUpButton": "弹出按钮",
        "AXRow": "行",
        "AXScrollArea": "滚动区域",
        "AXSearchField": "搜索框",
        "AXSecureTextField": "密码框",
        "AXStandardWindow": "标准窗口",
        "AXStaticText": "静态文本",
        "AXTable": "表格",
        "AXTextArea": "多行文本框",
        "AXTextField": "单行文本框",
        "AXUnknown": "未知",
        "AXWebArea": "网页",
        "AXWindow": "窗口",
    ]

    var level: StatusLevel {
        if isWarmingUp { return .inProgress }
        return switch target.state {
        case .editable: .ok
        case .notEditable, .secureField, .locked: .warning
        case .unknown: .info
        }
    }
}

private struct DeliveryTargetPanelView: View {
    @ObservedObject var controller: DeliveryTargetPanelController

    var body: some View {
        HStack(spacing: 8) {
            if let reading = controller.reading {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 7) {
                        StatusCapsule(text: reading.stateText, level: reading.level)
                        if let app = reading.target.appName { Text(app) }
                    }
                    .font(.system(size: 13))
                    .lineLimit(1)
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(reading.details.enumerated()), id: \.offset) { _, line in
                            Text(line).frame(height: DeliveryTargetPanelController.detailHeight)
                        }
                    }
                    .lineLimit(1)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                }
            } else {
                Text("正在读取")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .frame(width: DeliveryTargetPanelController.cardWidth, height: controller.cardHeight)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
        .overlay(alignment: .topLeading) {
            if controller.isHovering {
                Button { controller.setShown(false) } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(.secondary)
                        .frame(width: 18, height: 18)
                        .background(.regularMaterial, in: Circle())
                        .overlay(Circle().strokeBorder(.separator, lineWidth: 0.5))
                }
                .buttonStyle(.plain)
                .help("关闭目标悬浮窗")
                .offset(x: -7, y: -7)
            }
        }
        .padding(DeliveryTargetPanelController.margin)
    }
}

/// A state's name on its status color. The fill is opaque: the panel is translucent, and a
/// see-through tint fades into whatever is behind it.
private struct StatusCapsule: View {
    let text: String
    let level: StatusLevel

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Text(text)
            .fontWeight(.medium)
            .foregroundStyle(isDark ? .white : color.mix(with: .black, by: 0.65, in: .device))
            .fixedSize()
            .padding(.horizontal, 8)
            .padding(.vertical, 1)
            .background(color.mix(with: isDark ? .black : .white, by: isDark ? 0.35 : 0.6, in: .device), in: Capsule())
    }

    private var isDark: Bool { colorScheme == .dark }

    /// `.secondary` is see-through, so the neutral level gets a fixed gray.
    private var color: Color { level == .info ? Color(white: 0.62) : level.color }
}

/// The 诊断 row that shows or hides the panel.
struct DeliveryTargetPanelToggleRow: View {
    @ObservedObject private var controller = DeliveryTargetPanelController.shared

    var body: some View {
        Toggle(isOn: Binding(get: { controller.isShown }, set: { controller.setShown($0) })) {
            Text("目标悬浮窗")
            Text("实时显示当前光标能否接收文字，部分应用会多用一些性能。")
        }
    }
}
