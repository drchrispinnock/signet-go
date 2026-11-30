import SwiftUI

/// The sheets the app can show. One at a time, as on the Mac.
enum Sheet: Identifiable, Hashable {
    case send, receive, staking, rename, forget, exportKey, rememberKey, createAccount, addAddress, importAccount, exportWallet, networks, settings, connectDApp, dappRequest, bridge
    case createMultisig, addMultisig, signMultisig, submitMultisig, baking, governance, proofOfPossession, connectLedger, faucet
    case scanQR, connectRemoteSigner, addAirGapAccount, moveAssets
    /// Transfer of `model.tokenOperation` / `model.domainOperation` (upstream keeps them on the model).
    case transferToken, transferDomain
    case nft(NFT)
    case nftOperation(NFTOperation)
    case nftDownload(NFTDownload)

    var id: String {
        switch self {
        case .nft(let nft): "nft:" + nft.id
        case .nftOperation(let op): "op:" + op.id
        case .nftDownload(let download): "download:" + download.id
        default: String(describing: self)
        }
    }
}

/// Welcome screen with no accounts, else the dashboard.
struct RootView: View {
    @Bindable var model: WalletViewModel
    var appLock: AppLock?
    @State private var sheet: Sheet?
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(Appearance.key) private var appearance: Appearance = .system
    @AppStorage(Disclaimer.key) private var showsDisclaimer = true
    @State private var disclaimerShown = false
    private let isTestHost = SignetApp.isTestHost
    @State private var reminders = DomainReminderService.shared
    @AppStorage(DomainReminderSettings.key) private var domainRemindersOn = true

    var body: some View {
        NavigationStack {
            Group {
                if model.wallets.isEmpty {
                    WelcomeView(model: model, sheet: $sheet)
                } else {
                    DashboardView(model: model, sheet: $sheet)
                }
            }
        }
        .sheet(item: $sheet, onDismiss: routeAfterDismiss) { sheet in
            NavigationStack {
                switch sheet {
                case .send:
                    if let sender = model.selectedWallet { SendSheet(model: model, sender: sender) }
                case .receive: ReceiveView(model: model)
                case .staking: StakingView(model: model)
                case .rename: RenameAccountView(model: model)
                case .forget: ForgetAccountView(model: model)
                case .exportKey: ExportKeyView(model: model)
                case .rememberKey: RememberKeyView(model: model)
                case .createAccount: CreateAccountView(model: model)
                case .addAddress: AddAddressView(model: model)
                case .importAccount: ImportAccountView(model: model)
                case .exportWallet: ExportWalletView(model: model)
                case .networks: NetworksView(model: model)
                case .settings: SettingsView(model: model)
                case .connectDApp: ConnectDAppView(model: model)
                case .bridge: BridgeView(model: model)
                // Expert mode: upstream's sheets, ported by scripts/port-views.py.
                case .createMultisig: CreateMultisigSheet(model: model)
                case .addMultisig: AddMultisigSheet(model: model)
                case .signMultisig: SignMultisigSheet(model: model)
                case .submitMultisig: SubmitMultisigSheet(model: model)
                case .baking: BakingSheet(model: model)
                case .governance: GovernanceSheet(model: model)
                case .proofOfPossession: ProofOfPossessionSheet(model: model)
                case .connectLedger: ConnectLedgerSheet(model: model)
                case .faucet: FaucetSheet(model: model)
                case .connectRemoteSigner: ConnectRemoteSignerSheet(model: model)
                case .moveAssets: MoveAssetsSheet(model: model)
                case .scanQR: ScanQRView(model: model)
                case .addAirGapAccount:
                    if let accounts = model.airGapImport, !accounts.isEmpty { AddAirGapAccountSheet(model: model, accounts: accounts) }
                case .transferToken:
                    if let token = model.tokenOperation { TransferTokenSheet(model: model, token: token) }
                case .transferDomain:
                    if let domain = model.domainOperation { TransferDomainSheet(model: model, domain: domain) }
                case .dappRequest:
                    if let request = model.dapps.current {
                        DAppRequestView(model: model, request: request).id(request.id)
                    }
                case .nft(let nft): NFTDetailView(model: model, nft: nft, next: $sheet)
                case .nftOperation(let operation): TransferNFTView(model: model, operation: operation)
                case .nftDownload(let download): DownloadNFTsView(download: download)
                }
            }
        }
        // dApp requests open by themselves, one sheet at a time: when another sheet is up they
        // wait for it to close (Connect closes itself when the first request arrives).
        .onChange(of: model.dapps.current?.id) { _, id in
            if id == nil, sheet == .dappRequest { sheet = nil }
            else if id != nil, sheet == nil { sheet = .dappRequest }
        }
        .onChange(of: sheet) { _, new in
            if new == nil, model.dapps.current != nil {
                Task { try? await Task.sleep(for: .milliseconds(400)); if sheet == nil, model.dapps.current != nil { sheet = .dappRequest } }
            }
        }
        // A signet:// pairing link opens Connect, which pairs with it.
        .onChange(of: model.pendingPairingCode) { _, code in
            if code != nil, sheet != .connectDApp { sheet = .connectDApp }
        }
        .preferredColorScheme(appearance.colorScheme)
        // Tezos Domains expiry reminders: at launch, then once a day while the app runs; the
        // alert waits until no sheet is up (upstream's rule: never on a half-finished operation).
        .task {
            guard !isTestHost else { return }
            while !Task.isCancelled {
                await checkDomainReminders()
                try? await Task.sleep(for: .seconds(24 * 3600))
            }
        }
        .onChange(of: domainRemindersOn) { Task { await checkDomainReminders() } }
        .alert(reminders.pending?.title ?? "", isPresented: Binding(
            get: { reminders.pending != nil && sheet == nil && !disclaimerShown },
            set: { if !$0 { reminders.pending = nil } }
        ), presenting: reminders.pending) { reminder in
            if let url = reminder.url {
                Button(reminder.button) { UIApplication.shared.open(url) }
            }
            Button("OK", role: .cancel) {}
        } message: { reminder in
            Text(reminder.message)
        }
        // Remembered passwords go when the device locks (as on the Mac when it sleeps or locks).
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.protectedDataWillBecomeUnavailableNotification)) { _ in
            model.forgetRememberedPassphrases()
        }
        .alert(Disclaimer.title, isPresented: $disclaimerShown) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(Disclaimer.message)
        }
        // The node lights poll only while the app is in front.
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                model.nodeMonitor.start(); model.l2Monitor.start()
            } else {
                model.nodeMonitor.stop(); model.l2Monitor.stop()
            }
        }
        .task {
            if !isTestHost { appLock?.start() }
            if showsDisclaimer, !isTestHost { disclaimerShown = true }
            model.nodeMonitor.start()
            model.l2Monitor.start()
            #if DEBUG
            // Screenshots: `simctl launch … -SignetGoActivityTab nfts` opens on that tab.
            if let tab = UserDefaults.standard.string(forKey: "SignetGoActivityTab"),
               let choice = WalletViewModel.ActivityTab.allCases.first(where: { String(describing: $0) == tab }) {
                model.activityTab = choice
            }
            #endif
            await model.refresh()
        }
    }

    /// After Scan QR code has gone, upstream's `routePendingScan` says which sheet comes next by
    /// its presentation flags; here that becomes the one `sheet`.
    private func routeAfterDismiss() {
        guard model.pendingScan != nil else {
            // What a closed sheet worked on (upstream clears these as its sheets close).
            model.airGapImport = nil
            model.tokenOperation = nil
            model.domainOperation = nil
            return
        }
        model.routePendingScan()
        if model.isPresentingConnectDApp { model.isPresentingConnectDApp = false; sheet = .connectDApp }
        else if model.isPresentingImportAccount { model.isPresentingImportAccount = false; sheet = .importAccount }
        else if model.isPresentingAddAddress { model.isPresentingAddAddress = false; sheet = .addAddress }
        else if model.isPresentingSend { model.isPresentingSend = false; sheet = .send }
        else if model.airGapImport != nil { sheet = .addAirGapAccount }
    }

    /// Looks up the names the user's accounts own, lists those due soon on the dashboard and
    /// queues any reminder now due (upstream's `SignetApp.checkDomainReminders`).
    private func checkDomainReminders() async {
        guard domainRemindersOn else { model.expiringDomains = []; return }
        guard let names = await model.ownedDomainNamesForReminders() else { return }
        let now = Date()
        model.expiringDomains = names.filter { DomainReminders.isDueSoon($0.expires, now: now) }.sorted { $0.expires < $1.expires }
        await reminders.deliverDue(names, now: now)
    }
}
