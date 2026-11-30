import Foundation
import Observation

/// Settings > Notifications: whether Signet reminds the user before a Tezos Domains name one
/// of their accounts owns expires. On by default; in UserDefaults. (Upstream's, unchanged.)
enum DomainReminderSettings {
    static let key = "domainExpiryReminders"
    static let shownKey = "domainExpiryRemindersShown"

    static func isOn(_ defaults: UserDefaults = .standard) -> Bool { defaults.object(forKey: key) as? Bool ?? true }
}

/// Upstream's `DomainReminderService` without `NSAlert`: the same rules (`DomainReminders`, the
/// shown ids in UserDefaults), but a due reminder is published as `pending`, which `RootView`
/// shows as an alert once no sheet is up. Nothing is scheduled and no notification permission
/// is asked for, as upstream decided. Never used under the test host.
@MainActor
@Observable
final class DomainReminderService {
    /// One name to remind about: what it is called, when it expires, and whose it is.
    struct OwnedName: Sendable, Hashable, Identifiable {
        let name: String
        let expires: Date
        let owner: String
        var id: String { name }
    }

    /// What the alert says, and the page Renew opens.
    struct Alert: Identifiable, Equatable {
        let id = UUID()
        let title: String
        let message: String
        let button: String
        let url: URL?
    }

    /// The one the app uses (never under the test host).
    static let shared = DomainReminderService()

    /// The alert waiting to be shown; `RootView` clears it when it is dismissed.
    var pending: Alert?

    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// The reminders now due for `names` and not shown before (the latest one per name).
    func due(_ names: [OwnedName], now: Date = Date()) -> [DomainReminders.Reminder] {
        guard DomainReminderSettings.isOn(defaults), !names.isEmpty else { return [] }
        let shown = Set(defaults.stringArray(forKey: DomainReminderSettings.shownKey) ?? [])
        return DomainReminders.plan(names.map { ($0.name, $0.expires) }, shown: shown, now: now).overdue
    }

    /// Records `reminders` as shown, keeping the record to names still owned.
    func markShown(_ reminders: [DomainReminders.Reminder], owned names: [OwnedName]) {
        var shown = Set(defaults.stringArray(forKey: DomainReminderSettings.shownKey) ?? [])
        shown.formUnion(reminders.map(\.id))
        let live = Set(names.map(\.name))
        defaults.set(Array(shown.filter { id in live.contains { id.hasPrefix("domain-expiry|\($0)|") } }.sorted().suffix(500)),
                     forKey: DomainReminderSettings.shownKey)
    }

    /// Queues the reminders now due for `names` and not shown before, in one alert, once.
    func deliverDue(_ names: [OwnedName], now: Date = Date()) async {
        let reminders = due(names, now: now)
        guard !reminders.isEmpty, pending == nil else { return }
        markShown(reminders, owned: names)
        pending = Self.alert(reminders, names: names)
    }

    /// Shows the alert for the soonest-expiring name now, as a test. `false` with no name.
    func showTest(_ names: [OwnedName], now: Date = Date()) async -> Bool {
        guard let soonest = names.filter({ $0.expires > now }).min(by: { $0.expires < $1.expires }) else { return false }
        let all = DomainReminders.reminders(name: soonest.name, expires: soonest.expires)
        guard let reminder = all.first(where: { $0.due > now }) ?? all.last else { return false }
        let alert = Self.alert([reminder], names: [soonest])
        pending = Alert(title: "Test: " + alert.title, message: alert.message, button: alert.button, url: alert.url)
        return true
    }

    private static func alert(_ reminders: [DomainReminders.Reminder], names: [OwnedName]) -> Alert {
        let owners = Dictionary(names.map { ($0.name, $0.owner) }, uniquingKeysWith: { first, _ in first })
        if reminders.count == 1, let reminder = reminders.first {
            return Alert(title: reminder.title, message: reminder.body(owner: owners[reminder.name] ?? ""), button: "Renew…",
                         url: URL(string: "https://app.tezos.domains/domain/\(reminder.name)"))
        }
        let sorted = reminders.sorted { $0.expires < $1.expires }
        let lines = sorted.map { "\($0.name) expires \($0.lead.phrase) (\($0.expires.formatted(date: .abbreviated, time: .omitted)), \(owners[$0.name] ?? ""))" }
        return Alert(title: "\(sorted.count) of your Tezos Domains names expire soon",
                     message: lines.joined(separator: "\n") + "\n\nRenew them on Tezos Domains to keep them.",
                     button: "Open Tezos Domains", url: URL(string: "https://app.tezos.domains/"))
    }
}
