#if DEBUG
import Foundation
import PulsHealthSync

/// Synthetic `TypeProfile`s for a scripted simulator run: debug builds
/// accept `-PulsFixtureProfiles 1` (which the flags below add to) alongside `-PulsInitialType`, and
/// `ExploreModel.load` seeds these in memory instead of reading the store,
/// so a Type page can be screenshotted on a simulator that holds no Health
/// data and cannot grant access. Nothing is written to disk and nothing
/// reaches HealthKit; the shapes are the accumulator's, invented.
enum ExploreFixtures {
    static var isEnabled: Bool { UserDefaults.standard.bool(forKey: "PulsFixtureProfiles") }

    /// `-PulsFixtureUnanalyzed 1` leaves the profiles out and keeps the facts,
    /// so a page shows as it does before its first analysis.
    static var isUnanalyzed: Bool { UserDefaults.standard.bool(forKey: "PulsFixtureUnanalyzed") }

    /// `-PulsFixtureAllTypes 1` invents data for every catalog type rather than
    /// five, to look through all the pages; one of them was last recorded
    /// three years ago. `-PulsFixtureEmpty 1` is an analysis that found nothing.
    static var coversAllTypes: Bool { UserDefaults.standard.bool(forKey: "PulsFixtureAllTypes") }
    static var isEmpty: Bool { UserDefaults.standard.bool(forKey: "PulsFixtureEmpty") }

    /// `-PulsFixtureNoRecentValues 1` empties the values chart's windows under a
    /// year, as HealthKit does: every bucket is there and none holds a value.
    static var hasNoRecentValues: Bool { UserDefaults.standard.bool(forKey: "PulsFixtureNoRecentValues") }

    /// `-PulsFixtureFewValues 1` is someone who steps on the scale now and then:
    /// one day in the past month, and a few in a row before that.
    static var hasFewValues: Bool { UserDefaults.standard.bool(forKey: "PulsFixtureFewValues") }

    /// `-PulsFixtureLimitedHistory 1` is iOS 27's "Past 30 Days": nothing before
    /// that is readable, and the facts say since when.
    static var hasLimitedHistory: Bool { UserDefaults.standard.bool(forKey: "PulsFixtureLimitedHistory") }
    private static var readableSince: Date? { hasLimitedHistory ? daysAgo(30) : nil }

    private static func isMeasured(daysAgo offset: Int) -> Bool {
        if hasLimitedHistory, offset > 30 { return false }
        return !hasFewValues || offset == 28 || (offset > 45 && offset % 17 < 2)
    }

    /// The types that hold data.
    private static var populated: [TypeProfile] {
        if isEmpty { return [] }
        guard coversAllTypes else { return profiles }
        let own = Set(profiles.map(\.typeIdentifier)).union([oldTypeID])
        return profiles + HealthTypeCatalog.all.filter { !own.contains($0.identifier) }.map(invented)
    }

    /// The analyses `ExploreModel` starts with.
    static var seededProfiles: [TypeProfile] {
        if isUnanalyzed { return [] }
        if isEmpty { return HealthTypeCatalog.all.map(emptyProfile) }
        return populated + (coversAllTypes ? [HealthTypeCatalog.descriptor(for: oldTypeID)].compactMap { $0 }.map(emptyProfile) : [])
    }

    private static let oldTypeID = "HKQuantityTypeIdentifierHeight"

    static var profiles: [TypeProfile] {
        [sleep, heartRate, steps, cyclingDistance, workouts]
    }

    /// The same synthetic population backs the catalog's filters. Without
    /// these facts, a simulator's denied reads leave all other types unknown
    /// and Hide Types Without Data cannot show the five sample profiles alone.
    static func quickFacts(for identifiers: [String]) -> [String: TypeQuickFacts] {
        let population = Dictionary(uniqueKeysWithValues: populated.map { ($0.typeIdentifier, $0) })
        return Dictionary(uniqueKeysWithValues: identifiers.map { id in
            if coversAllTypes, id == oldTypeID {
                return (id, TypeQuickFacts(
                    typeIdentifier: id, earliestStart: daysAgo(2_600), latestStart: daysAgo(1_100),
                    sourceNames: ["Health"]))
            }
            let profile = population[id]
            return (id, TypeQuickFacts(
                typeIdentifier: id, earliestStart: profile?.earliestStart,
                latestStart: profile?.latestStart, sourceNames: profile?.sources.map(\.name) ?? [],
                readableSince: readableSince))
        })
    }

    /// Invented values for the aggregate preview: a wave with some noise, as
    /// daily steps for a sum and as a heart rate for a level.
    static func buckets(for config: AggregateConfig, days: Int) -> [HealthExplorer.AggregateBucket] {
        let unit = config.intervalUnit
        let step: Double = switch unit {
        case .minute: 60
        case .hour: 3_600
        case .day: 86_400
        case .week: 7 * 86_400
        case .month: 30 * 86_400
        }
        let count = min(max(Int(Double(days) * 86_400 / step), 1), 400)
        let end = calendar.startOfDay(for: now).addingTimeInterval(86_400)
        return (0..<count).compactMap { index in
            let start = end.addingTimeInterval(-Double(count - index) * step)
            if let readableSince, start < readableSince { return nil }
            if hasNoRecentValues, days < 365 {
                return HealthExplorer.AggregateBucket(
                    start: start, end: start.addingTimeInterval(step), value: nil, unit: config.unitString)
            }
            if unit == .day, !isMeasured(daysAgo: count - 1 - index) {
                return HealthExplorer.AggregateBucket(
                    start: start, end: start.addingTimeInterval(step), value: nil, unit: config.unitString)
            }
            let wave = sin(Double(index) * 0.9) + 0.6 * sin(Double(index) * 2.3)
            let value: Double
            if coversAllTypes, let range = ranges[shortName(config.typeIdentifier)] {
                value = config.function == .sum
                    ? range.daily * (1 + 0.22 * wave)
                    : range.low + (range.high - range.low) * (0.45 + 0.12 * wave)
            } else {
                value = config.function == .sum ? 8_600 + 1_900 * wave : 74 + 4 * wave
            }
            return HealthExplorer.AggregateBucket(
                start: start, end: start.addingTimeInterval(step), value: value, unit: config.unitString)
        }
    }

    static let calendar = Calendar.current
    static let now = Date()
    static func daysAgo(_ days: Int) -> Date {
        calendar.startOfDay(for: calendar.date(byAdding: .day, value: -days, to: now) ?? now)
    }

    private static func dailyCounts(days: Int, perDay: (Int) -> Int) -> [TypeProfile.DailyCount] {
        (0..<days).reversed().compactMap { offset in
            let count = perDay(offset)
            return count > 0 ? TypeProfile.DailyCount(day: daysAgo(offset), count: count) : nil
        }
    }

    private static func base(
        _ identifier: String, kind: SampleKind, unit: String? = nil, sampleCount: Int, days: Int,
        daily: [TypeProfile.DailyCount]
    ) -> TypeProfile {
        TypeProfile(
            typeIdentifier: identifier, kind: kind, unitString: unit,
            computedAt: now.addingTimeInterval(-3_600), scanDuration: 4.2,
            timeZoneID: TimeZone.current.identifier,
            rangeStart: daysAgo(ExploreModel.lookbackDays), lookbackDays: ExploreModel.lookbackDays,
            sampleCount: sampleCount, earliestStart: daysAgo(days), latestStart: now.addingTimeInterval(-1_800),
            latestEnd: now.addingTimeInterval(-600), spanSeconds: Double(days) * 86_400,
            dailyCounts: daily,
            coverage: TypeProfile.Coverage(
                daysInSpan: days, daysWithSamples: daily.count, fraction: Double(daily.count) / Double(days)),
            sources: [
                TypeProfile.SourceBreakdown(
                    name: "Apple Watch", bundleID: "com.apple.health", count: sampleCount * 4 / 5,
                    earliestStart: daysAgo(days), latestStart: now),
                TypeProfile.SourceBreakdown(
                    name: "iPhone", bundleID: "com.apple.health", count: sampleCount / 5,
                    earliestStart: daysAgo(days - 40), latestStart: daysAgo(3)),
            ],
            devices: [
                TypeProfile.DeviceBreakdown(
                    name: "Apple Watch", model: "Watch", count: sampleCount * 4 / 5,
                    earliestStart: daysAgo(days), latestStart: now),
                TypeProfile.DeviceBreakdown(
                    name: "iPhone", model: "iPhone", count: sampleCount / 5,
                    earliestStart: daysAgo(days - 40), latestStart: daysAgo(3)),
            ])
    }

    static var sleep: TypeProfile {
        let days = ExploreModel.lookbackDays
        let daily = dailyCounts(days: days) { offset in offset % 9 == 4 ? 0 : 14 + (offset * 7) % 11 }
        let total = daily.reduce(0) { $0 + $1.count }
        var profile = base(
            "HKCategoryTypeIdentifierSleepAnalysis", kind: .category, sampleCount: total, days: days, daily: daily)
        let hours: Double = 3_600
        profile.labelCounts = [
            .init(label: "0", rawValue: 0, count: 380, totalDurationSeconds: 380 * 7.8 * hours),
            .init(label: "1", rawValue: 1, count: 42, totalDurationSeconds: 42 * 6.5 * hours),
            .init(label: "2", rawValue: 2, count: 1_930, totalDurationSeconds: 1_930 * 4 * 60),
            .init(label: "3", rawValue: 3, count: 2_610, totalDurationSeconds: 2_610 * 52 * 60),
            .init(label: "4", rawValue: 4, count: 1_120, totalDurationSeconds: 1_120 * 28 * 60),
            .init(label: "5", rawValue: 5, count: 1_480, totalDurationSeconds: 1_480 * 34 * 60),
        ]
        profile.cadence = TypeProfile.Cadence(
            gapCount: total - 1, medianGapSeconds: 31 * 60, p90GapSeconds: 3.2 * hours,
            minGapSeconds: 0, maxGapSeconds: 6 * 86_400, zeroGapCount: 118, isEstimated: true)
        return profile
    }

    static var heartRate: TypeProfile {
        let days = ExploreModel.lookbackDays
        let daily = dailyCounts(days: days) { offset in offset % 13 == 6 ? 0 : 160 + (offset * 37) % 140 }
        let total = daily.reduce(0) { $0 + $1.count }
        var profile = base(
            "HKQuantityTypeIdentifierHeartRate", kind: .quantity, unit: "count/min", sampleCount: total,
            days: days, daily: daily)
        let binCount = 36
        let lower = 38.0, upper = 182.0
        let width = (upper - lower) / Double(binCount)
        let counts = (0..<binCount).map { index -> Int in
            let center = lower + (Double(index) + 0.5) * width
            // A resting hump at ~64 and a broad exercise shoulder at ~120.
            let rest = exp(-pow((center - 64) / 9, 2))
            let active = 0.28 * exp(-pow((center - 122) / 22, 2))
            return Int(Double(total) * (rest + active) / 32)
        }
        profile.values = TypeProfile.ValueDistribution(
            count: total, min: 39, max: 181, mean: 78.4, stddev: 21.6, p5: 52, median: 71, p95: 131,
            isEstimated: true,
            histogram: TypeProfile.Histogram(
                lowerBound: lower, upperBound: upper, binCount: binCount, counts: counts, isEstimated: true))
        profile.cadence = TypeProfile.Cadence(
            gapCount: total - 1, medianGapSeconds: 4 * 60, p90GapSeconds: 11 * 60,
            minGapSeconds: 0, maxGapSeconds: 2.5 * 86_400, zeroGapCount: 2_310, isEstimated: true)
        return profile
    }

    static var steps: TypeProfile {
        let days = ExploreModel.lookbackDays
        let daily = dailyCounts(days: days) { offset in 90 + (offset * 53) % 70 }
        let total = daily.reduce(0) { $0 + $1.count }
        var profile = base(
            "HKQuantityTypeIdentifierStepCount", kind: .quantity, unit: "count", sampleCount: total,
            days: days, daily: daily)
        // Watch step samples: most a few dozen steps, a long tail of walks,
        // and the 1% of imports in the thousands that the axis leaves off.
        let binCount = 40
        let width = 25.0
        let above = total / 100
        let counts = (0..<binCount).map { index in
            Int(Double(total - above) * 0.268 * exp(-Double(index) / 3.2))
        }
        profile.values = TypeProfile.ValueDistribution(
            count: total, min: 1, max: 5_025, mean: 88, stddev: 190, p5: 3, median: 25, p95: 410,
            isEstimated: true,
            histogram: TypeProfile.Histogram(
                lowerBound: 0, upperBound: Double(binCount) * width, binCount: binCount, counts: counts,
                isEstimated: true, aboveCount: above))
        profile.cadence = TypeProfile.Cadence(
            gapCount: total - 1, medianGapSeconds: 83, p90GapSeconds: 14 * 60,
            minGapSeconds: 0, maxGapSeconds: 3 * 86_400, zeroGapCount: 4_120, isEstimated: true)
        return profile
    }

    static var cyclingDistance: TypeProfile {
        let days = ExploreModel.lookbackDays
        // Second-by-second Watch samples on ride days since the spring, and
        // before that the odd ride imported from another app as one sample.
        let daily = dailyCounts(days: days) { offset in
            if offset < 150 { return offset % 3 == 0 ? 2_400 + (offset * 37) % 1_500 : 0 }
            return offset % 11 == 0 ? 1 : 0
        }
        let total = daily.reduce(0) { $0 + $1.count }
        var profile = base(
            "HKQuantityTypeIdentifierDistanceCycling", kind: .quantity, unit: "m", sampleCount: total,
            days: days, daily: daily)
        // Drawn past a long tail: 0 to 8.5 m on quarter-metre bins, with the
        // whole rides (5%, up to 33 km) left off the axis.
        let binCount = 34
        let above = total / 20
        let counts = (0..<binCount).map { index in
            let center = (Double(index) + 0.5) * 0.25
            return Int(Double(total - above) * 0.25 * exp(-pow(center - 5.5, 2) / 4.5) / 3.76)
        }
        profile.values = TypeProfile.ValueDistribution(
            count: total, min: 0, max: 33_458, mean: 42.8, stddev: 910, p5: 0.12, median: 5.69, p95: 8.46,
            isEstimated: true,
            histogram: TypeProfile.Histogram(
                lowerBound: 0, upperBound: 8.5, binCount: binCount, counts: counts, isEstimated: true,
                aboveCount: above))
        profile.cadence = TypeProfile.Cadence(
            gapCount: total - 1, medianGapSeconds: 0.9999, p90GapSeconds: 1.2,
            minGapSeconds: 0, maxGapSeconds: 40 * 86_400, zeroGapCount: 0, isEstimated: true)
        return profile
    }

    static var workouts: TypeProfile {
        let days = ExploreModel.lookbackDays
        let daily = dailyCounts(days: days) { offset in offset % 3 == 0 ? 1 : 0 }
        let total = daily.reduce(0) { $0 + $1.count }
        var profile = base("HKWorkoutTypeIdentifier", kind: .workout, sampleCount: total, days: days, daily: daily)
        profile.labelCounts = [
            .init(label: "running", count: 96, totalDurationSeconds: 96 * 41 * 60),
            .init(label: "cycling", count: 44, totalDurationSeconds: 44 * 73 * 60),
            .init(label: "functional_strength_training", count: 38, totalDurationSeconds: 38 * 35 * 60),
            .init(label: "walking", count: 18, totalDurationSeconds: 18 * 48 * 60),
            .init(label: "yoga", count: 4, totalDurationSeconds: 4 * 30 * 60),
        ]
        profile.workouts = TypeProfile.WorkoutSummary(
            totalDurationSeconds: profile.labelCounts.reduce(0) { $0 + ($1.totalDurationSeconds ?? 0) },
            totalEnergyKcal: 61_200, totalDistanceMeters: 1_420_000)
        profile.cadence = TypeProfile.Cadence(
            gapCount: total - 1, medianGapSeconds: 2 * 86_400, p90GapSeconds: 5 * 86_400,
            minGapSeconds: 3_600, maxGapSeconds: 19 * 86_400, zeroGapCount: 0, isEstimated: false)
        return profile
    }

    /// A year of rings: most days near their goals, some missing, the Move
    /// goal raised half a year ago, and today not over.
    static var rings: [ActivitySummaryRow] {
        (0..<ExploreModel.lookbackDays).reversed().compactMap { offset in
            guard offset % 23 != 17 else { return nil }
            let wave = sin(Double(offset) * 0.9) + 0.6 * sin(Double(offset) * 2.3)
            let part = offset == 0 ? 0.62 : 1
            return ActivitySummaryRow(
                date: daysAgo(offset),
                moveKcal: ((560 + 120 * wave) * part).rounded(), moveGoalKcal: offset < 180 ? 550 : 480,
                exerciseMin: ((34 + 16 * wave) * part).rounded(), exerciseGoalMin: 30,
                standHours: min(((11.6 + 1.6 * wave) * part).rounded(), 16), standGoalHours: 12, moveMode: 0)
        }
    }

    // MARK: - Every type

    private static func shortName(_ identifier: String) -> String {
        identifier.replacingOccurrences(of: "HKQuantityTypeIdentifier", with: "")
    }

    private static func emptyProfile(_ descriptor: HealthTypeDescriptor) -> TypeProfile {
        TypeProfile(
            typeIdentifier: descriptor.identifier, kind: descriptor.kind, unitString: descriptor.unitString,
            computedAt: now.addingTimeInterval(-3_600), timeZoneID: TimeZone.current.identifier,
            rangeStart: daysAgo(ExploreModel.lookbackDays), lookbackDays: ExploreModel.lookbackDays)
    }

    /// A plausible year of any type, as often as the catalog expects it.
    private static func invented(_ descriptor: HealthTypeDescriptor) -> TypeProfile {
        let days = ExploreModel.lookbackDays
        let perDay = max(descriptor.estimatedSamplesPerDay, 1)
        let daily = dailyCounts(days: days) { offset in
            offset % 6 == 2 || !isMeasured(daysAgo: offset) ? 0 : max(perDay * (70 + (offset * 37) % 60) / 100, 1)
        }
        let total = daily.reduce(0) { $0 + $1.count }
        var profile = base(
            descriptor.identifier, kind: descriptor.kind, unit: descriptor.unitString, sampleCount: total,
            days: days, daily: daily)
        profile.readableSince = readableSince
        profile.cadence = TypeProfile.Cadence(
            gapCount: total - 1, medianGapSeconds: 57_600 / Double(perDay), p90GapSeconds: 172_800 / Double(perDay),
            minGapSeconds: 0, maxGapSeconds: 3 * 86_400, zeroGapCount: 0, isEstimated: true)
        switch descriptor.kind {
        case .quantity:
            guard let range = ranges[shortName(descriptor.identifier)] else { break }
            let binCount = 40
            let width = (range.high - range.low) / Double(binCount)
            let counts = (0..<binCount).map { Int(Double(total) * exp(-pow((Double($0) - 17) / 8, 2)) / 14.2) }
            profile.values = TypeProfile.ValueDistribution(
                count: total, min: range.low, max: range.high, mean: range.low + 18 * width, stddev: 6 * width,
                p5: range.low + 7 * width, median: range.low + 17 * width, p95: range.low + 30 * width,
                isEstimated: true,
                histogram: TypeProfile.Histogram(
                    lowerBound: range.low, upperBound: range.high, binCount: binCount, counts: counts,
                    isEstimated: true))
        case .category:
            let isStandHour = descriptor.identifier.hasSuffix("AppleStandHour")
            let only = TypeKnowledge.article(for: descriptor.identifier)?.categoryValues?.first?.value ?? 0
            profile.labelCounts = isStandHour
                ? [.init(label: "0", rawValue: 0, count: total * 3 / 4, totalDurationSeconds: Double(total) * 2_700),
                   .init(label: "1", rawValue: 1, count: total / 4, totalDurationSeconds: Double(total) * 900)]
                : [.init(label: "\(only)", rawValue: only, count: total, totalDurationSeconds: Double(total) * 40)]
        case .ecg:
            profile.labelCounts = [
                .init(label: "sinusRhythm", count: total - 9), .init(label: "inconclusivePoorReading", count: 9),
            ]
        case .stateOfMind:
            profile.labelCounts = [
                .init(label: "momentaryEmotion", count: total * 2 / 3), .init(label: "dailyMood", count: total / 3),
            ]
        case .activitySummary:
            profile.sources = []
            profile.devices = []
        default:
            break
        }
        return profile
    }

    /// Invented readings per type, in catalog units: the lowest, the highest
    /// and, for the types that add up, a day's total.
    private static let ranges: [String: (low: Double, high: Double, daily: Double)] = [
        "ActiveEnergyBurned": (0.1, 12, 540), "BasalEnergyBurned": (0.5, 28, 1_720),
        "AppleExerciseTime": (1, 2, 42), "AppleMoveTime": (1, 2, 75), "AppleStandTime": (1, 5, 160),
        "FlightsClimbed": (1, 6, 11), "DistanceWalkingRunning": (2, 900, 6_800),
        "DistanceSwimming": (25, 100, 1_200), "SwimmingStrokeCount": (8, 30, 620),
        "PhysicalEffort": (1, 11, 0), "TimeInDaylight": (1, 10, 74), "UVExposure": (0, 9, 0),
        "RunningSpeed": (2.1, 4.6, 0), "RunningPower": (170, 340, 0), "RunningStrideLength": (0.8, 1.45, 0),
        "RunningVerticalOscillation": (6.2, 11.4, 0), "RunningGroundContactTime": (205, 310, 0),
        "CyclingSpeed": (2, 13, 0), "CyclingPower": (60, 380, 0), "CyclingCadence": (45, 112, 0),
        "WalkingSpeed": (0.8, 1.7, 0), "WalkingStepLength": (0.55, 0.85, 0),
        "WalkingAsymmetryPercentage": (0, 0.12, 0), "WalkingDoubleSupportPercentage": (0.24, 0.34, 0),
        "NumberOfTimesFallen": (1, 2, 1), "VO2Max": (38, 47, 0),
        "HeartRate": (39, 181, 0), "RestingHeartRate": (49, 68, 0), "WalkingHeartRateAverage": (82, 118, 0),
        "HeartRateVariabilitySDNN": (18, 124, 0), "HeartRateVariabilityRMSSD": (14, 110, 0),
        "HeartRateRecoveryOneMinute": (14, 44, 0), "AtrialFibrillationBurden": (0, 0.04, 0),
        "PeripheralPerfusionIndex": (0.01, 0.08, 0), "BloodPressureSystolic": (104, 138, 0),
        "BloodPressureDiastolic": (64, 90, 0), "OxygenSaturation": (0.92, 1, 0), "RespiratoryRate": (11, 21, 0),
        "BodyTemperature": (36.1, 38.2, 0), "BasalBodyTemperature": (36.1, 36.9, 0),
        "AppleSleepingWristTemperature": (34.6, 36.9, 0), "BloodGlucose": (72, 164, 0),
        "BloodAlcoholContent": (0, 0.0008, 0), "BodyMass": (72.4, 76.8, 0), "BodyMassIndex": (22.4, 23.8, 0),
        "BodyFatPercentage": (0.16, 0.2, 0), "LeanBodyMass": (59.4, 62.1, 0), "WaistCircumference": (0.8, 0.86, 0),
        "EnvironmentalAudioExposure": (32, 94, 0), "HeadphoneAudioExposure": (41, 88, 0),
        "EnvironmentalSoundReduction": (4, 27, 0), "DietaryEnergyConsumed": (60, 980, 2_150),
        "DietaryProtein": (1, 52, 104), "DietaryCarbohydrates": (2, 120, 248), "DietaryFatTotal": (1, 46, 78),
        "DietaryFiber": (0.5, 14, 29), "DietarySugar": (0.5, 40, 58), "DietarySodium": (20, 1_400, 2_260),
        "DietaryCaffeine": (30, 200, 210), "DietaryWater": (120, 750, 2_100),
        "StepCount": (1, 900, 8_600), "DistanceCycling": (1, 9, 14_000),
        "CyclingFunctionalThresholdPower": (215, 262, 0), "DistanceDownhillSnowSports": (20, 1400, 18000),
        "DistanceCrossCountrySkiing": (5, 60, 9400), "CrossCountrySkiingSpeed": (1.2, 5.4, 0),
        "DistanceRowing": (5, 40, 5200), "RowingSpeed": (1.8, 4.6, 0), "DistancePaddleSports": (5, 30, 4300),
        "PaddleSportsSpeed": (0.7, 2.6, 0), "DistanceSkatingSports": (5, 60, 7600),
        "DistanceWheelchair": (2, 240, 4100), "PushCount": (1, 120, 2350), "UnderwaterDepth": (0.5, 18, 0),
        "WaterTemperature": (14, 28, 0), "AppleWalkingSteadiness": (0.72, 0.96, 0),
        "SixMinuteWalkTestDistance": (470, 610, 0), "StairAscentSpeed": (0.24, 0.62, 0),
        "StairDescentSpeed": (0.26, 0.68, 0), "HipCircumference": (0.94, 0.99, 0),
        "AppleSleepingBreathingDisturbances": (0.4, 7, 0), "ForcedVitalCapacity": (3.6, 5.1, 0),
        "ForcedExpiratoryVolume1": (2.9, 4.1, 0), "PeakExpiratoryFlowRate": (390, 560, 0),
        "InhalerUsage": (1, 2, 2), "InsulinDelivery": (0.1, 8, 38), "ElectrodermalActivity": (0.6, 9, 0),
        "NumberOfAlcoholicBeverages": (1, 3, 2), "DietaryFatSaturated": (0.5, 14, 24),
        "DietaryFatMonounsaturated": (0.5, 18, 29), "DietaryFatPolyunsaturated": (0.5, 9, 15),
        "DietaryCholesterol": (5, 190, 280), "DietaryVitaminA": (20, 420, 810),
        "DietaryThiamin": (0.05, 0.6, 1.3), "DietaryRiboflavin": (0.05, 0.7, 1.5),
        "DietaryNiacin": (0.5, 9, 18), "DietaryPantothenicAcid": (0.2, 2.4, 5.2),
        "DietaryVitaminB6": (0.05, 0.8, 1.7), "DietaryBiotin": (1, 14, 31), "DietaryFolate": (10, 180, 390),
        "DietaryVitaminB12": (0.1, 2.6, 4.8), "DietaryVitaminC": (2, 64, 96), "DietaryVitaminD": (0.2, 10, 14),
        "DietaryVitaminE": (0.2, 5, 12), "DietaryVitaminK": (2, 70, 118), "DietaryCalcium": (10, 340, 980),
        "DietaryChloride": (40, 1200, 2700), "DietaryChromium": (1, 14, 32), "DietaryCopper": (30, 420, 1100),
        "DietaryIodine": (3, 70, 152), "DietaryIron": (0.3, 6, 13), "DietaryMagnesium": (8, 130, 340),
        "DietaryManganese": (0.05, 1.1, 2.4), "DietaryMolybdenum": (2, 24, 48),
        "DietaryPhosphorus": (20, 420, 1180), "DietaryPotassium": (40, 980, 2900),
        "DietarySelenium": (2, 30, 62), "DietaryZinc": (0.2, 4.5, 10),
    ]
}
#endif
