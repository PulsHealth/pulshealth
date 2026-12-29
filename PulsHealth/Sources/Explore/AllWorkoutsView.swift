import PulsHealthSync
import SwiftUI

/// Every workout Apple Health lets the app read, by month, with the activities
/// to choose from in the toolbar. Read when the page opens, and never stored.
struct AllWorkoutsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    /// Newest first.
    @State private var workouts: [WorkoutReading] = []
    @State private var activity: String?
    @State private var isLoading = true
    @State private var error: String?

    private struct Month: Identifiable {
        let start: Date
        let workouts: [WorkoutReading]
        var id: Date { start }
    }

    private var months: [Month] {
        let calendar = Calendar.current
        let shown = activity.map { activity in workouts.filter { $0.activity == activity } } ?? workouts
        return Dictionary(grouping: shown) { calendar.dateInterval(of: .month, for: $0.start)?.start ?? $0.start }
            .map { Month(start: $0.key, workouts: $0.value) }
            .sorted { $0.start > $1.start }
    }

    /// The most frequent first.
    private var activities: [String] {
        Dictionary(grouping: workouts, by: \.activity)
            .sorted { ($1.value.count, $0.key) < ($0.value.count, $1.key) }
            .map(\.key)
    }

    var body: some View {
        List {
            ForEach(months) { month in
                Section(month.start.shown(.dateTime.month(.wide).year())) {
                    ForEach(month.workouts) { workout in
                        NavigationLink { WorkoutPageView(workout: workout) } label: { WorkoutRow(workout: workout) }
                    }
                }
            }
        }
        .listSectionSpacing(.compact)
        .overlay {
            if workouts.isEmpty {
                if isLoading {
                    ProgressView()
                } else {
                    ContentUnavailableView(
                        "No Workouts", systemImage: "figure.run",
                        description: error.map { Text($0) })
                }
            }
        }
        .navigationTitle(activity.map(TypeKnowledge.valueName) ?? String(localized: "All Workouts", comment: "Title of the list of every workout"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if activities.count > 1 {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Picker("Activity", selection: $activity) {
                            Text("All Workouts").tag(String?.none)
                            ForEach(activities, id: \.self) { name in
                                Text(TypeKnowledge.valueName(name)).tag(String?.some(name))
                            }
                        }
                    } label: {
                        Label("Filter", systemImage: activity == nil
                            ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill")
                    }
                }
            }
        }
        .task(id: scenePhase) { if scenePhase == .active { await read() } }
    }

    private func read() async {
        defer { if !Task.isCancelled { isLoading = false } }
        #if DEBUG
        if ExploreFixtures.isEnabled {
            workouts = DebugReadings.workoutReadings.reversed()
            return
        }
        #endif
        do {
            let all = try await model.explore.explorer.workoutReadings(from: HealthExplorer.allTimeStart)
            guard !Task.isCancelled else { return }
            workouts = all.reversed()
            error = nil
        } catch {
            guard !Task.isCancelled, !(error is CancellationError) else { return }
            self.error = ExploreModel.friendlyMessage(for: error)
        }
    }
}
