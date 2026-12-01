import AppKit
import SwiftUI
import TypeCarrierCore

/// A floating panel, switched on from 诊断与测试, that shows the current delivery target without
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
    fileprivate static let cardSize = CGSize(width: 260, height: 58)
    fileprivate static let margin: CGFloat = 8
    private static let panelSize = CGSize(width: cardSize.width + margin * 2, height: cardSize.height + margin * 2)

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
        #if DEBUG
        log(next)
        #endif
    }

    private func showPanel() {
        if panel == nil {
            let panel = NonActivatingPanel(
                contentRect: NSRect(x: 0, y: 0, width: Self.panelSize.width, height: Self.panelSize.height),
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
                panel.setFrameOrigin(NSPoint(x: frame.maxX - Self.panelSize.width - 8, y: frame.maxY - Self.panelSize.height - 8))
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
    var title: String {
        let state: String = if isWarmingUp {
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
        guard let app = target.appName else { return state }
        return "\(state) · \(app)"
    }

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
                StatusMark(reading.level, size: 14)
                    .frame(width: 16)
                VStack(alignment: .leading, spacing: 2) {
                    Text(reading.title)
                        .font(.system(size: 13, weight: .medium))
                        .lineLimit(1)
                    Text(detail(reading.facts))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            } else {
                Text("正在读取")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .frame(width: DeliveryTargetPanelController.cardSize.width, height: DeliveryTargetPanelController.cardSize.height)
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

    private func detail(_ facts: DeliveryTargetFacts) -> String {
        var parts = [facts.engine == .chromium ? "Chromium" : "原生", facts.role ?? "无焦点"]
        if let subrole = facts.subrole { parts.append(subrole) }
        if facts.hasEditableAncestor { parts.append("可编辑祖先") }
        return parts.joined(separator: " · ")
    }
}

/// The 诊断与测试 row that shows or hides the panel, laid out like `MacManagementActionRow`.
struct DeliveryTargetPanelToggleRow: View {
    @ObservedObject private var controller = DeliveryTargetPanelController.shared

    var body: some View {
        Toggle(isOn: Binding(get: { controller.isShown }, set: { controller.setShown($0) })) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Image(systemName: "text.cursor").font(.system(size: 15)).frame(width: 18)
                VStack(alignment: .leading, spacing: 3) {
                    Text("目标悬浮窗")
                    Text("屏幕角落实时显示当前光标能否接收文字。开启后部分应用会多用一些性能。")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .toggleStyle(.switch)
        .padding(.horizontal, 16).padding(.vertical, 12)
    }
}
