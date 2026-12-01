import AVFoundation
import PhotosUI
import SwiftUI

/// Scans a QR code with the camera (AVFoundation), or reads one from a photo, and hands the text
/// to `onCode`. What the text may be (an address, a `tezos:` URI, a dApp pairing link) is the
/// caller's business; nothing here acts on it.
struct QRScannerView: View {
    let title: String
    let onCode: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var photo: PhotosPickerItem?
    @State private var message: String?

    var body: some View {
        VStack(spacing: 16) {
            CameraQRView { code in finish(code) }
            if let message { Text(message).font(.footnote).foregroundStyle(.orange) }
            PhotosPicker(selection: $photo, matching: .images) {
                Label("Choose a photo", systemImage: "photo")
            }
            .buttonStyle(.bordered)
        }
        .padding()
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        .onChange(of: photo) { _, item in
            guard let item else { return }
            Task {
                message = nil
                guard let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data),
                      let code = QRCode.decode(image) else {
                    message = "No QR code found in that photo."
                    return
                }
                finish(code)
            }
        }
    }

    private func finish(_ code: String) {
        onCode(code.trimmingCharacters(in: .whitespacesAndNewlines))
        dismiss()
    }
}

/// The live camera reading QR codes, on AVFoundation: a capture session with a metadata
/// output for QR codes and a preview layer that is the view's own layer. (VisionKit's
/// `DataScannerViewController` ran the camera but drew no picture inside a SwiftUI sheet.)
/// By default it reports the first code and stops; `continuous` reports every distinct code
/// in view (several parts of a recovery sheet, the frames of an animated AirGap code), each
/// again after a pause of three seconds so a code the caller could not use yet can be tried
/// again. Nothing is recorded or logged: a code may be a secret key.
struct CameraScanner: UIViewRepresentable {
    var continuous = false
    var onFailure: (Error) -> Void = { _ in }
    let onCode: (String) -> Void

    static var isSupported: Bool { AVCaptureDevice.default(for: .video) != nil }

    func makeUIView(context: Context) -> PreviewView {
        let view = PreviewView()
        view.previewLayer.session = context.coordinator.session
        view.previewLayer.videoGravity = .resizeAspectFill
        context.coordinator.start()
        return view
    }

    func updateUIView(_ view: PreviewView, context: Context) {
        context.coordinator.onCode = onCode
        context.coordinator.onFailure = onFailure
    }

    static func dismantleUIView(_ view: PreviewView, coordinator: Coordinator) {
        coordinator.stop()
    }

    func makeCoordinator() -> Coordinator { Coordinator(continuous: continuous, onCode: onCode, onFailure: onFailure) }

    /// A view whose layer is the camera's preview, so it always fills the view's bounds.
    final class PreviewView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    }

    enum Failure: LocalizedError {
        case noCamera, cannotRead
        var errorDescription: String? {
            switch self {
            case .noCamera: "No camera was found."
            case .cannotRead: "The camera cannot read QR codes here."
            }
        }
    }

    final class Coordinator: NSObject, AVCaptureMetadataOutputObjectsDelegate, @unchecked Sendable {
        let continuous: Bool
        // Touched on the main thread only.
        var onCode: (String) -> Void
        var onFailure: (Error) -> Void
        private var done = false
        private var seen: [String: Date] = [:]

        let session = AVCaptureSession()
        private let queue = DispatchQueue(label: "org.signetwallet.signet.go.qr-camera")

        init(continuous: Bool, onCode: @escaping (String) -> Void, onFailure: @escaping (Error) -> Void) {
            self.continuous = continuous
            self.onCode = onCode
            self.onFailure = onFailure
        }

        func start() {
            queue.async { [self] in
                do {
                    try configure()
                    session.startRunning()
                } catch {
                    DispatchQueue.main.async { self.onFailure(error) }
                }
            }
        }

        func stop() {
            queue.async { [self] in if session.isRunning { session.stopRunning() } }
        }

        private func configure() throws {
            guard session.inputs.isEmpty else { return }
            guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back)
                    ?? AVCaptureDevice.default(for: .video) else { throw Failure.noCamera }
            let input = try AVCaptureDeviceInput(device: device)
            session.beginConfiguration()
            defer { session.commitConfiguration() }
            guard session.canAddInput(input) else { throw Failure.noCamera }
            session.addInput(input)
            let output = AVCaptureMetadataOutput()
            guard session.canAddOutput(output) else { throw Failure.cannotRead }
            session.addOutput(output)
            guard output.availableMetadataObjectTypes.contains(.qr) else { throw Failure.cannotRead }
            output.metadataObjectTypes = [.qr]
            output.setMetadataObjectsDelegate(self, queue: .main)
        }

        func metadataOutput(_ output: AVCaptureMetadataOutput, didOutput objects: [AVMetadataObject], from connection: AVCaptureConnection) {
            guard !done else { return }
            let now = Date()
            seen = seen.filter { now.timeIntervalSince($0.value) <= 3 }
            for object in objects {
                guard let text = (object as? AVMetadataMachineReadableCodeObject)?.stringValue, !text.isEmpty else { continue }
                if !continuous {
                    done = true
                    stop()
                    onCode(text)
                    return
                }
                guard seen[text] == nil else { continue }
                seen[text] = now
                onCode(text)
            }
        }
    }
}

/// The camera for QR codes, with the access question first: asks for the camera when iOS has
/// not been told yet, and says why there is no picture (access refused, no camera, the camera
/// unable to start) instead of leaving an empty square.
struct CameraQRView: View {
    var continuous = false
    let onCode: (String) -> Void

    private enum State { case asking, ready, denied, unsupported, failed(String) }
    @SwiftUI.State private var state: State = .asking

    var body: some View {
        Group {
            switch state {
            case .asking:
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            case .ready:
                CameraScanner(continuous: continuous, onFailure: { error in
                    state = .failed(error.localizedDescription)
                }, onCode: onCode)
            case .denied:
                unavailable("Signet Go may not use the camera. Allow it in Settings, or choose a photo of the code.", settings: true)
            case .unsupported:
                unavailable("This device cannot scan with the camera. Choose a photo of the code instead.", settings: false)
            case .failed(let reason):
                unavailable("The camera could not start: \(reason)", settings: false)
            }
        }
        .background(Color.black.opacity(0.85))
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.secondary.opacity(0.3)))
        .task { await prepare() }
    }

    private func unavailable(_ text: String, settings: Bool) -> some View {
        VStack(spacing: 12) {
            Image(systemName: "video.slash").font(.largeTitle)
            Text(text).multilineTextAlignment(.center)
            if settings, let url = URL(string: UIApplication.openSettingsURLString) {
                Link("Open Settings", destination: url)
            }
        }
        .font(.callout)
        .foregroundStyle(.white.opacity(0.85))
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func prepare() async {
        guard CameraScanner.isSupported else { state = .unsupported; return }
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: break
        case .notDetermined:
            guard await AVCaptureDevice.requestAccess(for: .video) else { state = .denied; return }
        default:
            state = .denied
            return
        }
        state = .ready
    }
}

/// What a scanned code means for an address field: a bare address or name, or the address of a
/// `tezos:` payment URI (TZIP-style `tezos:<address>[?…]`); anything else is returned as is.
enum ScannedRecipient {
    static func text(from code: String) -> String {
        var text = code.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.lowercased().hasPrefix("tezos:") {
            text = String(text.dropFirst("tezos:".count))
            if text.hasPrefix("//") { text = String(text.dropFirst(2)) }
            if let end = text.firstIndex(where: { $0 == "?" || $0 == "/" || $0 == "@" }) { text = String(text[..<end]) }
        }
        return text
    }
}
