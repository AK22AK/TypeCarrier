#if DEBUG
import AppKit
import SwiftUI

/// Debug builds only: lets `script/capture_mac_screens.sh` open a page of the main window and
/// save it as a PNG, so visual changes can be checked without Screen Recording permission (an app
/// may always draw its own window).
///
/// Post the distributed notification `org.typecarrier.debug.capture` with the object
/// `"<page>[+<scenario>]|<absolute png path>"`, where page is `main`, `editing` (the selected
/// record), `filtered` (by the most used app), `pairing` (a made-up request)
/// or a `MainPage` raw value, and scenario a `DebugScenario` raw value (made-up state, nothing
/// persisted). Without a scenario the real state is shown. The page `targetPanel`
/// (`targetPanel+hover` with the close button) saves the floating target panel instead.
@MainActor
enum DebugScreenCapture {
    static let notification = Notification.Name("org.typecarrier.debug.capture")
    private static var observer: NSObjectProtocol?

    /// Object "allow" or "reject" answers the pending pairing request; "list:<path>" writes the
    /// paired devices (id, name, last connection) as JSON; "unpair:<deviceID>" removes one pairing,
    /// the same as its "移除" button.
    static let pairingNotification = Notification.Name("org.typecarrier.debug.pairing")
    private static var pairingObserver: NSObjectProtocol?

    static func install(coordinator: MacAppCoordinator) {
        pairingObserver = DistributedNotificationCenter.default().addObserver(forName: pairingNotification, object: nil, queue: .main) { note in
            let command = note.object as? String ?? ""
            MainActor.assumeIsolated {
                let receiver = coordinator.store.v2Receiver
                if command == "allow" {
                    receiver.confirmPendingPairing()
                } else if command.hasPrefix("list:") {
                    let rows = receiver.pairedDevices.map { device in
                        ["id": device.deviceID, "name": device.deviceName,
                         "lastConnected": device.lastConnectedAt.map { ISO8601DateFormatter().string(from: $0) } ?? ""]
                    }
                    let data = try? JSONSerialization.data(withJSONObject: rows, options: [.prettyPrinted])
                    try? data?.write(to: URL(fileURLWithPath: String(command.dropFirst(5))))
                } else if command.hasPrefix("unpair:") {
                    receiver.unpair(deviceID: String(command.dropFirst(7)))
                } else {
                    receiver.rejectPendingPairing()
                }
            }
        }
        observer = DistributedNotificationCenter.default().addObserver(forName: notification, object: nil, queue: .main) { note in
            guard let request = note.object as? String else { return }
            let parts = request.split(separator: "|", maxSplits: 1).map(String.init)
            guard parts.count == 2 else { return }
            let spec = parts[0].split(separator: "+").map(String.init)
            let scenario = spec.count > 1 ? DebugScenario(rawValue: spec[1]) : nil
            let path = parts[1]
            MainActor.assumeIsolated {
                if spec[0] == "targetPanel" {
                    DeliveryTargetPanelController.shared.captureForDebug(hovering: spec.count > 1, to: path)
                    return
                }
                coordinator.store.applyDebugScenario(scenario)
                let windowID: String
                if spec[0] == "pairing" {
                    windowID = MacAppCoordinator.pairingWindowID
                    coordinator.showSamplePairing()
                } else {
                    windowID = MacAppCoordinator.mainWindowID
                    coordinator.showMainWindow()
                    coordinator.recordEditor.discard()
                    coordinator.history.show(MainPage(rawValue: spec[0]) ?? .records)
                    if scenario == .pasteFailedRecord { coordinator.history.select(coordinator.history.records.first?.id) }
                    if spec[0] == "editing", let record = coordinator.history.selectedRecord { coordinator.recordEditor.begin(record) }
                    if spec[0] == "filtered", let option = coordinator.history.filterOptions.first { coordinator.history.selectFilter(option.filter) }
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                    MainActor.assumeIsolated {
                        guard let window = NSApp.windows.first(where: { $0.identifier?.rawValue == windowID }) else { return }
                        capture(window, to: path)
                    }
                }
            }
        }
    }

    /// The window server's picture of the window, which includes glass and the sidebar; an app may
    /// read its own windows without Screen Recording permission. The SDK no longer declares the
    /// function, so it is looked up. Falls back to drawing the views.
    private static func capture(_ window: NSWindow, to path: String) {
        typealias CreateImage = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
        let rep: NSBitmapImageRep
        if let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage"),
           let image = unsafeBitCast(symbol, to: CreateImage.self)(.null, 1 << 3, UInt32(window.windowNumber), 1 << 0)?.takeRetainedValue() {
            rep = NSBitmapImageRep(cgImage: image)
        } else {
            guard let view = window.contentView?.superview ?? window.contentView,
                  let drawn = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
            view.cacheDisplay(in: view.bounds, to: drawn)
            rep = drawn
        }
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }
}

/// Shows a made-up request in the pairing window, for screenshots.
@MainActor
final class DebugPairingSample: ObservableObject {
    static let shared = DebugPairingSample()
    @Published var isShown = false
}
#endif
