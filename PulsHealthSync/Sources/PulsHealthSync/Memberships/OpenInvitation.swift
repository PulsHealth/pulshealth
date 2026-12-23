import Foundation

/// A business or study that chose to be listed in PulsHealth Share.
public struct OpenInvitation: Decodable, Sendable, Equatable {
    public var business: MemberInvitation.Business
    public var title: String
    /// One short line, such as "Gym, workouts and weight".
    public var detail: String?
    /// The invitation for everyone. Nil when people need a code of their own.
    public var code: String?

    /// Where its invitation is, when anyone may open it.
    public func link(host: String) -> MemberLink? { code.flatMap { MemberLink.typed($0, host: host) } }
}
