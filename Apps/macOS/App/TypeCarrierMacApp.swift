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
            CommandGroup(after: .textEditing) {
                Button("搜索") { coordinator.history.focusSearch() }
                    .keyboardShortcut("f")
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
        // Only as wide as what is drawn: room kept for a missing badge would push the mark left of
        // center in the menu bar's highlight.
        let size = NSSize(width: state.badgeLevel == nil ? 21 : 31, height: 16)
        let image = NSImage(size: size, flipped: false) { rect in
            // Opaque: a template uses only alpha, and labelColor is translucent, so it would look
            // dimmer than the badge and show where the shapes overlap.
            NSColor.black.setFill()
            NSColor.black.setStroke()
            drawTypeCarrierMenuBarMark()

            if let badgeLevel = state.badgeLevel {
                drawBadge(badgeLevel, in: NSRect(x: rect.maxX - 10, y: 0, width: 10, height: 10))
            }

            return true
        }
        image.isTemplate = true
        return image
    }

    /// The same shapes as `StatusLevel.symbolName`, with heavier strokes: the system symbols' marks
    /// are about 1pt thin at this size. The mark is cut out of the disc, with a 1pt gap around it.
    private static func drawBadge(_ level: StatusLevel, in rect: NSRect) {
        // The marks are laid out on an 11pt disc.
        let unit = rect.width / 11
        func point(_ x: CGFloat, _ y: CGFloat) -> NSPoint {
            NSPoint(x: rect.minX + x * unit, y: rect.minY + y * unit)
        }

        let mark = NSBezierPath()
        mark.lineWidth = 1.75 * unit
        mark.lineCapStyle = .round
        mark.lineJoinStyle = .round
        switch level {
        case .ok:
            mark.move(to: point(2.9, 5.4))
            mark.line(to: point(4.8, 3.4))
            mark.line(to: point(8.1, 7.6))
        case .warning:
            mark.move(to: point(5.5, 8.4))
            mark.line(to: point(5.5, 5.4))
            mark.move(to: point(5.5, 2.7))
            mark.line(to: point(5.5, 2.71))
        case .error:
            mark.move(to: point(3.6, 3.6))
            mark.line(to: point(7.4, 7.4))
            mark.move(to: point(3.6, 7.4))
            mark.line(to: point(7.4, 3.6))
        case .inProgress, .info:
            return
        }

        let context = NSGraphicsContext.current
        context?.compositingOperation = .clear
        NSBezierPath(ovalIn: rect.insetBy(dx: -1, dy: -1)).fill()
        context?.compositingOperation = .sourceOver
        NSBezierPath(ovalIn: rect).fill()
        context?.compositingOperation = .clear
        mark.stroke()
        context?.compositingOperation = .sourceOver
    }

    /// The logo redrawn for 16pt: fewer, thicker bars than the app icon, leaning toward the text
    /// cursor and ending in a dot. Shrinking the full mark leaves lines too thin to read.
    private static func drawTypeCarrierMenuBarMark() {
        let midY: CGFloat = 8
        let barWidth: CGFloat = 1.8
        let barHeights: [CGFloat] = [8.1, 14.4, 10.8, 6.8, 1.8]

        for (index, height) in barHeights.enumerated() {
            let x = 1.8 + CGFloat(index) * 3.15
            let reach = (height - barWidth) / 2
            guard reach > 0 else {
                NSBezierPath(ovalIn: NSRect(x: x - barWidth / 2, y: midY - barWidth / 2, width: barWidth, height: barWidth)).fill()
                continue
            }
            let bar = NSBezierPath()
            bar.move(to: NSPoint(x: x - reach / 4, y: midY - reach))
            bar.line(to: NSPoint(x: x + reach / 4, y: midY + reach))
            bar.lineWidth = barWidth
            bar.lineCapStyle = .round
            bar.stroke()
        }

        // The cursor sits on half points, so its edges stay sharp on Retina displays.
        for part in [
            NSRect(x: 17.5, y: 1.5, width: 2, height: 13),
            NSRect(x: 16, y: 12.5, width: 5, height: 2),
            NSRect(x: 16, y: 1.5, width: 5, height: 2)
        ] {
            NSBezierPath(roundedRect: part, xRadius: 1, yRadius: 1).fill()
        }
    }
}

private extension MenuBarStatusIconState {
    var badgeLevel: StatusLevel? {
        switch self {
        case .idle:
            return nil
        // The menu bar icon stays a single-color template, as the system expects; the badge
        // shape carries the level.
        case .connected:
            return .ok
        case .warning:
            return .warning
        case .error:
            return .error
        }
    }
}
