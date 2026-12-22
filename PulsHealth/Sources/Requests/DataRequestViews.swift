import SwiftUI
import CoreImage.CIFilterBuiltins
import PulsHealthSync

enum RequestQRCode {
    static func image(for link: URL) -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(link.absoluteString.utf8); filter.correctionLevel = "L"
        guard let output = filter.outputImage else { return nil }
        // A four-module quiet zone belongs in the shared image, not just the view.
        let bounds = output.extent.insetBy(dx: -4, dy: -4)
        let padded = output.composited(over: CIImage(color: .white).cropped(to: bounds))
        let scale = CGAffineTransform(scaleX: 6, y: 6)
        guard let image = CIContext().createCGImage(padded.transformed(by: scale), from: bounds.applying(scale)) else { return nil }
        return UIImage(cgImage: image)
    }
}

struct OpenDataRequestView: View {
    @Environment(AppModel.self) private var model
    @State private var text = ""
    @State private var scanning = false
    @State private var problem: String?
    var body: some View {
        Form {
            Section {
                TextField("Paste a PulsHealth request link", text: $text, axis: .vertical)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                    .accessibilityIdentifier("openRequest.link")
                Button("Open Request") { open() }.disabled(text.isEmpty)
                Button("Scan Request QR Code", systemImage: "qrcode.viewfinder") { scanning = true }
            }
            if let problem { Section { Text(problem).foregroundStyle(.red) } }
        }
        .navigationTitle("Open Request")
        .codeScanner(isPresented: $scanning) { open($0) }
    }
    private func open() {
        do { open(try IncomingCode(text)) }
        catch { problem = error.localizedDescription }
    }
    /// Any code, not only a request: what someone was sent may be a setup link.
    private func open(_ code: IncomingCode) {
        do { try model.open(code); problem = nil }
        catch { problem = error.localizedDescription }
        // Every link but a request holds a token, so it does not stay on screen.
        if case .request = code { return }
        text = ""
    }
}
