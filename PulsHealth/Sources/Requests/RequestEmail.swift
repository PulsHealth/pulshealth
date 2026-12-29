import MessageUI
import SwiftUI
import UniformTypeIdentifiers
import PulsHealthSync

/// Apple's email page with the files attached and the address filled in. The
/// person sends it from their own account, or doesn't: the app sends nothing.
struct RequestEmail: UIViewControllerRepresentable {
    let address: String
    let subject: String
    let files: [URL]
    let onFinish: @MainActor (_ sent: Bool) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onFinish: onFinish) }

    func makeUIViewController(context: Context) -> MFMailComposeViewController {
        let mail = MFMailComposeViewController()
        mail.mailComposeDelegate = context.coordinator
        mail.setToRecipients([address])
        mail.setSubject(subject)
        for file in files {
            guard let data = try? Data(contentsOf: file) else { continue }
            let type = UTType(filenameExtension: file.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
            mail.addAttachmentData(data, mimeType: type, fileName: file.lastPathComponent)
        }
        return mail
    }

    func updateUIViewController(_ mail: MFMailComposeViewController, context: Context) {}

    final class Coordinator: NSObject, @preconcurrency MFMailComposeViewControllerDelegate {
        let onFinish: @MainActor (Bool) -> Void
        init(onFinish: @escaping @MainActor (Bool) -> Void) { self.onFinish = onFinish }

        /// Anything but sent keeps the file, so that it can be sent another way.
        @MainActor func mailComposeController(
            _ controller: MFMailComposeViewController, didFinishWith result: MFMailComposeResult, error: (any Error)?
        ) {
            onFinish(result == .sent)
        }
    }
}

extension DataRequest {
    var emailSubject: String {
        Self.given(requester).map { String(localized: "Health data for \($0)", comment: "Subject of an email. %@ is a person’s name.") }
            ?? String(localized: "Health data", comment: "In place of the name of a kind of health data")
    }
}
