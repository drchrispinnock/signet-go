import SwiftUI

/// The Domains tab, after upstream's `DomainListView`: the account's Tezos Domains names, the
/// one it publishes as its own first, each with where it points, who owns it and when it
/// expires. Rows go inside the dashboard's list; a long press offers Transfer… for a name the
/// account owns, and the copies.
struct DomainListSection: View {
    @Bindable var model: WalletViewModel
    @Binding var sheet: Sheet?

    var body: some View {
        Group {
            switch model.currentDomainList {
            case nil, .loading?:
                message("Loading…")
            case .unavailable?:
                message("Tezos Domains names exist on Mainnet only.")
            case .failed(let reason)?:
                VStack(alignment: .leading, spacing: 8) {
                    message("Tezos Domains could not be read: \(reason)")
                    Button("Try Again") { Task { await model.reloadDomainList() } }
                }
            case .loaded(let domains)?:
                if domains.isEmpty {
                    message("No .tez names belong to or point at this account.")
                } else if let account = model.selectedWallet?.address {
                    ForEach(domains) { domain in
                        DomainRowView(domain: domain, account: account, model: model) {
                            model.domainOperation = domain
                            sheet = .transferDomain
                        }
                    }
                }
            }
        }
        .task(id: model.domainListKey) { await model.loadDomainList() }
    }

    private func message(_ text: String) -> some View {
        Text(text).foregroundStyle(.secondary)
    }
}

struct DomainRowView: View {
    let domain: TezosDomain
    let account: Address
    let model: WalletViewModel
    let transfer: () -> Void

    private var owned: Bool { domain.isOwned(by: account) }
    private var pointsHere: Bool { domain.pointsAt(account) }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: domain.isReverseRecord ? "person.text.rectangle" : "globe")
                .font(.title3)
                .foregroundStyle(.tint)
                .frame(width: 36, height: 36)
                .background(Circle().fill(Color.accentColor.opacity(0.12)))
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(domain.name).font(.body.weight(.medium)).lineLimit(1).truncationMode(.middle)
                    if domain.isReverseRecord { BadgeLabel(text: "Primary name") }
                }
                Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer(minLength: 8)
            expiry
        }
        .contentShape(Rectangle())
        .contextMenu {
            if model.canTransferDomain(domain) {
                Button("Transfer…", systemImage: "arrow.right.circle", action: transfer)
                Divider()
            }
            Button("Copy Name", systemImage: "doc.on.doc") { UIPasteboard.general.string = domain.name }
            if let address = domain.address {
                Button("Copy Address It Points To", systemImage: "doc.on.doc") { UIPasteboard.general.string = address.value }
            }
            if let url = domain.appURL { Link(destination: url) { Label("Open on Tezos Domains", systemImage: "safari") } }
        }
    }

    /// Who owns it and where it points, in words.
    private var detail: String {
        let target = domain.address.map { pointsHere ? "this account" : model.displayName(for: $0, indexerAlias: nil).name }
        let points = target.map { "Points to \($0)" } ?? "Points nowhere"
        if owned { return "Owned by this account · \(points)" }
        let owner = domain.owner.map { model.displayName(for: $0, indexerAlias: nil).name } ?? "someone else"
        return "\(points) · owned by \(owner)"
    }

    @ViewBuilder private var expiry: some View {
        if let expires = domain.expires {
            let days = Calendar.current.dateComponents([.day], from: Date(), to: expires).day ?? 0
            VStack(alignment: .trailing, spacing: 2) {
                Text(days < 0 ? "Expired" : "Expires").font(.caption2).foregroundStyle(.secondary)
                Text(expires.formatted(date: .abbreviated, time: .omitted))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(days < 0 ? .red : days < 30 ? .orange : .primary)
            }
        } else {
            Text("Subdomain").font(.caption2).foregroundStyle(.secondary)
        }
    }
}

/// The user's Tezos Domains names that expire within two months, on the dashboard, soonest
/// first, each with a Renew link to Tezos Domains; dismissable for the session (upstream's
/// `ExpiringDomainsNotice`).
struct ExpiringDomainsNotice: View {
    @Bindable var model: WalletViewModel

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "calendar.badge.exclamationmark").foregroundStyle(.orange).font(.title3)
            VStack(alignment: .leading, spacing: 6) {
                ForEach(model.expiringDomains.prefix(3)) { name in
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(name.name) expires \(DomainReminders.phrase(until: name.expires, now: Date()))").font(.callout.weight(.medium))
                        HStack(spacing: 6) {
                            Text(name.owner).font(.caption).foregroundStyle(.secondary)
                            if let url = URL(string: "https://app.tezos.domains/domain/\(name.name)") { Link("Renew", destination: url).font(.caption) }
                        }
                    }
                }
                if model.expiringDomains.count > 3 {
                    Text("and \(model.expiringDomains.count - 3) more").font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            Button { model.expiringDomainsDismissed = true } label: { Image(systemName: "xmark") }
                .buttonStyle(.borderless)
                .accessibilityLabel("Hide until Signet Go starts again")
        }
    }
}
