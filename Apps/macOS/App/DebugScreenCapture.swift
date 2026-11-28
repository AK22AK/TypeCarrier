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
/// real state is shown.
@MainActor
enum DebugScreenCapture {
    static let notification = Notification.Name("org.typecarrier.debug.capture")
    private static var observer: NSObjectProtocol?

    /// Object "allow" or "reject": answers the pending pairing request, for scripted pairing.
    static let pairingNotification = Notification.Name("org.typecarrier.debug.pairing")
    private static var pairingObserver: NSObjectProtocol?

    static func install(coordinator: MacAppCoordinator) {
        pairingObserver = DistributedNotificationCenter.default().addObserver(forName: pairingNotification, object: nil, queue: .main) { note in
            let allow = (note.object as? String) == "allow"
            MainActor.assumeIsolated {
                let receiver = coordinator.store.v2Receiver
                if allow { receiver.confirmPendingPairing() } else { receiver.rejectPendingPairing() }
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
