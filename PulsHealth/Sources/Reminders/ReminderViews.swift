import SwiftUI
import UIKit
import UserNotifications

/// Settings → Reminders: the person's own servers.
struct ReminderSettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    private var reminders: ReminderModel { model.reminders }

    var body: some View {
        @Bindable var reminders = model.reminders
        Form {
            Section {
                Toggle("Remind me when data stops", isOn: $reminders.settings.isOn)
                if reminders.settings.isOn {
                    Picker(String(localized: "After", comment: "Followed by “7 days”: when a reminder comes"), selection: $reminders.settings.days) {
                        ForEach(ReminderSettings.choices, id: \.self) { Text("\($0) days").tag($0) }
                    }
                    Toggle("Repeat every week", isOn: $reminders.settings.repeatsWeekly)
                }
            }
            if reminders.settings.isOn { permission }
        }
        .navigationTitle("Reminders")
        .onChange(of: scenePhase, initial: true) { _, phase in
            if phase == .active { Task { await reminders.refreshStatus() } }
        }
    }

    @ViewBuilder private var permission: some View {
        switch reminders.status {
        case .denied:
            Section {
                NotificationSettingsLink()
            } footer: {
                Text("Notifications are off for \(AppName.current).", comment: "%@ is the name of this app")
            }
        case .provisional, .notDetermined:
            Section {
                Button("Allow Sound and Banners") { Task { await reminders.allowAlerts() } }
            }
        default: EmptyView()
        }
    }
}

struct NotificationSettingsLink: View {
    var body: some View {
        Link("Open iPhone Settings", destination: URL(string: UIApplication.openNotificationSettingsURLString)!)
    }
}

/// After a reminder brought the person back, once ever.
struct MoreRemindersView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ReminderQuestion(
            title: String(localized: "Remind you sooner next time?"),
            detail: String(localized: "After 3 days without data, then every week until it’s back.", comment: "When reminders come"),
            accept: String(localized: "Remind Me", comment: "Button"), decline: String(localized: "No Thanks", comment: "Button")
        ) { accepted in
            if accepted { Task { await model.reminders.acceptMore() } } else { model.reminders.offersMore = false }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}

/// One question about notifications, before iOS asks its own.
struct ReminderQuestion: View {
    let title: String
    let detail: String
    let accept: String
    let decline: String
    var problem: String? = nil
    var isBusy = false
    let answer: (Bool) -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                Image(systemName: "bell.badge.fill")
                    .font(.system(size: 44))
                    .foregroundStyle(.tint)
                    .accessibilityHidden(true)
                Text(title).font(.title2.weight(.bold)).accessibilityAddTraits(.isHeader)
                Text(detail).foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 24)
            .padding(.top, 40)
        }
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 4) {
                if let problem { Text(problem).font(.footnote).foregroundStyle(.red) }
                Button { answer(true) } label: {
                    ZStack {
                        Text(accept).opacity(isBusy ? 0 : 1)
                        if isBusy { ProgressView() }
                    }
                    .frame(maxWidth: .infinity)
                }
                .filledButtonStyle()
                .controlSize(.large)
                .accessibilityLabel(accept)
                .accessibilityIdentifier("reminders.accept")
                Button(decline) { answer(false) }
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("reminders.decline")
            }
            .disabled(isBusy)
            .padding(.horizontal, 20)
            .padding(.bottom, 8)
            .frame(maxWidth: 560)
        }
    }
}
