import AVFoundation
import SwiftUI
import PulsHealthSync

/// The app's one scanner, whichever screen opens it. It reads every kind of
/// PulsHealth code (`IncomingCode`) and leaves what to do with it to the caller.
///
/// The camera is used for nothing else: no frame is stored, written, or sent
/// anywhere — the capture session exists only long enough to read one code, and
/// the sheet stops it as soon as a usable one is found. Every failure mode
/// (permission refused, no camera, a QR code that is not ours) leaves a way
/// back to pasting or typing. Present it with `codeScanner(isPresented:onCode:)`.
private struct CodeScannerView: View {
    /// Called on the main actor with a valid code, right before dismissal.
    let onCode: (IncomingCode) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var status = AVCaptureDevice.authorizationStatus(for: .video)
    @State private var requesting = false
    /// A hardware/configuration problem reported by the capture session, or the
    /// reason the last scanned code was rejected. Shown over the preview.
    @State private var problem: String?
    /// True once a code has been accepted, so a second code in the same
    /// frame burst cannot fire the callback twice.
    @State private var done = false

    var body: some View {
        NavigationStack {
            content
                .navigationTitle("Scan Code")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { dismiss() }
                    }
                }
        }
    }

    @ViewBuilder private var content: some View {
        switch status {
        case .authorized:
            scanner
        case .denied, .restricted:
            deniedNotice
        default:
            permissionPrompt
        }
    }

    private var scanner: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            CameraPreview(
                onCode: { code in handle(code) },
                onFailure: { problem = $0 }
            )
            .ignoresSafeArea()
            VStack {
                Spacer()
                if let problem {
                    Label(problem, systemImage: "exclamationmark.triangle.fill")
                        .font(.footnote)
                        .foregroundStyle(.white)
                        .padding()
                        .background(.red.opacity(0.85), in: .rect(cornerRadius: 12))
                } else {
                    Text("Point the camera at a PulsHealth QR code.")
                        .font(.footnote)
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                        .padding()
                        .background(.black.opacity(0.55), in: .rect(cornerRadius: 12))
                }
            }
            .padding()
        }
    }

    private var permissionPrompt: some View {
        ContentUnavailableView {
            Label("Camera Access", systemImage: "qrcode.viewfinder")
        } description: {
            Text("\(AppName.current) needs the camera to read the code. The camera is used for nothing else and no images are saved.", comment: "%@ is the app's name")
        } actions: {
            VStack(spacing: 16) {
                Button {
                    requesting = true
                    Task {
                        let granted = await AVCaptureDevice.requestAccess(for: .video)
                        status = granted ? .authorized : .denied
                        requesting = false
                    }
                } label: {
                    Text("Allow Camera Access").frame(minWidth: 180)
                }
                .filledButtonStyle()
                .controlSize(.large)
                .disabled(requesting)
                Button("Paste It Instead") { dismiss() }
                    .frame(minHeight: 44)
            }
            .padding(.top, 16)
        }
    }

    private var deniedNotice: some View {
        ContentUnavailableView {
            Label("Camera Access Is Off", systemImage: "video.slash")
        } description: {
            Text("Turn the camera on for \(AppName.current) in Settings → Privacy & Security → Camera, or go back and paste the link instead.", comment: "%@ is the app's name. The path is through Apple's Settings app, as it is named there.")
        } actions: {
            VStack(spacing: 16) {
                Button {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                } label: {
                    Text("Open Settings").frame(minWidth: 180)
                }
                .filledButtonStyle()
                .controlSize(.large)
                Button("Paste It Instead") { dismiss() }
                    .frame(minHeight: 44)
            }
            .padding(.top, 16)
        }
    }

    private func handle(_ code: String) {
        guard !done else { return }
        do {
            onCode(try IncomingCode(code))
            done = true
            dismiss()
        } catch {
            problem = error.localizedDescription
        }
    }
}

extension View {
    /// Presents the scanner. `onCode` runs once its sheet is gone: most codes
    /// open a sheet or an alert on RootView, which cannot come up over it.
    func codeScanner(isPresented: Binding<Bool>, onCode: @escaping (IncomingCode) -> Void) -> some View {
        modifier(CodeScannerModifier(isPresented: isPresented, onCode: onCode))
    }
}

private struct CodeScannerModifier: ViewModifier {
    @Binding var isPresented: Bool
    let onCode: (IncomingCode) -> Void
    @State private var scanned: IncomingCode?

    func body(content: Content) -> some View {
        content.sheet(isPresented: $isPresented, onDismiss: {
            guard let code = scanned else { return }
            scanned = nil
            onCode(code)
        }) {
            CodeScannerView { scanned = $0 }
        }
    }
}

// MARK: - Capture session

/// `AVCaptureSession` is configured on the main actor but started and stopped on
/// a background queue, because `startRunning()` blocks (Apple's own sample code
/// does the same). Nothing else touches the session off the main actor.
private struct SessionBox: @unchecked Sendable {
    let session: AVCaptureSession
}

private struct CameraPreview: UIViewControllerRepresentable {
    let onCode: (String) -> Void
    let onFailure: (String) -> Void

    func makeUIViewController(context: Context) -> ScannerViewController {
        let controller = ScannerViewController()
        controller.onCode = onCode
        controller.onFailure = onFailure
        return controller
    }

    func updateUIViewController(_ controller: ScannerViewController, context: Context) {
        controller.onCode = onCode
        controller.onFailure = onFailure
    }
}

private final class ScannerViewController: UIViewController, AVCaptureMetadataOutputObjectsDelegate {
    var onCode: ((String) -> Void)?
    var onFailure: ((String) -> Void)?

    private let box = SessionBox(session: AVCaptureSession())
    private let queue = DispatchQueue(label: "PulsHealth.code-scanner")
    private var previewLayer: AVCaptureVideoPreviewLayer?
    private var configured = false

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        configure()
    }

    private func configure() {
        let session = box.session
        // The simulator has no capture device at all, so this is the ordinary
        // path there — not an error worth a crash.
        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
              let input = try? AVCaptureDeviceInput(device: device),
              session.canAddInput(input)
        else {
            onFailure?(String(localized: "No camera is available on this device. Go back and paste the link instead."))
            return
        }
        session.beginConfiguration()
        session.addInput(input)
        let output = AVCaptureMetadataOutput()
        guard session.canAddOutput(output) else {
            session.commitConfiguration()
            onFailure?(String(localized: "This device cannot scan QR codes. Go back and paste the link instead."))
            return
        }
        session.addOutput(output)
        output.setMetadataObjectsDelegate(self, queue: .main)
        // Only settable once the output belongs to a session with an input:
        // the available types depend on both.
        output.metadataObjectTypes = [.qr]
        session.commitConfiguration()

        let layer = AVCaptureVideoPreviewLayer(session: session)
        layer.videoGravity = .resizeAspectFill
        layer.frame = view.bounds
        view.layer.addSublayer(layer)
        previewLayer = layer
        configured = true
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        previewLayer?.frame = view.bounds
        updateRotation()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        guard configured else { return }
        let box = self.box
        queue.async {
            if !box.session.isRunning { box.session.startRunning() }
        }
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        let box = self.box
        queue.async {
            if box.session.isRunning { box.session.stopRunning() }
        }
    }

    private func updateRotation() {
        guard let connection = previewLayer?.connection else { return }
        let angle: CGFloat
        switch view.window?.windowScene?.interfaceOrientation {
        case .landscapeLeft: angle = 180
        case .landscapeRight: angle = 0
        case .portraitUpsideDown: angle = 270
        default: angle = 90
        }
        if connection.isVideoRotationAngleSupported(angle) {
            connection.videoRotationAngle = angle
        }
    }

    // AVFoundation calls this on the queue handed to `setMetadataObjectsDelegate`
    // above — `.main` — so the hop below is an assertion, not a dispatch.
    nonisolated func metadataOutput(
        _ output: AVCaptureMetadataOutput,
        didOutput metadataObjects: [AVMetadataObject],
        from connection: AVCaptureConnection
    ) {
        // Reduce to a String before hopping: AVMetadataObject is not Sendable
        // and must not cross into the main-actor closure.
        guard let code = metadataObjects
            .lazy
            .compactMap({ $0 as? AVMetadataMachineReadableCodeObject })
            .first(where: { $0.type == .qr })?
            .stringValue
        else { return }
        MainActor.assumeIsolated { onCode?(code) }
    }
}
