import SwiftUI

/// The selected account: who it is, what it can do, what it holds and what it did.
struct DashboardView: View {
    @Bindable var model: WalletViewModel
    @Binding var sheet: Sheet?
    @AppStorage(AppSettings.expertModeKey) private var expertMode = false
    /// Settings > Experimental: one tez row holding Tezos and Layer 2 together.
    @AppStorage(ConsolidatedBalances.key) private var consolidates = false

    var body: some View {
        List {
            Section {
                AccountHeaderView(model: model)
                ActionButtonsView(model: model, sheet: $sheet)
                    .listRowSeparator(.hidden)
            }
            if !model.expiringDomains.isEmpty, !model.expiringDomainsDismissed {
                Section {
                    ExpiringDomainsNotice(model: model)
                        .listRowBackground(Color.orange.opacity(0.1))
                }
            }
            if model.accountNotOnChain {
                Section { AccountNotOnChainView(model: model) }
            } else {
                Section {
                    ForEach(consolidates ? AssetBalance.consolidated(model.assets) : model.assets) { AssetRowView(asset: $0) }
                    if let wallet = model.selectedWallet {
                        DelegateRowView(model: model) {
                            if wallet.address.isContract {
                                // A contract delegates through its signers: Sign multisig on this contract.
                                model.signMultisigPreset = .init(contract: MultisigContract(alias: wallet.alias, address: wallet.address), delegating: true)
                                sheet = .signMultisig
                            } else {
                                sheet = .staking
                            }
                        }
                    }
                }
            }
            Section {
                // Domains only where Tezos Domains exists (Mainnet).
                Picker("Activity", selection: Binding(get: { model.shownActivityTab }, set: { model.activityTab = $0 })) {
                    ForEach(model.activityTabs, id: \.self) { tab in
                        switch tab {
                        case .transactions: Text("Activity").tag(tab)
                        case .assets: Text("Tokens").tag(tab)
                        case .nfts: Text("NFTs").tag(tab)
                        case .domains: Text("Domains").tag(tab)
                        }
                    }
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
                if model.filtersLayers, model.shownActivityTab != .domains {
                    LayerToggles(shown: $model.shownLayers, layer2Name: model.network.l2Name)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
                }
                switch model.shownActivityTab {
                case .nfts:
                    NFTGridSection(model: model, sheet: $sheet)
                case .transactions:
                    if model.visibleTransactions.isEmpty {
                        Text(model.isLoading ? "Loading…" : "No transactions yet.").foregroundStyle(.secondary)
                    }
                    ForEach(model.visibleTransactions) { TransactionRowView(model: model, transaction: $0) }
                case .assets:
                    if model.visibleTokens.isEmpty {
                        Text(model.isLoading ? "Loading…" : "No tokens.").foregroundStyle(.secondary)
                    }
                    PortfolioStateNote(state: model.portfolioState)
                    ForEach(model.visibleTokens) { token in
                        AssetRowView(asset: token)
                            .contextMenu {
                                if model.canTransferToken(token) {
                                    Button("Transfer…", systemImage: "arrow.right.circle") {
                                        model.tokenOperation = token
                                        sheet = .transferToken
                                    }
                                }
                                if case .token(let contract, _) = token.kind {
                                    Button("Copy contract address", systemImage: "doc.on.doc") { UIPasteboard.general.string = contract }
                                }
                            }
                    }
                case .domains:
                    DomainListSection(model: model, sheet: $sheet)
                }
            }
            if let error = model.errorMessage {
                Section { Text(error).foregroundStyle(.red) }
            }
            Section {
                Button { sheet = .networks } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "network")
                        Text(model.network.name)
                        if !model.network.isMainnet { BadgeLabel(text: "Test network") }
                    }
                    .font(.footnote)
                }
                NodeStatusRow(monitor: model.nodeMonitor, label: "Layer 1")
                if model.network.hasL2 { NodeStatusRow(monitor: model.l2Monitor, label: "Layer 2") }
            }
        }
        .navigationTitle(model.selectedWallet?.alias ?? "Signet Go")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                AccountSwitcher(model: model)
            }
            // Scan QR code, beside the menu: pairing codes, addresses, keys, AirGap Vault.
            ToolbarItem(placement: .topBarTrailing) {
                Button { sheet = .scanQR } label: { Image(systemName: "qrcode.viewfinder") }
                    .accessibilityLabel("Scan QR code")
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    if model.selectedWallet != nil {
                        Section(model.selectedWallet?.alias ?? "") {
                            Button("Rename…", systemImage: "pencil") { sheet = .rename }
                            if model.canExportSelectedKey {
                                Button("Export secret key…", systemImage: "key.viewfinder") { sheet = .exportKey }
                            }
                            if model.canRememberSelectedKey {
                                Button("Remember key…", systemImage: "square.and.arrow.down") { sheet = .rememberKey }
                            }
                            Button("Forget…", systemImage: "trash", role: .destructive) { sheet = .forget }
                        }
                    }
                    Button("Create account…", systemImage: "plus") { sheet = .createAccount }
                    Button("Import account…", systemImage: "key") { sheet = .importAccount }
                    Button("Connect Ledger…", systemImage: "lock.rectangle.stack") { sheet = .connectLedger }
                    Button("Connect remote signer…", systemImage: "server.rack") { sheet = .connectRemoteSigner }
                    Button("Scan QR code…", systemImage: "qrcode.viewfinder") { sheet = .scanQR }
                    Button("Watch an address…", systemImage: "eye") { sheet = .addAddress }
                    Button("Export wallet…", systemImage: "square.and.arrow.up") { sheet = .exportWallet }
                    Divider()
                    Button("dApps…", systemImage: "app.connected.to.app.below.fill") { sheet = .connectDApp }
                    if model.canBridge {
                        Button("Bridge…", systemImage: "arrow.left.arrow.right") { sheet = .bridge }
                    }
                    Button("Move assets…", systemImage: "shippingbox") { sheet = .moveAssets }
                        .disabled(!model.canMoveAssets)
                    if expertMode {
                        Section("Expert") {
                            if model.canProveSelectedKey {
                                Button("Proof of possession…", systemImage: "checkmark.seal") { sheet = .proofOfPossession }
                            }
                            Menu("Multisig", systemImage: "person.3") {
                                Button("Create multisig…") { sheet = .createMultisig }
                                Button("Add multisig…") { sheet = .addMultisig }
                                Button("Sign multisig transaction…") { sheet = .signMultisig }
                                Button("Submit multisig transaction…") { sheet = .submitMultisig }
                            }
                            Button("Baking…", systemImage: "frying.pan") { sheet = .baking }
                            if model.canGovern {
                                Button("Governance…", systemImage: "checkmark.bubble") { sheet = .governance }
                            }
                        }
                    }
                    Divider()
                    Button("Networks…", systemImage: "network") { sheet = .networks }
                    Button("Settings…", systemImage: "gear") { sheet = .settings }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
        .refreshable { await model.refresh() }
    }
}

/// The account list as a menu: ours first, then the address book.
struct AccountSwitcher: View {
    @Bindable var model: WalletViewModel

    var body: some View {
        Menu {
            let owned = model.wallets.filter { $0.keyKind != .none }
            let watched = model.wallets.filter { $0.keyKind == .none && !$0.address.isContract }
            let contracts = model.wallets.filter { $0.address.isContract }
            if !owned.isEmpty {
                Section("My accounts") { ForEach(owned) { item($0) } }
            }
            if !contracts.isEmpty {
                Section("Contracts") { ForEach(contracts) { item($0) } }
            }
            if !watched.isEmpty {
                Section("Address book") { ForEach(watched) { item($0) } }
            }
        } label: {
            Image(systemName: "person.crop.circle")
        }
        .accessibilityLabel("Switch account")
    }

    private func item(_ wallet: Wallet) -> some View {
        Button {
            model.select(wallet)
            Task { await model.refresh() }
        } label: {
            if wallet.id == model.selectedWallet?.id {
                Label(wallet.alias, systemImage: "checkmark")
            } else {
                Text(wallet.alias)
            }
        }
    }
}

/// Avatar, alias, address with copy, Tezos Domains names, and what kind of account it is.
struct AccountHeaderView: View {
    @Bindable var model: WalletViewModel
    @State private var copied = false

    var body: some View {
        if let wallet = model.selectedWallet {
            HStack(spacing: 14) {
                AccountAvatarView(address: wallet.address, size: 52)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(wallet.alias).font(.headline)
                        if wallet.address.isContract { BadgeLabel(text: "Contract") }
                        else if wallet.keyKind == .none { BadgeLabel(text: "Watch only") }
                        if wallet.isSessionOnly { BadgeLabel(text: "This session", tint: .orange) }
                        switch wallet.keyKind {
                        case .ledger: BadgeLabel(text: "Ledger")
                        case .airgap: BadgeLabel(text: "AirGap")
                        case .remote: BadgeLabel(text: "Remote signer")
                        default: EmptyView()
                        }
                    }
                    Button {
                        UIPasteboard.general.string = wallet.address.value
                        copied = true
                        Task { try? await Task.sleep(for: .seconds(1.5)); copied = false }
                    } label: {
                        HStack(spacing: 4) {
                            Text(wallet.address.shortened()).font(.callout.monospaced())
                            Image(systemName: copied ? "checkmark" : "doc.on.doc").font(.caption)
                        }
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel(copied ? "Copied" : "Copy address")
                    ForEach(model.domains, id: \.self) { Text($0).font(.caption).foregroundStyle(.secondary) }
                }
            }
            .padding(.vertical, 4)
        }
    }
}

struct BadgeLabel: View {
    let text: String
    var tint: Color?
    var body: some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(Capsule().fill((tint ?? .secondary).opacity(0.15)))
            .foregroundStyle(tint.map(AnyShapeStyle.init) ?? AnyShapeStyle(.secondary))
    }
}

/// Send, Receive, Get tez (test networks), Stake.
struct ActionButtonsView: View {
    @Bindable var model: WalletViewModel
    @Binding var sheet: Sheet?

    var body: some View {
        HStack(spacing: 0) {
            action("Send", "arrow.up") { sheet = .send }
                .disabled(model.selectedWallet?.keyKind.canSign != true || model.accountNotOnChain)
            action("Receive", "arrow.down") { sheet = .receive }
            if !model.network.isMainnet, model.network.faucetURL != nil {
                action("Get tez", "drop") { sheet = .faucet }
                    .disabled(model.selectedWallet?.address.isContract != false || isFaucetBusy)
            }
            action("Stake", "lock") { sheet = .staking }
                .disabled(model.selectedWallet?.address.isContract != false || model.accountNotOnChain)
        }
        .buttonStyle(.borderless)
    }

    private var isFaucetBusy: Bool {
        if case .solving = model.faucetStatus { return true }
        return false
    }

    private func action(_ title: String, _ symbol: String, perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            VStack(spacing: 6) {
                Image(systemName: symbol)
                    .font(.title3.weight(.semibold))
                    .frame(width: 48, height: 48)
                    .background(Circle().fill(.tint.opacity(0.12)))
                Text(title).font(.caption)
            }
            .frame(maxWidth: .infinity)
        }
    }
}

/// An account the node has never seen: nothing to show yet.
struct AccountNotOnChainView: View {
    @Bindable var model: WalletViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Key not found on chain", systemImage: "questionmark.circle").font(.headline)
            Text(model.network.isMainnet
                 ? "This account has never received tez on \(model.network.name). Use Receive to fund it."
                 : "This account has never received tez on \(model.network.name). Use Get tez to fund it from the faucet.")
                .font(.callout).foregroundStyle(.secondary)
            switch model.faucetStatus {
            case .solving(let done, let total): ProgressView(value: Double(done), total: Double(max(total, 1))) { Text("Asking the faucet…").font(.caption) }
            case .sent: Text("Faucet sent the tez; waiting for the block…").font(.caption)
            case .failed(let message): Text(message).font(.caption).foregroundStyle(.red)
            default: EmptyView()
            }
        }
        .padding(.vertical, 4)
    }
}

/// Tezos and Etherlink chips above the activity while Layer 2 is on; each cuts the tabs to the
/// layers it leaves lit (upstream's LayerToggles).
struct LayerToggles: View {
    @Binding var shown: Set<Int>
    var layer2Name = Brand.l2
    @AppStorage(LayerMarks.key) private var marks: LayerMarks = .logos

    var body: some View {
        HStack(spacing: 8) {
            chip(layer: 1, logo: "TezosToken", name: "Tezos")
            chip(layer: 2, logo: Brand.l2MiniLogo, name: layer2Name)
            Spacer()
        }
    }

    private func chip(layer: Int, logo: String, name: String) -> some View {
        let on = shown.contains(layer)
        return Button {
            if on { shown.remove(layer) } else { shown.insert(layer) }
        } label: {
            HStack(spacing: 4) {
                switch marks {
                case .logos: Image(logo).resizable().frame(width: 16, height: 16)
                case .labels: Text("L\(layer)").font(.caption.weight(.semibold).monospacedDigit())
                }
                Text(name).font(.caption)
            }
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background(Capsule().fill(on ? AnyShapeStyle(.tint.opacity(0.15)) : AnyShapeStyle(.quaternary)))
            .opacity(on ? 1 : 0.5)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// The mark beside a layer 2 row's figure or on its tile, so a list reads "on Etherlink": the
/// Layer 2's small logo, or an L2 capsule, as Settings' "Layer marks" says (upstream's).
struct EtherlinkMark: View {
    var size: CGFloat = 14
    @AppStorage(LayerMarks.key) private var marks: LayerMarks = .logos

    var body: some View {
        Group {
            switch marks {
            case .logos:
                Image(Brand.l2MiniLogo).resizable().scaledToFit().frame(width: size, height: size)
            case .labels:
                Text("L2")
                    .font(.system(size: size * 0.62, weight: .bold).monospacedDigit())
                    .foregroundStyle(.white)
                    .padding(.horizontal, size * 0.28)
                    .frame(height: size)
                    .background(Capsule().fill(Color.accentColor))
            }
        }
        .accessibilityLabel("On \(Brand.l2)")
    }
}
