import PhotosUI
import SwiftUI

/// Off the Mac, upstream's `AirGapSigning` calls `presentPanel` / `closePanel`. The panel goes
/// up in a window of its own above every sheet (as the app lock does, one level beneath it), so
/// whichever sheet asked for a signature (Send, Staking, dApps, multisig, …) works unchanged
/// and stays where it was underneath.
extension AirGapSigning {
    private static var window: UIWindow?
    /// The app's window that was key before the panel, made key again when it goes.
    private static weak var previousKeyWindow: UIWindow?

    func presentPanel(_ session: AirGapSignSession) {
        guard let scene = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .first(where: { $0.activationState == .foregroundActive }) ?? UIApplication.shared.connectedScenes.first as? UIWindowScene
        else {
            session.cancel()
            return
        }
        Self.previousKeyWindow = scene.keyWindow
        let window = UIWindow(windowScene: scene)
        window.windowLevel = .alert
        window.rootViewController = UIHostingController(rootView: NavigationStack { AirGapSignView(session: session) })
        window.makeKeyAndVisible()
        Self.window = window
    }

    func closePanel() {
        Self.window?.isHidden = true
        Self.window = nil
        Self.previousKeyWindow?.makeKey()
    }
}

/// The panel: the request code for AirGap Vault (on another phone) to scan, then this iPhone's
/// camera for the Vault's signed reply.
struct AirGapSignView: View {
    @Bindable var session: AirGapSignSession
    @State private var frameIndex = 0
    @State private var photo: PhotosPickerItem?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Account \(Address(session.address).shortened())")
                    .font(.callout.monospaced()).foregroundStyle(.secondary)

                switch session.phase {
                case .showing: requestCode
                case .scanning: replyScanner
                }

                if let note = session.note {
                    Label(note, systemImage: "exclamationmark.triangle")
                        .font(.callout).foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding()
        }
        .navigationTitle("Sign with AirGap Vault")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel", role: .cancel) { session.cancel() }
            }
            ToolbarItem(placement: .confirmationAction) {
                if session.phase == .showing {
                    Button("Scan Reply") { session.note = nil; session.phase = .scanning }
                } else {
                    Button("Show Request") { session.note = nil; session.phase = .showing }
                }
            }
        }
        .onChange(of: photo) { _, item in
            guard let item else { return }
            Task {
                photo = nil
                guard let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) else { return }
                let codes = QRCode.decodeAll(image)
                if codes.isEmpty { session.note = "No QR code found in that image." }
                codes.forEach(session.receive)
            }
        }
    }

    private var requestCode: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Spacer()
                if let image = QRCode.image(for: session.frames[frameIndex % session.frames.count], size: 300, correction: "L") {
                    Image(uiImage: image).interpolation(.none).resizable().scaledToFit()
                        .frame(maxWidth: 320)
                        .padding(10)
                        .background(.white, in: RoundedRectangle(cornerRadius: 8))
                }
                Spacer()
            }
            .task(id: session.frames.count) {
                guard session.frames.count > 1 else { return }
                while !Task.isCancelled {
                    try? await Task.sleep(for: .milliseconds(250))
                    frameIndex += 1
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("1. In AirGap Vault, tap Scan and point that phone at this code\(session.frames.count > 1 ? " until it has read every part" : "").")
                Text("2. Check the operation in the Vault and approve it.")
                Text("3. Tap Scan Reply and hold the code the Vault shows up to this iPhone's camera.")
            }
            .font(.callout)
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var replyScanner: some View {
        VStack(alignment: .leading, spacing: 12) {
            CameraQRView(continuous: true) { session.receive($0) }
                .frame(height: 340)
            if session.isCollecting {
                Label {
                    Text("An animated code: \(session.decoder.receivedFragments) of \(session.decoder.expectedParts) parts read. Keep it in view.")
                } icon: {
                    ProgressView(value: session.decoder.progress).progressViewStyle(.circular)
                }
                .font(.callout)
            } else {
                Text("Hold up the signed code AirGap Vault shows after you approve. Signet checks it signs exactly this operation before sending.")
                    .font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            PhotosPicker(selection: $photo, matching: .images) {
                Label("Choose a screenshot", systemImage: "photo")
            }
            .buttonStyle(.bordered)
        }
    }
}
