import SwiftUI
import PulsHealthSync

/// Measures pure read+encode+compress throughput against the real HealthKit store
/// using a throwaway engine (separate anchors, discarding transport), so the real
/// sync state is untouched. This isolates device-side throughput from network and
/// server performance for tuning batch size / concurrency.
struct BenchmarkView: View {
    @Environment(AppModel.self) private var model
    @State private var running = false
    @State private var results: [TypeSyncStatus] = []
    @State private var elapsed: TimeInterval?
    @State private var benchmarkTask: Task<Void, Never>?

    var body: some View {
        List {
            Section {
                Text("Measures how fast this iPhone reads every type you turned on. Nothing is sent, and your syncing doesn’t change.")
                    .font(.caption).foregroundStyle(.secondary)
                if running {
                    Button("Stop", role: .destructive) { benchmarkTask?.cancel() }
                } else {
                    Button("Start Benchmark") { run() }
                        .disabled(model.config.enabledTypes.isEmpty || model.exportBlockedByBackfill)
                    if model.exportBlockedByBackfill {
                        Text("Your history is being sent. Wait for it to finish.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }

            if running {
                Section {
                    HStack {
                        ProgressView().controlSize(.small)
                        Text("Reading from HealthKit…").foregroundStyle(.secondary)
                    }
                }
            }

            if !results.isEmpty {
                Section(elapsed.map {
                    String(localized: "Results — total \($0.shortDuration)", comment: "Section title with the time the measurement took")
                } ?? String(localized: "Results")) {
                    ForEach(results) { result in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(result.descriptor.localizedName)
                            HStack(spacing: 12) {
                                Text("\(result.state.totalSamplesExported.compactString) samples", comment: "A shortened number of health readings: 12K samples")
                                Text("\(result.state.totalBytesUploaded.byteString) gzip", comment: "A file size after gzip compression")
                                if let rate = throughput(result) {
                                    Text("\(Int(rate).formatted())/s", comment: "Readings per second").bold().monospacedDigit()
                                }
                            }
                            .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    if let total = totalRate {
                        LabeledContent("Aggregate throughput", value: String(
                            localized: "\(Int(total).formatted(.number.grouping(.never))) samples/s", comment: "Readings per second"))
                    }
                }
            }
        }
        .navigationTitle("Benchmark")
        .onDisappear { benchmarkTask?.cancel() }
    }

    private func throughput(_ status: TypeSyncStatus) -> Double? {
        guard let elapsed, elapsed > 0 else { return nil }
        return Double(status.state.totalSamplesExported) / elapsed
    }

    private var totalRate: Double? {
        guard let elapsed, elapsed > 0 else { return nil }
        let total = results.reduce(0) { $0 + $1.state.totalSamplesExported }
        return Double(total) / elapsed
    }

    private func run() {
        running = true
        results = []
        elapsed = nil
        let config = model.config
        benchmarkTask = Task {
            let tmp = FileManager.default.temporaryDirectory
                .appendingPathComponent("puls-benchmark-\(UUID())", isDirectory: true)
            // Throwaway state, as HealthExporter does it: an in-memory token
            // store keeps the benchmark's engine away from the app's Keychain
            // item, and its own wake log keeps it from rewriting the app's
            // real wake-log.json while a wake may be open.
            // No recent-window pass: it would send a month twice and the
            // throughput figure would count only the second time.
            let engine = HealthSyncEngine(
                store: SyncStateStore(directory: tmp, tokenStore: InMemoryTokenStore()),
                eventLog: SyncEventLog(directory: tmp),
                wakeLog: WakeLog(directory: tmp),
                recentWindowFirst: false
            )
            var benchConfig = config
            benchConfig.serverURL = nil
            benchConfig.isPaused = false
            await engine.configure(benchConfig)
            await engine.setTransport(DryRunTransport())

            let clock = ContinuousClock()
            let duration = await clock.measure {
                await engine.syncAllEnabled(reason: .manual)
            }
            let snapshot = await engine.snapshot()
            await MainActor.run {
                results = snapshot.sorted {
                    $0.state.totalSamplesExported > $1.state.totalSamplesExported
                }
                elapsed = TimeInterval(duration.components.seconds)
                    + TimeInterval(duration.components.attoseconds) / 1e18
                running = false
            }
            try? FileManager.default.removeItem(at: tmp)
        }
    }
}
