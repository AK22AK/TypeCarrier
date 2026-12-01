#if DEBUG
import AppKit
import SwiftUI

/// Debug builds only: lets `script/capture_mac_screens.sh` open a page of the main window and
/// save it as a PNG, so visual changes can be checked without Screen Recording permission (an app
/// may always draw its own window).
///
/// Post the distributed notification `org.typecarrier.debug.capture` with the object
/// `"<page>[+<scenario>]|<absolute png path>"`, where page is a `MacManagementPage` raw value and
/// scenario a `DebugScenario` raw value (made-up state, nothing persisted). Without a scenario the
/// real state is shown. The page `targetPanel` (`targetPanel+hover` with the close button) saves
/// the floating target panel instead.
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
            let page = MacManagementPage(rawValue: spec[0])
            let scenario = spec.count > 1 ? DebugScenario(rawValue: spec[1]) : nil
            let path = parts[1]
            MainActor.assumeIsolated {
                if spec[0] == "targetPanel" {
                    DeliveryTargetPanelController.shared.captureForDebug(hovering: spec.count > 1, to: path)
                    return
                }
                coordinator.store.applyDebugScenario(scenario)
                coordinator.showMainWindow(page: page)
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                    MainActor.assumeIsolated { capture(to: path) }
                }
            }
        }
    }

    private static func capture(to path: String) {
        guard let window = NSApp.windows.first(where: { $0.identifier?.rawValue == MacAppCoordinator.mainWindowID }),
              let view = window.contentView?.superview ?? window.contentView,
              let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }
}
#endif
