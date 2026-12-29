import PulsHealthSync
import SwiftUI

/// One workout: its route on a map, its numbers, splits, heart rate and curves,
/// and the files to share, from the button at the top. Read from HealthKit each time it opens; nothing of it is stored,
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

    @State private var place: String?
    @State private var showsMap = false
    /// The page's own title has scrolled away.
    @State private var titleIsHidden = false

    private static let heartRate = WorkoutHeartRateCard.type
    private static let energy = "HKQuantityTypeIdentifierActiveEnergyBurned"
    private static let mapHeight = 460.0
    /// What of the map stays under the title.
    private static let titleHeight = 170.0

    private var title: String { TypeKnowledge.valueName(workout.activity) }
    private var segments: [[RoutePoint]] { contents?.routeSegments.filter { $0.count > 1 } ?? [] }

    var body: some View {
        let segments = segments
        ScrollView {
            VStack(spacing: 16) {
                header(segments)
                VStack(spacing: 16) {
                    WorkoutCard { numberGrid }
                    if let contents {
                        if contents.needsAccess, !askedForAccess { accessCard }
                        cards(contents)
                    } else if isLoading {
                        ProgressView().frame(maxWidth: .infinity, minHeight: 80)
                    } else {
                        WorkoutCard {
                            Text(error ?? String(localized: "Apple Health no longer has this workout."))
                                .font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                }
                .padding(.horizontal, 16)
            }
            .padding(.bottom, 24)
        }
        .ignoresSafeArea(edges: segments.isEmpty ? [] : .top)
        .background(Color(.systemGroupedBackground))
        .navigationTitle(titleIsHidden ? title : "")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !segments.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showsMap = true } label: { Label("Map", systemImage: "map") }
                }
            }
            ToolbarItem(placement: .topBarTrailing) { shareMenu }
        }
        .fullScreenCover(isPresented: $showsMap) { WorkoutMapPage(title: title, segments: segments) }
        .task(id: scenePhase) { if scenePhase == .active, contents == nil { await read() } }
        .task(id: segments.isEmpty) { if let route = contents?.route, !segments.isEmpty { place = await WorkoutPlace.name(of: route) } }
        .alert("Couldn’t Share the Workout", isPresented: Binding(get: { shareError != nil }, set: { if !$0 { shareError = nil } })) {
            Button("OK") {}
        } message: {
            Text(shareError ?? "")
        }
    }

    // MARK: - Map and title

    @ViewBuilder private func header(_ segments: [[RoutePoint]]) -> some View {
        if segments.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                TypeIcon(
                    symbol: WorkoutSymbol.name(for: workout.activity), color: HealthTypeDescriptor.Group.workouts.color, size: .large)
                titles
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 20)
            .padding(.top, 8)
        } else {
            WorkoutMap(segments: segments)
                // The route, and Apple's name on the map, stay clear of the title.
                .safeAreaPadding(.bottom, Self.titleHeight)
                .safeAreaPadding(.top, 100)
                .frame(height: Self.mapHeight)
                .allowsHitTesting(false)
                .overlay(alignment: .bottom) {
                    LinearGradient(
                        stops: [
                            .init(color: Color(.systemGroupedBackground).opacity(0), location: 0),
                            .init(color: Color(.systemGroupedBackground).opacity(0.94), location: 0.4),
                            .init(color: Color(.systemGroupedBackground), location: 1),
                        ],
                        startPoint: .top, endPoint: .bottom)
                    .frame(height: Self.titleHeight + 10)
                }
                .overlay(alignment: .bottomLeading) { titles.padding(.horizontal, 20) }
                .contentShape(Rectangle())
                .onTapGesture { showsMap = true }
                .accessibilityAddTraits(.isButton)
        }
    }

    private var titles: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let place {
                Label { Text(verbatim: place) } icon: { Image(systemName: "location.circle") }
                    .font(.subheadline.weight(.medium))
            }
            Text(title).font(.largeTitle.bold())
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
                .onGeometryChange(for: Bool.self) { $0.frame(in: .global).maxY < 110 } action: { titleIsHidden = $0 }
            Text([when, contents?.sample.sourceName].compactMap { $0 }.joined(separator: " · "))
                .font(.subheadline)
                .foregroundStyle(Color(uiColor: .secondaryLabel))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// "Nov 6, 2026, 4:28 – 5:15 PM"
    private var when: String {
        let end = contents?.sample.end ?? workout.start.addingTimeInterval(workout.duration)
        return (workout.start..<max(end, workout.start)).shown(Date.IntervalFormatStyle(date: .abbreviated, time: .shortened))
    }

    // MARK: - Numbers

    private struct Number: Identifiable {
        let label: String
        let value: String
        var unit: String?
        let color: Color
        var id: String { label }
    }

    private var numberGrid: some View {
        let columns = Array(
            repeating: GridItem(.flexible(), spacing: 12, alignment: .topLeading),
            count: dynamicTypeSize.isAccessibilitySize ? 1 : 2)
        return LazyVGrid(columns: columns, spacing: 16) {
            ForEach(numbers) { number in
                VStack(alignment: .leading, spacing: 2) {
                    Text(number.label).font(.subheadline).foregroundStyle(.secondary)
                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        Text(number.value).font(.title2.weight(.semibold).monospacedDigit())
                        if let unit = number.unit { Text(unit).font(.subheadline.weight(.medium)) }
                    }
                    .foregroundStyle(number.color.forNumbers)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
            }
        }
    }

    /// Steps a minute on foot, turns of the pedals on a bike.
    private var isOnFoot: Bool { ["running", "walking", "hiking"].contains(workout.activity) }

    private func average(_ type: String) -> Double? { contents?.detail.statisticsDetail?["HKQuantityTypeIdentifier" + type]?.avg }
    private func total(_ type: String) -> Double? { contents?.detail.statisticsDetail?["HKQuantityTypeIdentifier" + type]?.sum }
    private var power: Double? { average("RunningPower") ?? average("CyclingPower") }

    /// The types with a number of their own, which "Also recorded" leaves out.
    private static let ownNumbers: Set<String> = Set([
        "HeartRate", "ActiveEnergyBurned", "BasalEnergyBurned", "RunningPower", "CyclingPower", "CyclingCadence",
        "RunningSpeed", "CyclingSpeed",
    ].map { "HKQuantityTypeIdentifier" + $0 })

    private var duration: TimeInterval { contents?.detail.duration ?? workout.duration }

    private var numbers: [Number] {
        let teal = HealthTypeDescriptor.Group.workouts.color, orange = HealthTypeDescriptor.Group.activity.color
        let red = HealthTypeDescriptor.Group.heart.color
        var out = [Number(
            label: String(localized: "Time", comment: "Label over how long a workout took"),
            value: WorkoutClock.text(duration), color: .indigo)]
        if let sample = contents?.sample, sample.end.timeIntervalSince(sample.start) >= duration + 1 {
            out.append(Number(
                label: String(localized: "Time with pauses", comment: "Label over how long a workout took from start to end"),
                value: WorkoutClock.text(sample.end.timeIntervalSince(sample.start)), color: .indigo))
        }
        let distance = contents?.distance
            ?? workout.distanceMeters.map { ("HKQuantityTypeIdentifierDistanceWalkingRunning", $0) }
        if let distance, distance.meters > 0, let unit = HealthTypeCatalog.descriptor(for: distance.type)?.displayUnit() {
            out.append(Number(
                label: String(localized: "Distance", comment: "Label over a number"),
                value: formatValue(unit.value(distance.meters)), unit: unit.label, color: teal))
            if duration > 0, let rate {
                let text = rate.text(distance.meters / duration)
                out.append(Number(
                    label: isOnFoot ? String(localized: "Average pace") : String(localized: "Average speed"),
                    value: text, unit: rate.unit, color: teal))
            }
        }
        let energyUnit = HealthTypeCatalog.descriptor(for: Self.energy)?.plainUnit
        if let energy = contents?.detail.totalEnergyKcal ?? workout.energyKcal, energy > 0 {
            out.append(Number(
                label: HealthTypeCatalog.localizedName(for: Self.energy), value: formatValue(energy.rounded()),
                unit: energyUnit, color: orange))
            if let resting = total("BasalEnergyBurned"), resting > 0 {
                out.append(Number(
                    label: String(localized: "Total energy", comment: "Label over the energy burned in a workout, resting energy included"),
                    value: formatValue((energy + resting).rounded()), unit: energyUnit, color: orange))
            }
        }
        if let heart = contents?.detail.statisticsDetail?[Self.heartRate] {
            let unit = HealthTypeCatalog.descriptor(for: Self.heartRate)?.plainUnit
            if let average = heart.avg {
                out.append(Number(label: String(localized: "Average heart rate"), value: formatValue(average.rounded()), unit: unit, color: red))
            }
            if let highest = heart.max {
                out.append(Number(label: String(localized: "Highest heart rate"), value: formatValue(highest.rounded()), unit: unit, color: red))
            }
        }
        if case .number(let climbed)? = contents?.sample.metadata?["HKElevationAscended"], climbed > 0 {
            out.append(Number(
                label: String(localized: "Elevation gain"), value: formatValue(Self.height.value(climbed).rounded()),
                unit: Self.height.label, color: .green))
        }
        if let power {
            out.append(Number(
                label: String(localized: "Average power"), value: formatValue(power.rounded()),
                unit: HealthTypeCatalog.descriptor(for: "HKQuantityTypeIdentifierRunningPower")?.plainUnit, color: .purple))
        }
        let steps = isOnFoot && duration > 0 ? total("StepCount").map { $0 / duration * 60 } : nil
        if let cadence = steps ?? average("CyclingCadence"), cadence > 0 {
            out.append(Number(
                label: String(localized: "Average cadence", comment: "Steps, or turns of the pedals, per minute"),
                value: formatValue(cadence.rounded()),
                unit: String(localized: "per min", comment: "Unit after a number: times per minute, such as breaths"), color: .blue))
        }
        let effort = contents?.detail.statistics
        if let score = effort?["HKQuantityTypeIdentifierWorkoutEffortScore"] ?? effort?["HKQuantityTypeIdentifierEstimatedWorkoutEffortScore"] {
            out.append(Number(
                label: String(localized: "Effort", comment: "How hard a workout was, from 1 to 10"),
                value: formatValue(score.rounded()), unit: "/ \(10.shown())", color: .pink))
        }
        return out
    }

    /// Feet or meters.
    private static var height: DisplayUnit {
        HealthTypeCatalog.descriptor(for: "HKQuantityTypeIdentifierSixMinuteWalkTestDistance")?.displayUnit() ?? DisplayUnit(label: nil)
    }

    /// How fast, as people say it for this activity: minutes per kilometer on
    /// foot, kilometers per hour on a bike.
    private struct Rate {
        let text: (_ metersPerSecond: Double) -> String
        let unit: String?
        /// Marks for a chart of speeds; nil where round speeds read well.
        var marks: ((_ low: Double, _ high: Double) -> [Double])?
    }

    private var rate: Rate? {
        if isOnFoot, let length = HealthTypeCatalog.descriptor(for: "HKQuantityTypeIdentifierDistanceWalkingRunning")?.displayUnit() {
            return Rate(
                text: { $0 > 0 ? WorkoutClock.text(1 / length.value($0)) : "–" }, unit: length.label.map { "/\($0)" },
                marks: { low, high in
                    guard low > 0 else { return [] }
                    // At whole half minutes and the like: 9:00, 9:30, 10:00.
                    let fast = 1 / length.value(high), slow = 1 / length.value(low)
                    let step = [10.0, 15, 30, 60, 120, 300].first { (slow - fast) / $0 <= 4 } ?? 600
                    return stride(from: (fast / step).rounded(.up) * step, through: slow, by: step).map { 1 / $0 / length.factor }
                })
        }
        if workout.activity == "cycling",
           let speed = HealthTypeCatalog.descriptor(for: "HKQuantityTypeIdentifierCyclingSpeed")?.displayUnit() {
            return Rate(text: { formatValue((speed.value($0) * 10).rounded() / 10) }, unit: speed.label)
        }
        return nil
    }

    // MARK: - Cards

    @ViewBuilder private func cards(_ contents: WorkoutContents) -> some View {
        if let rate, let unit = contents.distance.flatMap({ HealthTypeCatalog.descriptor(for: $0.type)?.displayUnit() }) {
            // Every five on a bike, where one goes by in two minutes.
            let step = isOnFoot ? 1.0 : 5.0
            let splits = contents.splits(every: step / unit.factor)
            if splits.count > 1 {
                WorkoutSplitsCard(
                    splits: splits, step: step, unit: unit, rate: rate.text,
                    rateTitle: isOnFoot
                        ? String(localized: "Pace", comment: "Minutes per kilometer or mile") : String(localized: "Speed"))
            }
        }
        WorkoutHeartRateCard(contents: contents)
        WorkoutRecoveryCard(contents: contents)
        let minutes = contents.sample.end.timeIntervalSince(contents.sample.start) / 60
        ForEach(curves(of: contents)) { WorkoutCurveCard(curve: $0, minutes: minutes) }
        partsSection(contents)
        restSection(contents)
    }

    private func curves(of contents: WorkoutContents) -> [WorkoutCurveCard.Curve] {
        func points(_ type: String) -> [(minute: Double, value: Double)] {
            Self.thinned(contents.points("HKQuantityTypeIdentifier" + type), from: contents.sample.start)
        }
        var out: [WorkoutCurveCard.Curve] = []
        func add(_ title: String, _ summary: String?, _ color: Color, _ points: [(minute: Double, value: Double)],
                 fills: Bool = false,
                 marks: ((Double, Double) -> [Double])? = nil, label: @escaping (Double) -> String) {
            guard points.count > 9 else { return }
            out.append(.init(title: title, summary: summary, color: color, points: points, label: label, fills: fills, marks: marks))
        }
        let ownSpeed = isOnFoot ? points("RunningSpeed") : points("CyclingSpeed")
        if let rate {
            add(isOnFoot ? String(localized: "Pace", comment: "Minutes per kilometer or mile") : String(localized: "Speed"),
                rate.unit, HealthTypeDescriptor.Group.workouts.color, ownSpeed, marks: rate.marks, label: rate.text)
        }
        let heights = contents.route.compactMap { point in point.alt.map { SeriesPoint(t: point.t, value: Self.height.value($0)) } }
        add(String(localized: "Elevation"), Self.height.label, .green, Self.thinned(heights, from: contents.sample.start), fills: true) {
            formatValue($0.rounded())
        }
        let watts = points("CyclingPower").isEmpty ? points("RunningPower") : points("CyclingPower")
        add(String(localized: "Power"), HealthTypeCatalog.descriptor(for: "HKQuantityTypeIdentifierRunningPower")?.plainUnit, .purple, watts) {
            formatValue($0.rounded())
        }
        add(String(localized: "Cadence", comment: "Turns of the pedals per minute"),
            String(localized: "per min", comment: "Unit after a number: times per minute, such as breaths"), .blue, points("CyclingCadence")) {
            formatValue($0.rounded())
        }
        return out
    }

    /// Few enough points for a line on a phone; the files keep them all.
    private static func thinned(_ points: [SeriesPoint], from start: Date, to limit: Int = 120) -> [(minute: Double, value: Double)] {
        let step = max(1, Double(points.count) / Double(limit))
        return (0..<Int(Double(points.count) / step)).map { index in
            let part = points[Int(Double(index) * step)..<min(points.count, max(Int(Double(index + 1) * step), Int(Double(index) * step) + 1))]
            return (part[part.startIndex].t.timeIntervalSince(start) / 60, part.map(\.value).reduce(0, +) / Double(part.count))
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
            WorkoutCard(title: String(localized: "Parts", comment: "The sports of a multisport workout, one after the other")) { parts(legs) }
        }
        if !laps.isEmpty {
            WorkoutCard(title: String(localized: "Laps")) { parts(laps) }
        }
    }

    private func parts(_ parts: [Part]) -> some View {
        ForEach(parts) { part in
            LabeledContent(part.title) {
                Text([WorkoutClock.text(part.duration), WorkoutText.distance(part.meters)].compactMap { $0 }.joined(separator: " · "))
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
        let shown = Self.ownNumbers.union([contents.distance?.type].compactMap { $0 })
        let rest = HealthTypeCatalog.all.compactMap { descriptor -> (HealthTypeDescriptor, Double)? in
            guard !shown.contains(descriptor.identifier),
                  let stat = contents.detail.statisticsDetail?[descriptor.identifier],
                  let value = stat.sum ?? stat.avg else { return nil }
            return (descriptor, value)
        }
        if !rest.isEmpty {
            WorkoutCard(title: String(localized: "Also recorded", comment: "Title over more numbers of a workout")) {
                ForEach(rest, id: \.0.identifier) { descriptor, value in
                    let unit = descriptor.displayUnit()
                    LabeledContent(
                        descriptor.localizedName,
                        value: [formatValue(unit.value(value)), unit.label].compactMap { $0 }.joined(separator: " "))
                }
            }
        }
    }

    // MARK: - Access and sharing

    /// Opening a page never brings up the Health sheet; this does.
    private var accessCard: some View {
        WorkoutCard(title: String(localized: "More to show")) {
            Text("Some details of your workouts need your permission.").font(.subheadline).foregroundStyle(.secondary)
            Button("Allow Access") { Task { await requestAccess() } }
                .buttonStyle(.bordered)
        }
    }

    private var shareMenu: some View {
        Menu {
            Button { share(.activityFile) } label: {
                Text("\((contents.map(WorkoutFile.format(for:)) ?? .gpx).title) File", comment: "GPX File or TCX File: a workout for other training apps")
                Text("For Strava, Garmin and others")
            }
            Button { share(.allData) } label: {
                Text("All Workout Data")
                Text("ZIP with CSV and JSON")
            }
        } label: {
            if isPreparing {
                ProgressView()
            } else {
                Label("Share Workout", systemImage: "square.and.arrow.up")
            }
        }
        .menuOrder(.fixed)
        .disabled(isPreparing || contents == nil)
        .background(
            ActivitySheet(isPresented: $sharing, items: file.map { [$0] } ?? []) { _ in
                // Either way: it is made again in a moment.
                HealthExporter.removeWorkoutFiles()
                file = nil
            })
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
