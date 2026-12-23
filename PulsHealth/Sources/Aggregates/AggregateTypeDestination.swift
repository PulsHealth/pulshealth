import SwiftUI
import PulsHealthSync

private struct OpenAggregateTypeKey: EnvironmentKey {
    static let defaultValue: @MainActor (String) -> Void = { _ in }
}

extension EnvironmentValues {
    /// Pushes a type's aggregate page (More Options in a picker row's menu).
    var openAggregateType: @MainActor (String) -> Void {
        get { self[OpenAggregateTypeKey.self] }
        set { self[OpenAggregateTypeKey.self] = newValue }
    }
}

private struct AggregateTypeDestination: ViewModifier {
    let scope: AggregateScope
    @State private var shown: String?

    func body(content: Content) -> some View {
        content
            .environment(\.openAggregateType) { shown = $0 }
            .navigationDestination(item: $shown) { id in
                if let descriptor = HealthTypeCatalog.descriptor(for: id) {
                    AggregateTypeView(descriptor: descriptor, scope: scope)
                }
            }
    }
}

extension View {
    /// Lets the rows inside push a type's aggregate page.
    func aggregateTypeDestination(scope: AggregateScope) -> some View {
        modifier(AggregateTypeDestination(scope: scope))
    }
}
