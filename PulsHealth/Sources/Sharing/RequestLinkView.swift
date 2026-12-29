import SwiftUI
import PulsHealthSync

/// The request, ready to hand over.
struct RequestLinkView: View {
    let link: URL
    let done: () -> Void
    /// None for a web link too long to scan well; the link builder on the site
    /// draws the line at the same length.
    private var qr: UIImage? {
        link.scheme == "puls" || DataRequest.recognizes(link) || link.absoluteString.count <= 1_000
            ? RequestQRCode.image(for: link) : nil
    }
    /// A link that opens only in the app says where to get it. A web address
    /// has a page that does.
    private var message: Text? {
        link.scheme == "puls" ? Text(
            "Open this with PulsHealth: https://apps.apple.com/app/id6757657354",
            comment: "Sent to someone else together with a link. Keep the address as it is.") : nil
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 22) {
                Text("Your request is ready").font(.title2.weight(.bold)).accessibilityAddTraits(.isHeader)
                if let qr {
                    // The image has its own quiet zone.
                    Image(uiImage: qr).interpolation(.none).resizable().scaledToFit()
                        .frame(maxWidth: 340).clipShape(RoundedRectangle(cornerRadius: 24))
                        .accessibilityLabel("PulsHealth request QR code")
                }
            }
            .frame(maxWidth: .infinity).padding(.horizontal, 20).padding(.top, 20)
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .navigationBarTitleDisplayMode(.inline)
        // Going back would only offer to make another.
        .navigationBarBackButtonHidden()
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Done", action: done)
            }
        }
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 10) {
                ShareLink(item: link, message: message) { Text("Share Link").frame(maxWidth: .infinity) }
                .filledButtonStyle()
                .accessibilityIdentifier("requestLink.share")
                if let qr {
                    ShareLink(
                        item: Image(uiImage: qr), preview: SharePreview("PulsHealth request", image: Image(uiImage: qr))
                    ) { Text("Share QR Code").frame(maxWidth: .infinity) }
                    .buttonStyle(.bordered)
                }
            }
            .controlSize(.large)
            .linkBar()
        }
    }
}
