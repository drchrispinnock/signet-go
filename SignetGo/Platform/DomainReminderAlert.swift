import UIKit

/// Off the Mac, upstream's `DomainReminderService` keeps the rules and wording and asks the
/// port for two things: to wait until the main window is free (`freeMainWindow`) and to show
/// the alert (`present`). Here that is a `UIAlertController` on the app's main window, once
/// nothing is presented on it (no sheet, no other alert), so a reminder never lands on a
/// half-finished operation; Settings' test reminder (`onTop`) goes over whatever is up.
extension DomainReminderService {
    /// Waits, checking every few seconds, until nothing is presented on the main window;
    /// `false` if the task is cancelled first.
    static func freeMainWindow() async -> Bool {
        while !Task.isCancelled {
            if let root = mainRoot(), root.presentedViewController == nil { return true }
            try? await Task.sleep(for: .seconds(3))
        }
        return false
    }

    /// Shows `alert` and returns once it is answered: the first button opens Tezos Domains.
    static func present(_ alert: Alert, onTop: Bool) async {
        guard var host = mainRoot() else { return }
        if onTop { while let presented = host.presentedViewController { host = presented } }
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            let controller = UIAlertController(title: alert.title, message: alert.message, preferredStyle: .alert)
            if let url = alert.url {
                controller.addAction(UIAlertAction(title: alert.firstButton, style: .default) { _ in
                    UIApplication.shared.open(url)
                    continuation.resume()
                })
            }
            let ok = UIAlertAction(title: "OK", style: .cancel) { _ in continuation.resume() }
            controller.addAction(ok)
            controller.preferredAction = ok
            host.present(controller, animated: true)
        }
    }

    /// The root of the app's own window: not the app lock's or the AirGap panel's, which sit
    /// above it at alert levels.
    private static func mainRoot() -> UIViewController? {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first { $0.windowLevel == .normal && !$0.isHidden }?
            .rootViewController
    }
}
