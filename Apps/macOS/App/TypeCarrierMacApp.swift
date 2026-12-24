import AppKit
import Darwin
import SwiftUI
import TypeCarrierCore

@main
struct TypeCarrierMacApp: App {
    @NSApplicationDelegateAdaptor(MacAppCoordinator.self) private var coordinator

    init() {
        if Self.activateExistingInstanceIfNeeded() {
            exit(0)
        }
    }

    var body: some Scene {
        Window("TypeCarrier", id: MacAppCoordinator.mainWindowID) {
            MainWindowView(coordinator: coordinator)
        }
        .defaultSize(width: 760, height: 520)
        .defaultLaunchBehavior(.suppressed)
        .restorationBehavior(.disabled)
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandGroup(replacing: .appSettings) {
                Button("设置…") { coordinator.show(.general) }
                    .keyboardShortcut(",")
            }
        }

        Window("配对请求", id: MacAppCoordinator.pairingWindowID) {
            PairingRequestWindow(receiver: coordinator.store.v2Receiver)
                .windowMinimizeBehavior(.disabled)
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentSize)
        .windowLevel(.floating)
        .defaultPosition(.center)
        .defaultLaunchBehavior(.suppressed)
        .restorationBehavior(.disabled)
        .commandsRemoved()

        MenuBarExtra(isInserted: .constant(true)) {
            MenuBarContentView(coordinator: coordinator)
        } label: {
            MenuBarStatusIcon(store: coordinator.store)
                .background(WindowActionsInstaller(coordinator: coordinator))
        }
        .menuBarExtraStyle(.menu)
    }

    private static func activateExistingInstanceIfNeeded() -> Bool {
        guard ProcessInfo.processInfo.environment["TYPECARRIER_ALLOW_MULTIPLE_INSTANCES"] != "1",
              let bundleIdentifier = Bundle.main.bundleIdentifier else {
            return false
        }

        let currentProcessIdentifier = getpid()
        let existingInstance = NSRunningApplication
            .runningApplications(withBundleIdentifier: bundleIdentifier)
            .first { application in
                application.processIdentifier != currentProcessIdentifier && !application.isTerminated
            }

        guard let existingInstance else {
            return false
        }

        existingInstance.activate(options: [.activateAllWindows, .activateIgnoringOtherApps])
        return true
    }
}

/// Hands the scene actions, which only views can read, to the coordinator.
private struct WindowActionsInstaller: View {
    let coordinator: MacAppCoordinator
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismissWindow) private var dismissWindow

    var body: some View {
        Color.clear
            .frame(width: 0, height: 0)
            .onAppear {
                coordinator.installWindowActions(.init(
                    openMain: { openWindow(id: MacAppCoordinator.mainWindowID) },
                    openPairing: { openWindow(id: MacAppCoordinator.pairingWindowID) },
                    dismissPairing: { dismissWindow(id: MacAppCoordinator.pairingWindowID) }
                ))
            }
    }
}

/// Tells the coordinator which NSWindow a scene got, once it has one.
struct WindowReporter: NSViewRepresentable {
    let onWindow: @MainActor (NSWindow) -> Void

    func makeNSView(context: Context) -> ReporterView {
        let view = ReporterView()
        view.onWindow = onWindow
        return view
    }

    func updateNSView(_ view: ReporterView, context: Context) {}

    final class ReporterView: NSView {
        var onWindow: (@MainActor (NSWindow) -> Void)?
        private var visibleObserver: NSObjectProtocol?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let visibleObserver { NotificationCenter.default.removeObserver(visibleObserver) }
            visibleObserver = nil
            guard let window else { return }
            onWindow?(window)
            // SwiftUI keeps a closed window's views, so a reopened window reports itself on key.
            visibleObserver = NotificationCenter.default.addObserver(forName: NSWindow.didBecomeKeyNotification, object: window, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, let window = self.window else { return }
                    self.onWindow?(window)
                }
            }
        }
    }
}

private struct MenuBarStatusIcon: View {
    @ObservedObject var store: MacCarrierStore

    var body: some View {
        Image(nsImage: Self.icons[state]!)
            .accessibilityLabel(accessibilityLabel)
    }

    /// The label re-renders on every store change; draw each of the three icons once.
    @MainActor private static let icons: [MenuBarStatusIconState: NSImage] = Dictionary(
        uniqueKeysWithValues: [MenuBarStatusIconState.idle, .connected, .warning, .error].map { ($0, NSImage.typeCarrierMenuBarStatusIcon(state: $0)) }
    )

    private var state: MenuBarStatusIconState {
        switch ReceiverManagementPresentation(summary: store.receiverStatusSummary, accessibilityTrusted: store.accessibilityTrusted).level {
        case .error: return .error
        case .warning: return .warning
        default: break
        }

        return store.receiverDisplayConnectionState.isConnected ? .connected : .idle
    }

    private var accessibilityLabel: String {
        if ReceiverManagementPresentation(summary: store.receiverStatusSummary, accessibilityTrusted: store.accessibilityTrusted).needsAttention {
            return "TypeCarrier 有待处理的问题"
        }

        return store.receiverDisplayConnectionState.isConnected ? "TypeCarrier 已连接" : "TypeCarrier 空闲"
    }
}

private enum MenuBarStatusIconState {
    case idle
    case connected
    case warning
    case error
}

private extension NSImage {
    static func typeCarrierMenuBarStatusIcon(state: MenuBarStatusIconState) -> NSImage {
        let size = NSSize(width: 28, height: 18)
        let image = NSImage(size: size, flipped: false) { rect in
            NSColor.labelColor.setFill()
            drawTypeCarrierMenuBarMark(in: NSRect(x: 0, y: 2, width: 23, height: 14))

            if let badgeSymbolName = state.badgeSymbolName,
               let badge = NSImage(
                systemSymbolName: badgeSymbolName,
                accessibilityDescription: nil
               )?.withSymbolConfiguration(.init(pointSize: 9.5, weight: .bold)) {
                badge.draw(
                    in: NSRect(x: rect.maxX - 10, y: 0, width: 10, height: 10),
                    from: .zero,
                    operation: .sourceOver,
                    fraction: 1
                )
            }

            return true
        }
        image.isTemplate = true
        return image
    }

    private static func drawTypeCarrierMenuBarMark(in rect: NSRect) {
        let unit = rect.width / 52
        let heightUnit = rect.height / 34
        let midY = rect.midY

        func x(_ value: CGFloat) -> CGFloat {
            rect.minX + value * unit
        }

        func capsule(centerX: CGFloat, centerY: CGFloat, width: CGFloat, height: CGFloat) {
            let path = NSBezierPath(
                roundedRect: NSRect(
                    x: centerX - width / 2,
                    y: centerY - height / 2,
                    width: width,
                    height: height
                ),
                xRadius: width / 2,
                yRadius: width / 2
            )
            path.fill()
        }

        let bars: [(x: CGFloat, height: CGFloat, width: CGFloat)] = [
            (4.8, 2.6, 2.3),
            (7.4, 5.0, 2.3),
            (10.2, 10.8, 2.4),
            (12.9, 20.6, 2.5),
            (15.2, 34.0, 2.7),
            (18.4, 31.2, 2.6),
            (21.7, 25.4, 2.5),
            (24.8, 19.2, 2.4),
            (27.7, 13.8, 2.2),
            (30.2, 9.2, 2.0),
            (32.4, 5.8, 1.9)
        ]

        for (index, bar) in bars.enumerated() {
            let width = max(bar.width * unit, 0.9)
            let height = max(bar.height * heightUnit, index == 0 ? width : 1.2)
            if index == 0 {
                NSBezierPath(
                    ovalIn: NSRect(
                        x: x(bar.x) - height / 2,
                        y: midY - height / 2,
                        width: height,
                        height: height
                    )
                ).fill()
            } else {
                capsule(centerX: x(bar.x), centerY: midY, width: width, height: height)
            }
        }

        let dots: [(x: CGFloat, size: CGFloat)] = [
            (34.8, 3.0),
            (36.8, 2.3),
            (38.7, 1.7),
            (40.4, 1.2),
            (42.0, 0.8)
        ]

        for dot in dots {
            let size = max(dot.size * unit * 0.52, 0.8)
            NSBezierPath(
                ovalIn: NSRect(
                    x: x(dot.x) - size / 2,
                    y: midY - size / 2,
                    width: size,
                    height: size
                )
            ).fill()
        }

        capsule(centerX: x(47), centerY: midY, width: 3.2 * unit, height: 10.6)
        capsule(centerX: x(47), centerY: midY + 5.3, width: 7.2 * unit, height: 2.2)
        capsule(centerX: x(47), centerY: midY - 5.3, width: 7.2 * unit, height: 2.2)
    }
}

private extension MenuBarStatusIconState {
    var badgeSymbolName: String? {
        switch self {
        case .idle:
            return nil
        // The menu bar icon stays a single-color template, as the system expects; the badge
        // shape carries the level.
        case .connected:
            return StatusLevel.ok.symbolName
        case .warning:
            return StatusLevel.warning.symbolName
        case .error:
            return StatusLevel.error.symbolName
        }
    }
}
