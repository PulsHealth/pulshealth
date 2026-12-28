import Foundation

/// An invitation from a business, a study or a team, or the link it sends to
/// someone whose data stopped arriving (`docs/business.md`).
///
/// ```
/// https://app.pulshealth.com/join/7KQ2M4XY
/// puls://join?code=7KQ2M4XY&host=app.pulshealth.com
/// https://app.pulshealth.com/fix/…
/// puls://fix?code=…
/// ```
///
/// PulsHealth Share has a scheme of its own, `pulsshare`: with one scheme for
/// two apps, iOS would choose between them. Both apps read both.
///
/// The host has to be one the app trusts: the name, the logo and "Verified" on
/// the invitation are that host's word. Anyone can make a link that names their
/// own, so such a link is turned down rather than shown with a warning.
public enum MemberLink: Sendable, Equatable {
    case join(host: String, code: String)
    /// Leads to the connection that needs attention. The code is the page's own.
    case fix

    public static let shareScheme = "pulsshare"

    public enum Failure: LocalizedFailure, Equatable {
        case incomplete
        case untrustedHost

        public var text: LocalizedStringResource {
            switch self {
            case .incomplete: LocalizedStringResource("This invitation link isn’t complete. Ask for it again.", bundle: .package)
            case .untrustedHost:
                LocalizedStringResource("This invitation doesn’t come from PulsHealth, so it can’t be opened.", bundle: .package)
            }
        }
    }

    /// Nil when `text` is no such link. An `https` address on some other host
    /// is one of those: many sites have a page called `join`.
    public static func parse(_ text: String, trusts: (String) -> Bool) throws(Failure) -> MemberLink? {
        guard let parts = URLComponents(string: text.trimmingCharacters(in: .whitespacesAndNewlines)),
              let host = parts.host?.lowercased() else { return nil }
        switch parts.scheme?.lowercased() {
        case PairingPayload.scheme, shareScheme:
            if host == "fix" { return .fix }
            guard host == "join" else { return nil }
            func value(_ name: String) -> String? { parts.queryItems?.first { $0.name == name }?.value }
            guard let code = value("code").flatMap(normalized), let server = value("host")?.lowercased() else {
                throw .incomplete
            }
            // Nothing but a name and a port, or the check below and the address
            // the app calls could read it differently.
            guard server.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || ".-:".contains($0)) }),
                  trusts(server) else { throw .untrustedHost }
            return .join(host: server, code: code)
        case "https":
            let path = parts.path.split(separator: "/")
            guard path.count == 2, parts.port == nil, parts.user == nil, trusts(host) else { return nil }
            if path[0] == "fix" { return .fix }
            guard path[0] == "join" else { return nil }
            guard let code = normalized(String(path[1])) else { throw .incomplete }
            return .join(host: host, code: code)
        default:
            return nil
        }
    }

    /// An invite code someone typed. Nil while it can't be one yet.
    public static func typed(_ code: String, host: String) -> MemberLink? {
        normalized(code).map { .join(host: host, code: $0) }
    }

    /// As the server reads a code someone typed from a poster: `7kq2-m4xy`.
    static func normalized(_ code: String) -> String? {
        let plain = code.uppercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber) }
        return (4...64).contains(plain.count) ? plain : nil
    }
}
