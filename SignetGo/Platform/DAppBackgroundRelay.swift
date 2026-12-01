import Observation
import UIKit
@preconcurrency import UserNotifications

/// Keeps the dApp relay listening for a short while after Signet Go leaves the foreground, and
/// says when a request arrives meanwhile.
///
/// On an iPhone the dApp is usually in Safari on the same phone: after a pairing link opens
/// Signet Go, the dApp can only send its request once the user is back in the browser, and by
/// then Signet Go would be suspended. So when Signet Go goes to the background while Octez
/// Connect runs, it asks iOS for the usual background time (about 30 seconds); a request that
/// arrives then is announced by a local notification, which opens Signet Go on the request
/// (`RootView` shows it). Only the dApp's name and the kind of request are in the notification,
/// never an address, amount or payload. Notification permission is asked for the first time a
/// pairing link opens the app (`requestPermission`). Never used under the test host.
@MainActor
final class DAppBackgroundRelay {
    private let model: WalletViewModel
    private var task: UIBackgroundTaskIdentifier = .invalid
    private var observers: [NSObjectProtocol] = []
    private var announced: Set<String> = []

    init(model: WalletViewModel) {
        self.model = model
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.enteredBackground() }
        })
        observers.append(center.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.becameActive() }
        })
        watchRequests()
    }

    /// Asks once whether Signet Go may show notifications; called when a pairing link arrives.
    static func requestPermission() {
        Task {
            let center = UNUserNotificationCenter.current()
            guard await center.notificationSettings().authorizationStatus == .notDetermined else { return }
            _ = try? await center.requestAuthorization(options: [.alert, .sound])
        }
    }

    private func enteredBackground() {
        guard model.dapps.isStarted, task == .invalid else { return }
        task = UIApplication.shared.beginBackgroundTask(withName: "Octez Connect relay") { [weak self] in
            MainActor.assumeIsolated { self?.endTask() }
        }
    }

    private func becameActive() {
        endTask()
        announced = []
        UNUserNotificationCenter.current().removeAllDeliveredNotifications()
    }

    private func endTask() {
        guard task != .invalid else { return }
        UIApplication.shared.endBackgroundTask(task)
        task = .invalid
    }

    /// Re-arms after every change of the request queue.
    private func watchRequests() {
        withObservationTracking {
            _ = model.dapps.current?.id
        } onChange: { [weak self] in
            Task { @MainActor in
                self?.announceIfInBackground()
                self?.watchRequests()
            }
        }
    }

    private func announceIfInBackground() {
        guard UIApplication.shared.applicationState != .active, let request = model.dapps.current,
              !announced.contains(request.id) else { return }
        announced.insert(request.id)
        let content = UNMutableNotificationContent()
        let name = request.app.name
        switch request {
        case .permission: content.title = "\(name) wants to connect"
        case .operation: content.title = "\(name) asks you to approve an operation"
        case .signPayload: content.title = "\(name) asks you to sign a message"
        case .unsupported: content.title = "\(name) sent a request"
        }
        content.body = "Tap to review it in Signet Go."
        content.sound = .default
        let notification = UNNotificationRequest(identifier: "dapp-\(request.id)", content: content, trigger: nil)
        UNUserNotificationCenter.current().add(notification)
    }
}
