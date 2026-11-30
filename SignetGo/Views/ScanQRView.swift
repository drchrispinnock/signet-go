import PhotosUI
import SwiftUI

/// iOS version of upstream's `ScanQRSheet`: reads a code with the camera, from a photo or from
/// the clipboard, and hands it to the sheet that deals with it (`WalletViewModel.pendingScan`,
/// routed by `RootView` once this sheet has gone). A dApp pairing code goes to dApps, a secret
/// key (also one printed across several codes) or recovery phrase to Import account, AirGap
/// Vault's Pair Account code to Add AirGap account, and an address or public key is shown here
/// with the choice of watching it or sending to it. Nothing is acted on without that next sheet,
/// and what was scanned is never displayed unless it is an address.
struct ScanQRView: View {
    @Bindable var model: WalletViewModel
    @Environment(\.dismiss) private var dismiss

    /// An address the scan found, waiting for the user to say what to do with it.
    private struct Found: Equatable {
        let address: Address
        let fromPublicKey: Bool
    }

    @State private var found: Found?
    @State private var note: String?
    /// The parts read so far of a key that a recovery sheet printed across several codes.
    @State private var keyParts = KeyPartCollector()
    /// The frames read so far of an animated code (AirGap Vault's, when it does not fit one).
    @State private var frames = UniformResource.Decoder()
    @State private var photo: PhotosPickerItem?

    /// With no account yet the sheet is a way in: keys and phrases, or an address to watch.
    private var isFirstRun: Bool { model.wallets.isEmpty }
    private var existing: Wallet? { found.flatMap { f in model.wallets.first { $0.address == f.address } } }
    private var canSend: Bool { found.map { model.canSendFromSelected && $0.address != model.selectedWallet?.address } ?? false }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let found {
                    foundPanel(found)
                } else {
                    scanner
                }

                if found == nil, !keyParts.isEmpty {
                    Label {
                        Text("A secret key in \(keyParts.count) codes: \(keyParts.received) read. Still needed: \(keyParts.missing.map(String.init).joined(separator: ", ")). Scan them in any order.")
                    } icon: {
                        ProgressView(value: Double(keyParts.received), total: Double(keyParts.count)).progressViewStyle(.circular)
                    }
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
                }

                if found == nil, !frames.isEmpty {
                    Label {
                        Text("An animated code: \(frames.receivedFragments) of \(frames.expectedParts) parts read. Keep the code in view.")
                    } icon: {
                        ProgressView(value: frames.progress).progressViewStyle(.circular)
                    }
                    .font(.callout)
                }

                if let note {
                    Label(note, systemImage: "exclamationmark.triangle")
                        .font(.callout)
                        .foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if found == nil {
                    HStack {
                        PhotosPicker(selection: $photo, matching: .images) {
                            Label("Choose a photo", systemImage: "photo")
                        }
                        Button("Paste", systemImage: "doc.on.clipboard", action: paste)
                    }
                    .buttonStyle(.bordered)
                } else {
                    Button("Scan Again", systemImage: "qrcode.viewfinder", action: scanAgain)
                        .buttonStyle(.bordered)
                }
            }
            .padding()
        }
        .navigationTitle(isFirstRun ? "Import from QR code" : "Scan QR code")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        .onChange(of: photo) { _, item in
            guard let item else { return }
            Task {
                photo = nil
                guard let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) else { return }
                let codes = QRCode.decodeAll(image)
                guard !codes.isEmpty else {
                    note = "No QR code was found in that photo."
                    return
                }
                codes.forEach(handle)
            }
        }
    }

    // MARK: Scanning

    private var scanner: some View {
        VStack(alignment: .leading, spacing: 10) {
            CameraQRView(continuous: true) { handle($0) }
                .frame(height: 360)
            Text(isFirstRun
                 ? "Hold up a QR code of a secret key or a recovery phrase to import it, AirGap Vault's Pair Account code, or an address to watch it."
                 : "Hold up a QR code: a dApp's pairing code, an address or public key, a secret key or recovery phrase, or AirGap Vault's Pair Account code.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func scanAgain() {
        found = nil
        note = nil
        keyParts = KeyPartCollector()
        frames = UniformResource.Decoder()
    }

    /// A QR code in a copied image (a screenshot), else the clipboard's text.
    private func paste() {
        let pasteboard = UIPasteboard.general
        var texts: [String] = []
        if pasteboard.hasImages, let image = pasteboard.image { texts = QRCode.decodeAll(image) }
        if texts.isEmpty, pasteboard.hasStrings, let text = pasteboard.string { texts = [text] }
        guard !texts.isEmpty else {
            note = "The clipboard holds no QR code image and no text."
            return
        }
        texts.forEach(handle)
    }

    // MARK: What was scanned (as upstream's ScanQRSheet)

    private func handle(_ text: String) {
        guard found == nil, model.pendingScan == nil else { return }
        note = nil
        switch QRPayload.classify(text) {
        case .pairing(let code):
            guard model.wallets.contains(where: { $0.keyKind.canSign }) else {
                note = "That is a dApp's pairing code. Create or import an account first, then scan it again."
                return
            }
            finish(.pair(code: code))
        case .secretKey(let key):
            finish(.importKey(.secretKey(key)))
        case .recoveryPhrase(let phrase):
            finish(.importKey(.recoveryPhrase(phrase)))
        case .keyPart(let part):
            switch keyParts.add(part) {
            case .needMore: break
            case .complete(let key): finish(.importKey(.secretKey(key)))
            case .invalid: note = "Those codes do not fit together into a key. Scan every part of the same recovery sheet again."
            }
        case .address(let address):
            found = Found(address: address, fromPublicKey: false)
        case .publicKey(let key):
            Task {
                do {
                    let address = try await model.address(forScannedPublicKey: key)
                    if found == nil { found = Found(address: address, fromPublicKey: true) }
                } catch {
                    note = "That looks like a public key, but Signet could not read it."
                }
            }
        case .uniformResource(let part):
            do {
                if case .complete(let payload) = try frames.receive(part) { readAirGap(payload) }
            } catch {
                frames = UniformResource.Decoder()
                note = "That animated code could not be read. Hold it steady and scan it again."
            }
        case .airGapLegacy:
            note = "That is an AirGap code in its older format. In AirGap Vault, open QR Details under the code and choose QR Code V3."
        case .unknown:
            note = "That code is not a pairing code, an address or a key that Signet can use."
        }
    }

    /// An AirGap message: a Vault's account share is the only one that makes sense here.
    private func readAirGap(_ payload: [UInt8]) {
        do {
            let accounts = try AirGap.accounts(in: AirGap.messages(from: payload))
            guard !accounts.isEmpty else {
                note = "That AirGap code holds no Tezos account. In AirGap Vault, open the Tezos account and choose Pair Account."
                return
            }
            finish(.airGap(accounts))
        } catch AirGap.Error.unsupportedVersion {
            note = "That AirGap code is in a format Signet does not read. In AirGap Vault, choose QR Code V3 under QR Details."
        } catch {
            note = "That code is not one Signet can use."
        }
    }

    /// Closes; `RootView` opens the next sheet once this one has gone.
    private func finish(_ handoff: WalletViewModel.ScanHandoff) {
        guard model.pendingScan == nil else { return }
        model.pendingScan = handoff
        dismiss()
    }

    // MARK: An address

    private func foundPanel(_ found: Found) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                AccountAvatarView(address: found.address, network: model.network, size: 44)
                VStack(alignment: .leading, spacing: 3) {
                    Text(found.address.value)
                        .font(.callout.monospaced())
                        .textSelection(.enabled)
                    if let existing {
                        Label("In your list as “\(existing.alias)”", systemImage: "checkmark.seal")
                            .font(.callout).foregroundStyle(.secondary)
                    } else if found.address.isContract {
                        Text("Smart contract").font(.caption).foregroundStyle(.secondary)
                    } else if let scheme = found.address.scheme {
                        Text(found.fromPublicKey ? "\(scheme.displayName), from the scanned public key" : scheme.displayName)
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color.secondary.opacity(0.08)))

            Text("Check the address against where the code came from before you use it.")
                .font(.callout)
                .foregroundStyle(.secondary)

            VStack(spacing: 10) {
                if canSend {
                    Button { finish(.send(found.address)) } label: { Text("Send…").frame(maxWidth: .infinity) }
                        .buttonStyle(.borderedProminent)
                }
                if existing == nil {
                    Button { finish(.addAddress(found.address)) } label: {
                        Text(isFirstRun ? "Watch This Address…" : "Add to Address Book…").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                }
            }
            .controlSize(.large)
        }
    }
}
