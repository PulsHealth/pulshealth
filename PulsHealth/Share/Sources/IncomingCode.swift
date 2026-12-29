import Foundation
import PulsHealthSync

/// What the scanner and Paste read: an invitation, however it is written. The
/// scanner is PulsHealth's, which knows more kinds under the same name.
enum IncomingCode: Equatable {
    case member(MemberLink)

    enum Failure: LocalizedError, Equatable {
        case notAnInvitation
        case unusable(String)

        var errorDescription: String? {
            switch self {
            case .notAnInvitation: String(localized: "This isn’t an invitation.")
            case .unusable(let reason): reason
            }
        }
    }

    /// Typed codes belong to the PulsHealth server.
    static let host = "app.\(MembershipModel.domain)"

    init(_ text: String) throws(Failure) {
        // A paste often brings the message around the link.
        for word in text.split(whereSeparator: \.isWhitespace) {
            let link = word.trimmingCharacters(in: CharacterSet(charactersIn: "<>()[]\"'`“”‘’«»"))
            do {
                if let member = try MemberLink.parse(link, trusts: MembershipModel.trusts) {
                    self = .member(member)
                    return
                }
            } catch { throw .unusable(error.localizedDescription) }
        }
        // The code by itself, with or without its dashes.
        let code = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard code.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == " ") }),
              Self.isWhole(code), let link = MemberLink.typed(code, host: Self.host) else { throw .notAnInvitation }
        self = .member(link)
    }

    /// Whether as much was typed as a code has: 8 characters for one that many
    /// people share, up to 24 for a personal one.
    static func isWhole(_ code: String) -> Bool {
        (8...24).contains(code.filter { $0.isLetter || $0.isNumber }.count)
    }
}
