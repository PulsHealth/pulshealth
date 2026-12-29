import Charts
import PulsHealthSync
import SwiftUI

/// One workout: its route, its numbers, its heart rate and laps, and the files
/// to share. Read from HealthKit each time it opens; nothing of it is stored,
/// except the file while the share sheet has it.
struct WorkoutPageView: View {
    let workout: WorkoutReading
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var contents: WorkoutContents?
    @State private var isLoading = true
    @State private var error: String?
    /// Asked once per visit: what iOS will not list stays undetermined.
    @State private var askedForAccess = false
    @State private var isPreparing = false
    @State private var file: URL?
    @State private var sharing = false
    @State private var shareError: String?

    private static let heartRate = "HKQuantityTypeIdentifierHeartRate"
    private static let energy = "HKQuantityTypeIdentifierActiveEnergyBurned"
    private var color: Color { HealthTypeDescriptor.Group.workouts.color }

    var body: some View {
        List {
            Section {
            } header: {
                Text(workout.start.shown(date: .complete, time: .shortened))
                    .font(.body)
                    .foregroundStyle(Color(uiColor: .secondaryLabel))
                    .textCase(nil)
                    .fixedSize(horizontal: false, vertical: true)
                    .listRowInsets(EdgeInsets())
                    .accessibilityRemoveTraits(.isHeader)
            }
            .listSectionSpacing(.compact)
            if let contents, contents.route.count > 1 {
                Section {
                    RouteLine(segments: contents.routeSegments, color: color)
                        .frame(height: 220)
                        .padding(.vertical, 8)
                }
            }
            tiles
            if let contents {
                if contents.needsAccess, !askedForAccess { accessSection }
                shareSection(contents)
                heartRateSection(contents)
                partsSection(contents)
                restSection(contents)
            } else if isLoading {
                Section { ProgressView().frame(maxWidth: .infinity, minHeight: 80) }
            } else {
                Section {
                    Text(error ?? String(localized: "Apple Health no longer has this workout."))
                        .font(.subheadline).foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle(TypeKnowledge.valueName(workout.activity))
        // Not wrappingTitle: opened from All Workouts, it starts scrolled away.
        .navigationBarTitleDisplayMode(
            WrappingTitle.isLong(TypeKnowledge.valueName(workout.activity), width: UIScreen.main.bounds.width) ? .inline : .large)
        .task(id: scenePhase) { if scenePhase == .active, contents == nil { await read() } }
        .alert("Couldn’t Share the Workout", isPresented: Binding(get: { shareError != nil }, set: { if !$0 { shareError = nil } })) {
            Button("OK") {}
        } message: {
            Text(shareError ?? "")
        }
    }

    // MARK: - Numbers

    private struct Tile: Identifiable {
        let label: String
        let value: String
        var unit: String?
        var id: String { label }
    }

    private var tiles: some View {
        let columns = Array(
            repeating: GridItem(.flexible(), spacing: 12, alignment: .topLeading),
            count: dynamicTypeSize.isAccessibilitySize ? 1 : 2)
        return Section {
            LazyVGrid(columns: columns, spacing: 16) {
                ForEach(numbers) { StatTile(label: $0.label, value: $0.value, unit: $0.unit) }
            }
            .padding(.vertical, 6)
        }
    }

    private var numbers: [Tile] {
        var tiles = [Tile(
            label: String(localized: "Time", comment: "Label over how long a workout took"), value: Self.clock(workout.duration))]
        let distance = contents?.distance
            ?? workout.distanceMeters.map { ("HKQuantityTypeIdentifierDistanceWalkingRunning", $0) }
        if let distance, distance.meters > 0, let unit = HealthTypeCatalog.descriptor(for: distance.type)?.displayUnit() {
            let length = unit.value(distance.meters)
            tiles.append(Tile(label: String(localized: "Distance", comment: "Label over a number"), value: formatValue(length), unit: unit.label))
            if ["running", "walking", "hiking"].contains(workout.activity), length > 0 {
                tiles.append(Tile(
                    label: String(localized: "Average pace"), value: Self.clock(workout.duration / length),
                    unit: unit.label.map { "/\($0)" }))
            } else if workout.activity == "cycling", workout.duration > 0,
                      let speed = HealthTypeCatalog.descriptor(for: "HKQuantityTypeIdentifierCyclingSpeed")?.displayUnit() {
                tiles.append(Tile(
                    label: String(localized: "Average speed"),
                    value: formatValue(speed.value(distance.meters / workout.duration)), unit: speed.label))
            }
        }
        if let energy = contents?.detail.totalEnergyKcal ?? workout.energyKcal, energy > 0 {
            tiles.append(Tile(
                label: HealthTypeCatalog.localizedName(for: Self.energy), value: formatValue(energy.rounded()),
                unit: HealthTypeCatalog.descriptor(for: Self.energy)?.plainUnit))
        }
        if let heart = contents?.detail.statisticsDetail?[Self.heartRate] {
            let unit = HealthTypeCatalog.descriptor(for: Self.heartRate)?.plainUnit
            if let average = heart.avg {
                tiles.append(Tile(label: String(localized: "Average heart rate"), value: formatValue(average.rounded()), unit: unit))
            }
            if let highest = heart.max {
                tiles.append(Tile(label: String(localized: "Highest heart rate"), value: formatValue(highest.rounded()), unit: unit))
            }
        }
        if case .number(let climbed)? = contents?.sample.metadata?["HKElevationAscended"], climbed > 0,
           let unit = HealthTypeCatalog.descriptor(for: "HKQuantityTypeIdentifierSixMinuteWalkTestDistance")?.displayUnit() {
            tiles.append(Tile(
                label: String(localized: "Elevation gain"), value: formatValue(unit.value(climbed).rounded()), unit: unit.label))
        }
        return tiles
    }

    /// "42:07", or "1:12:30" from an hour on.
    private static func clock(_ seconds: TimeInterval) -> String {
        let time = Duration.seconds(seconds.rounded())
        return seconds < 3_600
            ? time.shown(.time(pattern: .minuteSecond)) : time.shown(.time(pattern: .hourMinuteSecond))
    }

    // MARK: - Heart rate, laps and the rest

    @ViewBuilder private func heartRateSection(_ contents: WorkoutContents) -> some View {
        let points = Self.thinned(contents.points(Self.heartRate))
        if points.count > 1 {
            CardSection(HealthTypeCatalog.localizedName(for: Self.heartRate)) {
                Chart(points, id: \.t) { point in
                    LineMark(
                        x: .value("Time", point.t.timeIntervalSince(workout.start) / 60),
                        y: .value("Heart rate", point.value))
                    .foregroundStyle(HealthTypeDescriptor.Group.heart.color)
                    .lineStyle(StrokeStyle(lineWidth: 2, lineJoin: .round))
                }
                .chartYScale(domain: .automatic(includesZero: false))
                .chartXAxis {
                    AxisMarks(values: .automatic(desiredCount: 5)) { value in
                        AxisValueLabel {
                            if let minutes = value.as(Double.self) { Text(ShortTime.minutes(formatValue(minutes))) }
                        }
                    }
                }
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                .frame(height: 180)
                .accessibilityLabel("Heart rate during the workout")
            }
        }
    }

    /// Few enough points for a line on a phone; the files keep them all.
    private static func thinned(_ points: [SeriesPoint], to limit: Int = 240) -> [SeriesPoint] {
        guard points.count > limit else { return points }
        let step = Double(points.count) / Double(limit)
        return (0..<limit).map { index in
            let part = points[Int(Double(index) * step)..<max(Int(Double(index + 1) * step), Int(Double(index) * step) + 1)]
            return SeriesPoint(t: part[part.startIndex].t, value: part.map(\.value).reduce(0, +) / Double(part.count))
        }
    }

    /// A lap, or one sport of a multisport workout.
    private struct Part: Identifiable {
        let id: Int
        let title: String
        let duration: TimeInterval
        let meters: Double
    }

    @ViewBuilder private func partsSection(_ contents: WorkoutContents) -> some View {
        let laps = laps(of: contents), legs = legs(of: contents)
        if !legs.isEmpty {
            Section { parts(legs) } header: { Text("Parts", comment: "The sports of a multisport workout, one after the other") }
        }
        if !laps.isEmpty {
            Section { parts(laps) } header: { Text("Laps") }
        }
    }

    private func parts(_ parts: [Part]) -> some View {
        ForEach(parts) { part in
            LabeledContent(part.title) {
                Text([Self.clock(part.duration), WorkoutText.distance(part.meters)].compactMap { $0 }.joined(separator: " · "))
                    .monospacedDigit()
            }
        }
    }

    private func laps(of contents: WorkoutContents) -> [Part] {
        let distances = contents.distance.map { contents.points($0.type) } ?? []
        let laps = (contents.detail.events ?? []).filter { $0.type == "lap" }
            .compactMap { lap in lap.end.map { (lap.start, $0) } }
        let meters = laps.map { lap in distances.filter { $0.t >= lap.0 && $0.t < lap.1 }.map(\.value).reduce(0, +) }
        // Some apps save one distance for the whole workout: it is no lap's own.
        let known = meters.allSatisfy { $0 > 0 }
        return laps.enumerated().map { index, lap in
            Part(
                id: index, title: String(localized: "Lap \(index + 1)", comment: "The placeholder is a number"),
                duration: lap.1.timeIntervalSince(lap.0), meters: known ? meters[index] : 0)
        }
    }

    private func legs(of contents: WorkoutContents) -> [Part] {
        let legs = contents.detail.activities ?? []
        guard legs.count > 1 else { return [] }
        return legs.enumerated().map { index, leg in
            Part(
                id: index, title: TypeKnowledge.valueName(leg.activityType), duration: leg.duration,
                meters: (leg.statistics ?? [:]).filter { $0.key.contains("Distance") }.compactMap(\.value.sum).max() ?? 0)
        }
    }

    /// What else was recorded during it: a total, or an average.
    @ViewBuilder private func restSection(_ contents: WorkoutContents) -> some View {
        let shown: Set<String> = Set([Self.heartRate, Self.energy, contents.distance?.type].compactMap { $0 })
        let rest = HealthTypeCatalog.all.compactMap { descriptor -> (HealthTypeDescriptor, Double)? in
            guard !shown.contains(descriptor.identifier),
                  let stat = contents.detail.statisticsDetail?[descriptor.identifier],
                  let value = stat.sum ?? stat.avg else { return nil }
            return (descriptor, value)
        }
        if !rest.isEmpty || contents.sample.sourceName != nil {
            Section {
                ForEach(rest, id: \.0.identifier) { descriptor, value in
                    let unit = descriptor.displayUnit()
                    LabeledContent(
                        descriptor.localizedName,
                        value: [formatValue(unit.value(value)), unit.label].compactMap { $0 }.joined(separator: " "))
                }
                if let source = contents.sample.sourceName {
                    LabeledContent { Text(verbatim: source) } label: { Text("Recorded by", comment: "Then the device or app that recorded the workout") }
                }
            } header: {
                if !rest.isEmpty { Text("Also recorded", comment: "Title over more numbers of a workout") }
            }
        }
    }

    // MARK: - Access and sharing

    /// Opening a page never brings up the Health sheet; this does.
    private var accessSection: some View {
        CardSection(
            String(localized: "More to show"),
            subtitle: String(localized: "Some details of your workouts need your permission.")
        ) {
            Button("Allow Access") { Task { await requestAccess() } }
                .buttonStyle(.bordered)
        }
    }

    private func shareSection(_ contents: WorkoutContents) -> some View {
        Section {
            Menu {
                Button { share(.activityFile) } label: {
                    Text("\(WorkoutFile.format(for: contents).title) File", comment: "GPX File or TCX File: a workout for other training apps")
                    Text("For Strava, Garmin and others")
                }
                Button { share(.allData) } label: {
                    Text("All Workout Data")
                    Text("ZIP with CSV and JSON")
                }
            } label: {
                HStack(spacing: 10) {
                    if isPreparing {
                        ProgressView().tint(.white)
                    } else {
                        Image(systemName: "square.and.arrow.up").accessibilityHidden(true)
                    }
                    Text("Share Workout")
                }
                .frame(maxWidth: .infinity)
            }
            .menuOrder(.fixed)
            .filledButtonStyle()
            .controlSize(.large)
            .disabled(isPreparing)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
            .background(
                ActivitySheet(isPresented: $sharing, items: file.map { [$0] } ?? []) { _ in
                    // Either way: it is made again in a moment.
                    HealthExporter.removeWorkoutFiles()
                    file = nil
                })
        }
    }

    private func share(_ kind: WorkoutShare) {
        guard !isPreparing else { return }
        isPreparing = true
        Task {
            defer { isPreparing = false }
            guard await model.subscriptions.currentPolicy().allowsExport(start: workout.start) else {
                model.showPro(.workoutHistory)
                return
            }
            if contents?.needsAccess == true, !askedForAccess { await requestAccess() }
            guard let contents else { return }
            do {
                HealthExporter.removeWorkoutFiles()
                file = try await HealthExporter.stage(
                    contents, as: kind, csvOptions: model.export.draft.csvOptions,
                    categoryLabels: TypeKnowledge.exportCategoryLabels)
                sharing = true
            } catch {
                shareError = ExploreModel.friendlyMessage(for: error)
            }
        }
    }

    private func requestAccess() async {
        askedForAccess = true
        await model.requestHealthAccessForExport(selection: ExportSelection(
            types: [HealthTypeCatalog.workoutIdentifier], includeWorkoutRoutes: true, includeWorkoutEnhancedData: true))
        await read()
    }

    private func read() async {
        defer { if !Task.isCancelled { isLoading = false } }
        if let invented = DebugReadings.workoutContents(workout) {
            contents = invented
            return
        }
        do {
            let result = try await model.explore.explorer.workoutContents(id: workout.id)
            guard !Task.isCancelled else { return }
            contents = result
            error = nil
        } catch {
            guard !Task.isCancelled, !(error is CancellationError) else { return }
            self.error = ExploreModel.friendlyMessage(for: error)
        }
    }
}

/// A route as a line, without a map under it: a map would load from Apple, and
/// what is on screen here leaves the iPhone only when shared.
struct RouteLine: View {
    let segments: [[RoutePoint]]
    let color: Color

    var body: some View {
        Canvas { context, size in
            let all = segments.joined()
            guard let first = all.first, let last = segments.last?.last else { return }
            var south = first.lat, north = first.lat, west = first.lon, east = first.lon
            for point in all {
                south = min(south, point.lat); north = max(north, point.lat)
                west = min(west, point.lon); east = max(east, point.lon)
            }
            // A degree of longitude is shorter the further north, by this much.
            let squeeze = cos((south + north) / 2 * .pi / 180)
            let width = max((east - west) * squeeze, 1e-6), height = max(north - south, 1e-6)
            let inset = 12.0
            let scale = min((size.width - 2 * inset) / width, (size.height - 2 * inset) / height)
            let left = (size.width - width * scale) / 2, top = (size.height - height * scale) / 2
            func place(_ point: RoutePoint) -> CGPoint {
                CGPoint(x: left + (point.lon - west) * squeeze * scale, y: top + (north - point.lat) * scale)
            }
            var path = Path()
            for segment in segments where segment.count > 1 {
                path.addLines(segment.map(place))
            }
            context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
            // Back where it began: the start shows as a ring around the end.
            let start = place(first), end = place(last)
            let startRadius = hypot(start.x - end.x, start.y - end.y) < 8 ? 9.0 : 5.0
            for (center, radius, fill) in [(start, startRadius, Color.green), (end, 5.0, Color.red)] {
                let dot = Path(ellipseIn: CGRect(
                    x: center.x - radius, y: center.y - radius, width: 2 * radius, height: 2 * radius))
                context.fill(dot, with: .color(fill))
                context.stroke(dot, with: .color(.white), lineWidth: 2)
            }
        }
        // West stays on the left in every language.
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityElement()
        .accessibilityLabel("Route of the workout, from a green to a red dot")
    }
}
