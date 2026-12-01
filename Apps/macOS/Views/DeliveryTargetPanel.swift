#if DEBUG
import AppKit
import SwiftUI
import TypeCarrierCore

/// Debug-only floating panel that shows the current delivery target without taking focus, so the
/// inspector can be checked by clicking around other apps. Each change is also appended to
/// ~/Library/Logs/TypeCarrier/delivery-target.jsonl (no text content).
///
/// Toggle it on the function test page, or launch with TYPECARRIER_TARGET_PANEL=1.
@MainActor
final class DeliveryTargetPanelController: ObservableObject {
    static let shared = DeliveryTargetPanelController()

    @Published private(set) var isShown = false
    @Published private(set) var reading: DeliveryTargetInspector.Reading?

    private let inspector = DeliveryTargetInspector()
    private var panel: NSPanel?
    private var timer: Timer?
    private let logURL: URL = {
        let directory = FileManager.default.homeDirectoryForCurrentUser
            .appending(path: "Library/Logs/TypeCarrier", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory.appending(path: "delivery-target.jsonl")
    }()

    static func installIfRequested() {
        if ProcessInfo.processInfo.environment["TYPECARRIER_TARGET_PANEL"] == "1" {
            shared.setShown(true)
        }
    }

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
            panel?.orderOut(nil)
        }
    }

    private func refresh() {
        let next = inspector.read()
        guard next != reading else { return }
        reading = next
        log(next)
    }

    private func showPanel() {
        if panel == nil {
            let panel = NonActivatingPanel(
                contentRect: NSRect(x: 0, y: 0, width: 260, height: 58),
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
            panel.contentView = NSHostingView(rootView: DeliveryTargetPanelView(controller: self))
            if let screen = NSScreen.main {
                let frame = screen.visibleFrame
                panel.setFrameOrigin(NSPoint(x: frame.maxX - 276, y: frame.maxY - 74))
            }
            self.panel = panel
        }
        panel?.orderFrontRegardless()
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
}

/// Never becomes key, so clicking or dragging it leaves the focus where it was.
private final class NonActivatingPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

private struct DeliveryTargetPanelView: View {
    @ObservedObject var controller: DeliveryTargetPanelController

    var body: some View {
        HStack(spacing: 8) {
            if let reading = controller.reading {
                StatusMark(level(reading), size: 14)
                    .frame(width: 16)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title(reading))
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
        .frame(width: 260, height: 58)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
    }

    private func title(_ reading: DeliveryTargetInspector.Reading) -> String {
        let state: String = if reading.isWarmingUp {
            "正在读取"
        } else {
            switch reading.target.state {
            case .editable: "可输入"
            case .notEditable: "不在输入框"
            case .secureField: "密码框"
            case .locked: "屏幕已锁定"
            case .unknown: "无法判断"
            }
        }
        guard let app = reading.target.appName else { return state }
        return "\(state) · \(app)"
    }

    private func level(_ reading: DeliveryTargetInspector.Reading) -> StatusLevel {
        if reading.isWarmingUp { return .inProgress }
        return switch reading.target.state {
        case .editable: .ok
        case .notEditable, .secureField, .locked: .warning
        case .unknown: .info
        }
    }

    private func detail(_ facts: DeliveryTargetFacts) -> String {
        var parts = [facts.engine == .chromium ? "Chromium" : "原生", facts.role ?? "无焦点"]
        if let subrole = facts.subrole { parts.append(subrole) }
        if facts.hasEditableAncestor { parts.append("可编辑祖先") }
        return parts.joined(separator: " · ")
    }
}
#endif
