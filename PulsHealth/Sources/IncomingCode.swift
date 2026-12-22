import Foundation
import PulsHealthSync

/// What a scanned or pasted code is for.
///
/// People do not know which kind they were given, so every scanner and paste
/// field in the app takes every kind and `AppModel.open` sends each to its own
/// screen, the one the same link opens when it is tapped. Reading a code is all
/// this does: nothing is filled in, applied or sent by it.
enum IncomingCode: Equatable {
    /// A data request, delivered as a file or to a PulsHealth account.
    case request(link: String)
    /// A database's pairing code, or a setup link when it names data to send.
    case pairing(PairingPayload)
    /// A link that asks for one copy of some data.
    case once(OneTimeLink)

    enum Failure: LocalizedError, Equatable {
        /// Some other code or text altogether.
        case notAPulsHealthCode
        /// One of ours that cannot be used, with the reason to show.
        case unusable(String)

        var errorDescription: String? {
            switch self {
            case .notAPulsHealthCode:
                "This isn’t a PulsHealth code. PulsHealth can open setup links, one-time links, pairing codes and data requests."
            case .unusable(let reason): reason
            }
        }
    }

    init(_ text: String) throws(Failure) {
        if let link = Self.requestLink(in: text) {
            do { _ = try RequestInvitation(link) } catch { throw .unusable(error.localizedDescription) }
            self = .request(link: link)
            return
        }
        if OneTimeLink.recognizes(text) {
            switch OneTimeLink.parse(text) {
            case .success(let link): self = .once(link)
            case .failure(let failure): throw .unusable(failure.localizedDescription)
            }
            return
        }
        switch PairingPayload.parse(text) {
        case .success(let payload): self = .pairing(payload)
        case .failure(.notAPairingCode): throw .notAPulsHealthCode
        case .failure(let failure): throw .unusable(failure.localizedDescription)
        }
    }

    /// The request link in `text`. A paste often brings the message around it.
    private static func requestLink(in text: String) -> String? {
        text.split(whereSeparator: \.isWhitespace)
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "<>()[]\"'`“”‘’«»")) }
            .first { URL(string: $0).map(RequestInvitation.isRequest) ?? false }
    }
}
