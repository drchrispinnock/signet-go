import LocalAuthentication
import SwiftUI

/// Preferences kept in UserDefaults (never secrets).
enum AppSettings {
    static let showsTestNetworksKey = "showsTestNetworks"
    /// Multisig, baking, governance and proofs of possession in the menu.
    static let expertModeKey = "expertMode"
}

/// Light, dark, or follow the system (upstream's `Appearance`, applied with
/// `preferredColorScheme` instead of `NSApp.appearance`).
enum Appearance: String, CaseIterable, Identifiable {
    case system, light, dark
    static let key = "appearance"
    var id: String { rawValue }
    var title: String {
        switch self {
        case .system: "System"
        case .light: "Light"
        case .dark: "Dark"
        }
    }
    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

/// The launch warning, shown once per launch until turned off in Settings. iOS apps do not
/// quit themselves, so there is only OK.
enum Disclaimer {
    static let key = "showsDisclaimer"
    static let title = "⚠️ Signet Go - Warning"
    static let message = "Signet Go is very new software and should be used with care. Protect your keys with a password, and export your wallet.\n\nYou can turn off this warning in Settings."
}

struct SettingsView: View {
    @Bindable var model: WalletViewModel
    @Environment(\.dismiss) private var dismiss
    @AppStorage(Appearance.key) private var appearance: Appearance = .system
    @AppStorage(Disclaimer.key) private var showsDisclaimer = true
    @AppStorage(AppSettings.showsTestNetworksKey) private var showsTestNetworks = true
    @AppStorage(AppSettings.expertModeKey) private var expertMode = false
    @State private var verboseDAppLog = DeveloperSettings.dappDiagnosticsArmed
    @AppStorage(AppLock.enabledKey) private var appLockEnabled = true
    @AppStorage(AppLock.graceKey) private var appLockGrace = AppLock.defaultGrace
    @State private var lockError: String?
    @AppStorage(PasswordCacheSettings.key) private var passwordMinutes = 0
    @AppStorage(DomainReminderSettings.key) private var domainReminders = true
    @State private var testReminderNote: String?
    @AppStorage(Layer2Branding.key) private var layer2Branding: Layer2Branding = .etherlink
    @AppStorage(ConsolidatedBalances.key) private var consolidatedBalances = false
    @AppStorage(LayerMarks.key) private var layerMarks: LayerMarks = .logos

    private var version: String {
        let info = Bundle.main.infoDictionary
        let short = "\(info?["CFBundleShortVersionString"] as? String ?? "?") (\(info?["CFBundleVersion"] as? String ?? "?"))"
        guard let describe = info?["SignetGitDescribe"] as? String, describe != info?["CFBundleShortVersionString"] as? String else { return short }
        return short + " · " + describe
    }

    static func graceTitle(_ seconds: TimeInterval) -> String {
        switch seconds {
        case 0: "Immediately"
        case 60: "After 1 minute"
        default: "After \(Int(seconds / 60)) minutes"
        }
    }

    /// Turning the lock off needs the device owner, or anyone holding the unlocked phone could.
    private func turnLockOff() {
        lockError = nil
        Task {
            do {
                if try await AppLock.authenticate(reason: "Turn off the lock for Signet Go") { appLockEnabled = false }
            } catch let error as LAError where error.code == .userCancel || error.code == .systemCancel {
            } catch {
                lockError = error.localizedDescription
            }
        }
    }

    var body: some View {
        Form {
            appearanceSection
            securitySection
            passwordsSection
            notificationsSection
            Section {
                Toggle("Show test networks", isOn: $showsTestNetworks)
            } footer: {
                Text("Shadownet, Bakingnet and the other test networks hold test tez only.")
            }
            Section {
                Toggle("Expert mode", isOn: $expertMode)
            } footer: {
                Text("Adds multisig contracts, baking, governance and proofs of possession to the menu.")
            }
            experimentalSection
            Section {
                Toggle("Verbose dApp log on the next launch", isOn: $verboseDAppLog)
                    .onChange(of: verboseDAppLog) { _, on in DeveloperSettings.dappDiagnosticsArmed = on }
            } header: {
                Text("Developer")
            } footer: {
                Text("Records the dApp connection's diagnostics in the bridge log for one launch. The log never holds keys or message bodies.")
            }
            Section("About") {
                LabeledContent("Version", value: version)
                LabeledContent("Wallet", value: "\(model.wallets.filter { !$0.isSessionOnly }.count) accounts")
                Link("Signet Website", destination: SignetApp.websiteURL)
                Link("Signet on GitHub", destination: URL(string: "https://github.com/drchrispinnock/signet")!)
            }
        }
        // Changing the time forgets what is remembered, as upstream does.
        .onChange(of: passwordMinutes) { model.forgetRememberedPassphrases() }
        // The dashboard redraws under the new name and logo.
        .onChange(of: layer2Branding) { Task { await model.refresh() } }
        .onChange(of: consolidatedBalances) { Task { await model.refresh() } }
        .navigationTitle("Settings")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
    }

    private var appearanceSection: some View {
        Section("Appearance") {
            Picker("Appearance", selection: $appearance) {
                ForEach(Appearance.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            Toggle("Warning at launch", isOn: $showsDisclaimer)
        }
    }

    private var securitySection: some View {
        Section {
            if AppLock.isAvailable {
                Toggle("Require \(AppLock.methodName)", isOn: Binding(
                    get: { appLockEnabled },
                    set: { on in on ? (appLockEnabled = true) : turnLockOff() }
                ))
                if appLockEnabled {
                    Picker("Lock", selection: $appLockGrace) {
                        ForEach(AppLock.graceChoices, id: \.self) { Text(Self.graceTitle($0)).tag($0) }
                    }
                }
            } else {
                Text("Set a passcode on this iPhone to lock Signet Go.").foregroundStyle(.secondary)
            }
            if let lockError { Text(lockError).font(.footnote).foregroundStyle(.red) }
        } header: {
            Text("Security")
        } footer: {
            Text("Asked when Signet Go opens and when you come back to it. Spending keys keep their own passwords as well.")
        }
    }

    // MARK: Upstream's newer sections

    /// How long a wallet password, once typed and found to be right, is remembered.
    private var passwordsSection: some View {
        Section {
            Stepper(value: Binding(get: { passwordMinutes }, set: { passwordMinutes = min(max($0, PasswordCacheSettings.range.lowerBound), PasswordCacheSettings.range.upperBound) }),
                    in: PasswordCacheSettings.range) {
                LabeledContent("Remember passwords", value: passwordMinutes == 0 ? "Never" : passwordMinutes == 1 ? "1 minute" : "\(passwordMinutes) minutes")
            }
            Button("Forget remembered passwords") { model.forgetRememberedPassphrases() }
        } header: {
            Text("Passwords")
        } footer: {
            Text(passwordMinutes == 0
                 ? "Every operation from an encrypted account asks for its password."
                 : "Once you type an account's password and it opens the key, Signet Go keeps it in memory for \(passwordMinutes) minute\(passwordMinutes == 1 ? "" : "s") and does not ask again. It is never written to disk, and it is forgotten when the time is up, when the iPhone locks, or when Signet Go quits. Exporting a key and forgetting an account always ask.")
        }
    }

    private var notificationsSection: some View {
        Section {
            Toggle("Remind me before my Tezos Domains names expire", isOn: $domainReminders)
            if domainReminders, !SignetApp.isTestHost {
                Button("Show a test reminder") { Task { await sendTestReminder() } }
                if let testReminderNote { Text(testReminderNote).font(.footnote).foregroundStyle(.secondary) }
            }
        } header: {
            Text("Notifications")
        } footer: {
            Text(domainReminders
                 ? "Signet Go reminds you 2 months, 1 month, 2 weeks and 1 week before a name one of your accounts owns expires, then every day for the last week. It checks when it starts and once a day while it runs: a reminder that is due appears as an alert, with Renew to open the name on Tezos Domains, and the name stays on the dashboard until it is renewed. Nothing reaches you while Signet Go is closed."
                 : "No reminders about Tezos Domains names.")
        }
    }

    private func sendTestReminder() async {
        testReminderNote = "Looking up your names…"
        guard let names = await model.ownedDomainNamesForReminders() else { testReminderNote = "Tezos Domains could not be read."; return }
        guard !names.isEmpty else { testReminderNote = "None of your accounts owns a Tezos Domains name."; return }
        testReminderNote = await DomainReminderService.shared.showTest(names)
            ? "The reminder appears when you close Settings."
            : "None of your names is still current."
    }

    /// Features being tried out; each says what it changes.
    private var experimentalSection: some View {
        Section {
            Picker("Layer 2 branding", selection: $layer2Branding) {
                ForEach(Layer2Branding.allCases) { Text($0.name).tag($0) }
            }
            Picker("Layer marks", selection: $layerMarks) {
                ForEach(LayerMarks.allCases) { Text($0.title).tag($0) }
            }
            Toggle("Consolidated balances", isOn: $consolidatedBalances)
        } header: {
            Text("Experimental Features")
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                Text(layer2Branding == .tezosX
                     ? "The Layer 2 is called Tezos X throughout Signet Go and shown with the Tezos X logo. Only the name and logo change: nodes, contracts and accounts are the same."
                     : "The Layer 2 is called Etherlink, with Etherlink's logo.")
                Text(layerMarks == .logos
                     ? "The Activity, Tokens, NFTs and Domains tabs mark Tezos and \(Brand.l2) with their small logos."
                     : "The Activity, Tokens, NFTs and Domains tabs mark Tezos and \(Brand.l2) as L1 and L2.")
                Text(consolidatedBalances
                     ? "The dashboard shows one tez balance: everything the account holds on Tezos and \(Brand.l2). Expand it to see spendable, staked and \(Brand.l2) separately."
                     : "Tez and \(Brand.l2) balances each have their own row.")
            }
        }
    }
}
