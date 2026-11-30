import SwiftUI

/// No accounts yet: the ways in.
struct WelcomeView: View {
    @Bindable var model: WalletViewModel
    @Binding var sheet: Sheet?

    var body: some View {
        VStack(spacing: 28) {
            Spacer()
            Image("SignetRing")
                .resizable().scaledToFit()
                .frame(width: 120, height: 120)
                .clipShape(RoundedRectangle(cornerRadius: 26))
            VStack(spacing: 8) {
                Text("Signet Go").font(.largeTitle.bold())
                Text("A Tezos wallet").foregroundStyle(.secondary)
            }
            Spacer()
            VStack(spacing: 12) {
                Button { sheet = .createAccount } label: {
                    Label("Create an account", systemImage: "plus").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                Button { sheet = .importAccount } label: {
                    Label("Import an account", systemImage: "key").frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                Button { sheet = .scanQR } label: {
                    Label("Import from QR code", systemImage: "qrcode.viewfinder").frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                Button { sheet = .connectLedger } label: {
                    Label("Connect a Ledger", systemImage: "lock.rectangle.stack").frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                Button { sheet = .connectRemoteSigner } label: {
                    Label("Connect a remote signer", systemImage: "server.rack").frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                Button { sheet = .addAddress } label: {
                    Label("Watch an address", systemImage: "eye").frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            }
            .controlSize(.large)
            HStack(spacing: 20) {
                Button("Network: \(model.network.name)") { sheet = .networks }
                Button("Settings") { sheet = .settings }
            }
            .font(.footnote)
        }
        .padding(24)
    }
}
