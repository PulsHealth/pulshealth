import PulsHealthSync
import SwiftUI

/// On the home screen while there is something to answer.
struct SurveyCard: View {
    let round: SurveyRound
    let start: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                TypeIcon(symbol: "checklist", color: .accentColor)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: round.survey.title).font(.headline)
                    Text(detail).font(.subheadline).foregroundStyle(.secondary)
                }
            }
            .accessibilityElement(children: .combine)
            if round.survey.isSupported {
                Button(action: start) { Text(String(localized: LocalizedStringResource("survey.start", defaultValue: "Start", comment: "Button: opens a survey"))).frame(maxWidth: .infinity) }
                    .filledButtonStyle()
                    .controlSize(.large)
                    .accessibilityIdentifier("survey.start")
            }
        }
        .padding(.vertical, 6)
    }

    private var detail: String {
        guard round.survey.isSupported else { return String(localized: "Update \(AppName.current) to answer this.", comment: "%@ is the name of this app") }
        let count = round.survey.questions.count
        guard let day = Self.day(round.closesAt.addingTimeInterval(-1)) else {
            return String(localized: "\(count) questions, due today", comment: "A survey, and the last day to answer it")
        }
        return String(localized: "\(count) questions, due \(day)", comment: "A survey, and the last day to answer it: a weekday or a date such as “March 3”")
    }

    /// Nil for today, "Sunday" within a week, or the date.
    static func day(_ date: Date, now: Date = Date(), calendar: Calendar = .current) -> String? {
        if calendar.isDate(date, inSameDayAs: now) { return nil }
        if let week = calendar.date(byAdding: .day, value: 6, to: now), date < week {
            return date.shown(.dateTime.weekday(.wide))
        }
        return date.shown(.dateTime.month(.wide).day())
    }
}

/// A survey whose first question takes one tap, answered right in the inbox.
/// Its other questions are for whoever wants to say more.
struct QuickSurveyCard: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let round: SurveyRound
    let options: [String]
    private var question: MemberSurvey.Question { round.survey.questions[0] }
    /// What was just tapped.
    let chosen: String?
    let choose: (String) -> Void
    let addDetails: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                TypeIcon(symbol: icon.symbol, color: icon.color)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: question.text).font(.headline)
                    Text(verbatim: round.about?.words ?? round.survey.title).font(.subheadline).foregroundStyle(.secondary)
                }
            }
            .accessibilityElement(children: .combine)
            if let chosen {
                Label { Text(verbatim: question.title(chosen)).fontWeight(.semibold) } icon: {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                }
                .accessibilityIdentifier("quick.chosen")
            } else {
                // Long words, or large text, go below each other.
                let fits = !typeSize.isAccessibilitySize && options.allSatisfy { question.title($0).count <= 28 / options.count }
                let layout = fits ? AnyLayout(HStackLayout(spacing: 8)) : AnyLayout(VStackLayout(spacing: 8))
                layout {
                    ForEach(options, id: \.self) { option in
                        Button { choose(option) } label: {
                            Text(verbatim: question.title(option)).fontWeight(.semibold).frame(maxWidth: .infinity, minHeight: 32)
                        }
                        // Each a button of its own, not the whole row.
                        .buttonStyle(.bordered)
                        .accessibilityIdentifier("quick.\(option)")
                    }
                }
            }
            if round.survey.questions.count > 1 {
                Button("Add Details", action: addDetails)
                    .buttonStyle(.borderless)
                    .frame(minHeight: 32)
                    .accessibilityIdentifier("quick.details")
            }
        }
        .padding(.vertical, 6)
    }

    private var icon: (symbol: String, color: Color) {
        let type = switch round.about?.kind {
        case "workout", "noWorkout": HealthTypeCatalog.workoutIdentifier
        case "shortSleep": "HKCategoryTypeIdentifierSleepAnalysis"
        default: round.survey.when?.type ?? ""
        }
        return HealthTypeCatalog.descriptor(for: type).map { ($0.symbol, $0.group.color) } ?? ("checklist", Color.accentColor)
    }
}

extension MemberSurvey {
    /// The answers to the first question, when one tap is all it takes.
    var quickOptions: [String]? {
        guard isSupported, let first = questions.first, !questions.dropFirst().contains(where: \.required) else { return nil }
        switch Question.Kind(rawValue: first.kind) {
        case .yesno: return [SurveyDraft.yes, SurveyDraft.no]
        case .choice:
            guard let options = first.options, (1...4).contains(options.count), first.multiple != true else { return nil }
            return options
        default: return nil
        }
    }

    /// The answer that one tap gives. Nil for an option that is none.
    func quickAnswer(_ option: String) -> [SurveyAnswers.Answer]? {
        guard quickOptions?.contains(option) == true else { return nil }
        var draft = SurveyDraft(questions: questions)
        draft.choose(option, questions[0])
        return draft.answers
    }
}

extension MemberSurvey.Question {
    /// An option as it is shown. Yes and No are this app's own words, which a
    /// server never sees; every other option is the business's.
    func title(_ option: String) -> String {
        guard kind == Kind.yesno.rawValue else { return option }
        return option == SurveyDraft.yes
            ? String(localized: "Yes", comment: "An answer to a question")
            : String(localized: "No", comment: "An answer to a question")
    }
}

extension SurveyOccasion {
    /// "Running, today at 8:12 AM, 31 min"
    var words: String? {
        switch kind {
        case "workout":
            guard let start, let end else { return nil }
            let minutes = Int(end.timeIntervalSince(start) / 60).shown(.number.grouping(.never))
            return [
                Self.activity(name), Self.moment(start),
                String(localized: "\(minutes) min", comment: "Minutes, short: how long a workout was"),
            ].joinedByCommas
        case "shortSleep":
            guard let end else { return nil }
            return Calendar.current.isDateInToday(end)
                ? String(localized: "Last night", comment: "What a question is about: the sleep")
                : String(localized: "The night to \(end.shown(.dateTime.weekday(.wide)))", comment: "What a question is about: the sleep that ended on this weekday")
        case "noWorkout": return start.map(Self.lastWorkout)
        case "reading": return end.map(Self.reading)
        default: return nil
        }
    }

    /// "traditionalStrengthTraining" as people write it.
    static func activity(_ name: String?) -> String {
        guard let name, !name.isEmpty, name != "other" else { return String(localized: "Workout", comment: "A workout of no particular kind") }
        let words = name.reduce(into: "") { $0 += $1.isUppercase ? " \($1.lowercased())" : String($1) }
        let english = words.prefix(1).uppercased() + words.dropFirst()
        // The table's English has other capitals than this screen.
        return AppLanguage.code == "en" ? english : HealthTypeText.text(.value, name, english: english)
    }

    private enum Day { case today, yesterday, other(String) }

    /// A weekday within the last week, or the date.
    private static func day(_ date: Date, calendar: Calendar = .current) -> Day {
        if calendar.isDateInToday(date) { return .today }
        if calendar.isDateInYesterday(date) { return .yesterday }
        let style: Date.FormatStyle = date.timeIntervalSinceNow > -6 * 86_400 ? .dateTime.weekday(.wide) : .dateTime.month().day()
        return .other(date.shown(style))
    }

    /// "today at 8:12 AM"
    private static func moment(_ date: Date) -> String {
        let time = date.shown(.dateTime.hour().minute())
        return switch day(date) {
        case .today: String(localized: "today at \(time)", comment: "When a workout started, in “Running, today at 8:12 AM, 31 min”")
        case .yesterday: String(localized: "yesterday at \(time)", comment: "When a workout started, in “Running, yesterday at 8:12 AM, 31 min”")
        case .other(let day): String(localized: "on \(day) at \(time)", comment: "When a workout started, in “Running, on Sunday at 8:12 AM, 31 min”: a weekday or a date such as “Mar 3”, then a time")
        }
    }

    private static func lastWorkout(_ date: Date) -> String {
        switch day(date) {
        case .today: String(localized: "Last workout today", comment: "What a question is about: when the last workout was")
        case .yesterday: String(localized: "Last workout yesterday", comment: "What a question is about: when the last workout was")
        case .other(let day): String(localized: "Last workout on \(day)", comment: "What a question is about: a weekday, or a date such as “Mar 3”")
        }
    }

    private static func reading(_ date: Date) -> String {
        let time = date.shown(.dateTime.hour().minute())
        return switch day(date) {
        case .today: String(localized: "Today at \(time)", comment: "What a question is about: when something was measured")
        case .yesterday: String(localized: "Yesterday at \(time)", comment: "What a question is about: when something was measured")
        case .other(let day): String(localized: "On \(day) at \(time)", comment: "What a question is about: a weekday or a date such as “Mar 3”, then a time")
        }
    }
}

/// One question on a page, then all answers once more before they go. A single
/// question goes at once.
struct SurveyView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let record: MemberRecord
    let round: SurveyRound
    private let onSent: () -> Void
    /// What was answered before this opened.
    private let given: SurveyDraft
    private let firstPage: Int
    @State private var draft: SurveyDraft
    @State private var page: Int
    @State private var step = Step.answering
    @State private var asksToClose = false

    private enum Step { case answering, sending, sent }

    /// - Parameter chosen: the one tap that was already given.
    init(record: MemberRecord, round: SurveyRound, chosen: String? = nil, onSent: @escaping () -> Void = {}) {
        self.record = record
        self.round = round
        self.onSent = onSent
        var draft = SurveyDraft(questions: round.survey.questions)
        if let chosen, let first = round.survey.questions.first { draft.choose(chosen, first) }
        _draft = State(initialValue: draft)
        given = draft
        firstPage = chosen == nil ? 0 : 1
        _page = State(initialValue: firstPage)
    }

    private var questions: [MemberSurvey.Question] { round.survey.questions }
    private var isOnly: Bool { questions.count == 1 }

    var body: some View {
        NavigationStack {
            Group {
                if step == .sent { sent }
                else if page < questions.count { question(questions[page]) }
                else { review }
            }
            .navigationTitle(step == .sent ? "" : page < questions.count ? round.survey.title : String(localized: "Check your answers"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    if step == .answering {
                        if page <= firstPage {
                            Button("Cancel") { if draft == given { dismiss() } else { asksToClose = true } }
                        } else {
                            Button("Back", systemImage: "chevron.backward") { page -= 1 }.labelStyle(.iconOnly)
                        }
                    }
                }
            }
            .confirmationDialog("Discard your answers?", isPresented: $asksToClose, titleVisibility: .visible) {
                Button("Discard", role: .destructive) { dismiss() }
            }
        }
        .interactiveDismissDisabled(step == .sending || (step == .answering && draft != given))
    }

    // MARK: - A question

    private func question(_ question: MemberSurvey.Question) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                progress
                VStack(alignment: .leading, spacing: 6) {
                    Text(verbatim: question.text).font(.title2.weight(.bold)).accessibilityAddTraits(.isHeader)
                    if let help = question.help { Text(verbatim: help).foregroundStyle(.secondary) }
                }
                .fixedSize(horizontal: false, vertical: true)
                QuestionInput(question: question, draft: $draft)
                    // Each question starts with a field of its own.
                    .id(question.id)
            }
            .padding(20)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .background(Color(.systemGroupedBackground))
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 4) {
                Button { isOnly ? send() : (page += 1) } label: {
                    Text(isOnly ? "Send" : "Next", comment: "Button under a survey’s question").frame(maxWidth: .infinity)
                }
                    .filledButtonStyle()
                    .controlSize(.large)
                    .disabled(draft.value(for: question) == nil || step == .sending)
                    .accessibilityIdentifier("survey.next")
                if !question.required, !isOnly {
                    Button("Skip This Question") {
                        draft.clear(question)
                        page += 1
                    }
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("survey.skip")
                }
            }
            .linkBar()
        }
    }

    private var progress: some View {
        HStack(spacing: 6) {
            ForEach(questions.indices, id: \.self) { index in
                Capsule().fill(index <= page ? Color.accentColor : Color(.systemGray4)).frame(height: 4)
            }
        }
        .accessibilityElement()
        .accessibilityLabel(Text("Question \(page + 1) of \(questions.count)", comment: "Spoken: which question of a survey is on screen"))
    }

    // MARK: - Checking and sending

    private var review: some View {
        List {
            Section {
                ForEach(Array(questions.enumerated()), id: \.element.id) { index, question in
                    Button { page = index } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(verbatim: question.text).font(.footnote).foregroundStyle(.secondary)
                            Text(verbatim: draft.words(for: question) ?? String(localized: "Skipped", comment: "In place of an answer")).foregroundStyle(.primary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Change this answer")
                }
            }
            Section { LabeledContent(String(localized: "Goes to", comment: "Followed by the server that receives the data"), value: record.server) }
        }
        .disabled(step == .sending)
        .safeAreaInset(edge: .bottom) {
            LinkContinueBar(
                problem: nil, agreement: nil, isBusy: step == .sending, canContinue: !draft.isEmpty,
                identifier: "survey.send", title: String(localized: "Send Answers", comment: "Button"), action: send)
        }
    }

    private func send() {
        step = .sending
        Task {
            await model.memberships.send(
                SurveyAnswers(round, person: record.knownAs, answers: draft.answers), in: record.id)
            step = .sent
            onSent()
        }
    }

    private var sent: some View {
        let isWaiting = model.memberships.connections.first { $0.id == record.id }?.hasUnsentAnswers == true
        return ContentUnavailableView {
            Label {
                Text(isWaiting ? "Your answers are saved" : "Your answers were sent")
            } icon: {
                Image(systemName: isWaiting ? "clock.fill" : "checkmark.circle.fill")
                    .foregroundStyle(isWaiting ? Color.secondary : .green)
            }
        } description: {
            if isWaiting { Text("\(record.business)’s server can’t take them right now. They go by themselves as soon as it can.", comment: "%@ is the name of a business; they and them: the answers") }
        } actions: {
            Button { dismiss() } label: { Text("Done").frame(minWidth: 180) }
                .filledButtonStyle()
                .controlSize(.large)
                .padding(.top, 12)
                .accessibilityIdentifier("survey.done")
        }
    }
}

/// What was answered so far.
struct SurveyDraft: Equatable {
    let questions: [MemberSurvey.Question]
    /// As typed or tapped. Numbers stay text until they are read.
    private var texts: [String: String] = [:]
    private var choices: [String: [String]] = [:]

    init(questions: [MemberSurvey.Question]) { self.questions = questions }

    func text(_ question: MemberSurvey.Question) -> String { texts[question.id] ?? "" }
    mutating func set(_ text: String, for question: MemberSurvey.Question) { texts[question.id] = String(text.prefix(4_000)) }

    func isChosen(_ option: String, _ question: MemberSurvey.Question) -> Bool { choices[question.id]?.contains(option) == true }
    mutating func choose(_ option: String, _ question: MemberSurvey.Question) {
        guard question.multiple == true else { return choices[question.id] = [option] }
        if isChosen(option, question) { choices[question.id]?.removeAll { $0 == option } }
        else { choices[question.id, default: []].append(option) }
    }

    mutating func clear(_ question: MemberSurvey.Question) {
        texts[question.id] = nil
        choices[question.id] = nil
    }

    var isEmpty: Bool { answers.isEmpty }

    var answers: [SurveyAnswers.Answer] {
        questions.compactMap { question in value(for: question).map { SurveyAnswers.Answer(question, $0) } }
    }

    func value(for question: MemberSurvey.Question) -> SurveyAnswers.Value? {
        let text = text(question).trimmingCharacters(in: .whitespacesAndNewlines)
        switch MemberSurvey.Question.Kind(rawValue: question.kind) {
        case .text: return text.isEmpty ? nil : .text(text)
        case .number: return Self.number(text).map(SurveyAnswers.Value.number)
        case .scale: return choices[question.id]?.first.flatMap(Double.init).map(SurveyAnswers.Value.number)
        case .yesno: return choices[question.id]?.first.map { .yes($0 == Self.yes) }
        case .choice:
            // In the order they were asked, not tapped.
            let chosen = (question.options ?? []).filter { isChosen($0, question) }
            return chosen.isEmpty ? nil : .choices(chosen)
        case nil: return nil
        }
    }

    /// What a tap is kept as, not what is shown (`Question.title`).
    static let yes = "Yes", no = "No"

    /// With the decimal mark of the person's own region. "82,5" is not 825.
    static func number(_ text: String, locale: Locale = .current) -> Double? {
        let mark = locale.decimalSeparator ?? "."
        // Typed on any keyboard: "٨٢٫٥" is 82.5.
        let plain = String(text.map { $0.wholeNumberValue.map { Character(String($0)) } ?? $0 })
            .replacingOccurrences(of: mark, with: ".").replacingOccurrences(of: ",", with: ".").replacingOccurrences(of: "٫", with: ".")
        guard !plain.isEmpty, plain.allSatisfy({ $0.isNumber || $0 == "." || $0 == "-" }) else { return nil }
        return Double(plain).flatMap { $0.isFinite ? $0 : nil }
    }

    /// The answer as the check page reads it.
    func words(for question: MemberSurvey.Question) -> String? {
        switch value(for: question) {
        case .number(let number):
            let text = number.shown(.number.precision(.fractionLength(0...4)).grouping(.never))
            if question.kind == MemberSurvey.Question.Kind.scale.rawValue { return String(localized: "\(text) of \(question.scale.upperBound.shown())", comment: "An answer on a scale: “7 of 10”") }
            return question.unit.map { "\(text) \($0)" } ?? text
        case .text(let text): return text
        case .yes(let yes): return question.title(yes ? Self.yes : Self.no)
        case .choices(let choices): return choices.joinedByAnd
        case nil: return nil
        }
    }
}

struct QuestionInput: View {
    let question: MemberSurvey.Question
    @Binding var draft: SurveyDraft
    @FocusState private var isTyping: Bool

    private var text: Binding<String> {
        Binding(get: { draft.text(question) }, set: { draft.set($0, for: question) })
    }

    var body: some View {
        switch MemberSurvey.Question.Kind(rawValue: question.kind) {
        case .scale: scale
        case .text:
            TextField("Your answer", text: text, axis: .vertical)
                .lineLimit(4...12)
                .padding(16)
                .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 14))
                .focused($isTyping)
                .onAppear { isTyping = true }
                .accessibilityIdentifier("survey.text")
        case .number:
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                TextField(String("0"), text: text)
                    .keyboardType(.decimalPad)
                    .font(.system(.largeTitle, design: .rounded).weight(.bold))
                    .multilineTextAlignment(.center)
                    .fixedSize() // As wide as the number, so that its unit stays next to it.
                    .focused($isTyping)
                    .onAppear { isTyping = true }
                    .accessibilityIdentifier("survey.number")
                if let unit = question.unit {
                    Text(verbatim: unit).font(.title2).foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 20)
            .frame(maxWidth: .infinity)
            .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 14))
            .onTapGesture { isTyping = true }
        case .choice: options(question.options ?? [])
        case .yesno: options([SurveyDraft.yes, SurveyDraft.no])
        case nil: EmptyView()
        }
    }

    private var scale: some View {
        VStack(spacing: 10) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 5), spacing: 10) {
                ForEach(question.scale, id: \.self) { number in
                    let isChosen = draft.isChosen("\(number)", question)
                    Button { draft.choose("\(number)", question) } label: {
                        Text(verbatim: number.shown())
                            .font(.title3.weight(.semibold))
                            .minimumScaleFactor(0.6)
                            .frame(maxWidth: .infinity, minHeight: 56)
                            .foregroundStyle(isChosen ? Color.white : .primary)
                            .background(isChosen ? Color("FilledButton") : Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 14))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isChosen ? .isSelected : [])
                }
            }
            HStack(alignment: .top) {
                if let label = question.minLabel { Text(verbatim: "\(question.scale.lowerBound.shown()), \(label)") }
                Spacer(minLength: 20)
                if let label = question.maxLabel { Text(verbatim: "\(question.scale.upperBound.shown()), \(label)") }
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
        }
    }

    private func options(_ options: [String]) -> some View {
        VStack(spacing: 10) {
            ForEach(options, id: \.self) { option in
                let isChosen = draft.isChosen(option, question)
                Button { draft.choose(option, question) } label: {
                    HStack {
                        Text(verbatim: question.title(option)).multilineTextAlignment(.leading)
                        Spacer()
                        Image(systemName: isChosen ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(isChosen ? Color.accentColor : Color(.systemGray3))
                    }
                    .padding(16)
                    .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 14))
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isChosen ? .isSelected : [])
            }
            if question.multiple == true {
                Text("Choose as many as you like.").font(.footnote).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

struct AnsweredSurveysView: View {
    let record: MemberRecord

    var body: some View {
        List {
            Section {
                ForEach(record.doneRounds) { round in
                    LabeledContent {
                        Text(round.answeredAt.shown(.dateTime.month(.wide).day()))
                    } label: {
                        Text(verbatim: round.title)
                    }
                }
            } header: {
                Text("Answered", comment: "Above surveys and requests")
            }
        }
        .navigationTitle("Surveys")
        .navigationBarTitleDisplayMode(.inline)
    }
}
