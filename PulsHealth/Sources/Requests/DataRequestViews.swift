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

struct PasteLinkView: View {
    @Environment(AppModel.self) private var model
    @State private var text = ""
    @State private var problem: String?
    var body: some View {
        Form {
            Section {
                TextField("Link", text: $text, axis: .vertical)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                    .accessibilityIdentifier("pasteLink.link")
                Button { open() } label: { Text("Open", comment: "Button: opens the pasted link") }.disabled(text.isEmpty)
            }
            if let problem { Section { Text(problem).foregroundStyle(.red) } }
        }
        .navigationTitle("Paste a link")
        .keepsLargeTitle()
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
