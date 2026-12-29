import AppIntents
import PulsHealthSync

// Shortcuts actions run in the app's own process, started in the background if
// need be: they use the same model as the screens. Both apps have the actions
// in this folder (`project.yml`), each over its own `AppModel`.

/// Why an action did nothing, as Shortcuts shows it.
struct ShortcutProblem: Error, CustomLocalizedStringResourceConvertible {
    let message: String

    init(_ message: String) { self.message = message }

    var localizedStringResource: LocalizedStringResource { .verbatim(message) }
}

/// iOS gives an action 30 seconds in the background. What takes longer goes on
/// for as long as iOS lets it, and the action says how far it got.
enum ShortcutTime {
    static let limit = Duration.seconds(24)
    /// For the answer to iOS's question about Health access.
    static let question = Duration.seconds(15)

    /// Waits for `work`, but not for longer than the limit. False when it still runs.
    @discardableResult
    static func wait(for work: Task<Void, Never>, upTo limit: Duration = limit) async -> Bool {
        await withTaskGroup(of: Bool.self) { group in
            group.addTask { await finishes(work) }
            group.addTask {
                try? await Task.sleep(for: limit)
                return false
            }
            let finished = await group.next() ?? false
            group.cancelAll()
            return finished
        }
    }

    /// `work.value` can't be left early; this can.
    private static func finishes(_ work: Task<Void, Never>) async -> Bool {
        let (end, continuation) = AsyncStream.makeStream(of: Never.self)
        Task {
            await work.value
            continuation.finish()
        }
        for await _ in end {}
        return !Task.isCancelled
    }
}
