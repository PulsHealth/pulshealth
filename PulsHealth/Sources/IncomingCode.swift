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
    /// An invitation from a business, a study or a team.
    case member(MemberLink)

    enum Failure: LocalizedError, Equatable {
        /// Some other code or text altogether.
        case notAPulsHealthCode
        /// One of ours that cannot be used, with the reason to show.
        case unusable(String)

        var errorDescription: String? {
            switch self {
            case .notAPulsHealthCode:
                String(localized: "This isn’t a PulsHealth code. PulsHealth can open invitations, setup links, one-time links, pairing codes and data requests.")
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
        do {
            for link in Self.links(in: text) {
                guard let member = try MemberLink.parse(link, trusts: MembershipModel.trusts) else { continue }
                self = .member(member)
                return
            }
        } catch { throw .unusable(error.localizedDescription) }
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

    private static func requestLink(in text: String) -> String? {
        links(in: text).first { URL(string: $0).map(RequestInvitation.isRequest) ?? false }
    }

    /// Every word of `text`. A paste often brings the message around a link.
    private static func links(in text: String) -> [String] {
        text.split(whereSeparator: \.isWhitespace)
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "<>()[]\"'`“”‘’«»")) }
    }
}
