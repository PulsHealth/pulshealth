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
                Button(action: start) { Text("Start").frame(maxWidth: .infinity) }
                    .filledButtonStyle()
                    .controlSize(.large)
                    .accessibilityIdentifier("survey.start")
            }
        }
        .padding(.vertical, 6)
    }

    private var detail: String {
        guard round.survey.isSupported else { return "Update \(AppName.current) to answer this." }
        let count = round.survey.questions.count
        return "\(count) \(count == 1 ? "question" : "questions"), due \(Self.day(round.closesAt.addingTimeInterval(-1)))"
    }

    /// "today", "Sunday" within a week, or the date.
    static func day(_ date: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
        if calendar.isDate(date, inSameDayAs: now) { return "today" }
        if let week = calendar.date(byAdding: .day, value: 6, to: now), date < week {
            return date.formatted(.dateTime.weekday(.wide))
        }
        return date.formatted(.dateTime.month(.wide).day())
    }
}

/// A survey whose first question takes one tap, answered right in the inbox.
/// Its other questions are for whoever wants to say more.
struct QuickSurveyCard: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let round: SurveyRound
    let options: [String]
    /// What was just tapped.
    let chosen: String?
    let choose: (String) -> Void
    let addDetails: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                TypeIcon(symbol: icon.symbol, color: icon.color)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: round.survey.questions[0].text).font(.headline)
                    Text(verbatim: round.about?.words ?? round.survey.title).font(.subheadline).foregroundStyle(.secondary)
                }
            }
            .accessibilityElement(children: .combine)
            if let chosen {
                Label { Text(verbatim: chosen).fontWeight(.semibold) } icon: {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                }
                .accessibilityIdentifier("quick.chosen")
            } else {
                // Long words, or large text, go below each other.
                let fits = !typeSize.isAccessibilitySize && options.allSatisfy { $0.count <= 28 / options.count }
                let layout = fits ? AnyLayout(HStackLayout(spacing: 8)) : AnyLayout(VStackLayout(spacing: 8))
                layout {
                    ForEach(options, id: \.self) { option in
                        Button { choose(option) } label: {
                            Text(verbatim: option).fontWeight(.semibold).frame(maxWidth: .infinity, minHeight: 32)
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

extension SurveyOccasion {
    /// "Running, today at 8:12 AM, 31 min"
    var words: String? {
        func time(_ date: Date) -> String {
            date.formatted(.dateTime.hour().minute())
        }
        switch kind {
        case "workout":
            guard let start, let end else { return nil }
            let minutes = Int(end.timeIntervalSince(start) / 60)
            return "\(Self.activity(name)), \(Self.day(start)) at \(time(start)), \(minutes) min"
        case "shortSleep":
            guard let end else { return nil }
            return Calendar.current.isDateInToday(end) ? "Last night" : "The night to \(end.formatted(.dateTime.weekday(.wide)))"
        case "noWorkout": return start.map { "Last workout \(Self.day($0))" }
        case "reading": return end.map { "\(Self.day($0).capitalized(with: .current)) at \(time($0))" }
        default: return nil
        }
    }

    /// "traditionalStrengthTraining" as people write it.
    static func activity(_ name: String?) -> String {
        guard let name, !name.isEmpty, name != "other" else { return "Workout" }
        let words = name.reduce(into: "") { $0 += $1.isUppercase ? " \($1.lowercased())" : String($1) }
        return words.prefix(1).uppercased() + words.dropFirst()
    }

    private static func day(_ date: Date, calendar: Calendar = .current) -> String {
        if calendar.isDateInToday(date) { return "today" }
        if calendar.isDateInYesterday(date) { return "yesterday" }
        let style: Date.FormatStyle = date.timeIntervalSinceNow > -6 * 86_400 ? .dateTime.weekday(.wide) : .dateTime.month().day()
        return "on " + date.formatted(style)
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
            .navigationTitle(step == .sent ? "" : page < questions.count ? round.survey.title : "Check your answers")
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
                    Text(isOnly ? "Send" : "Next").frame(maxWidth: .infinity)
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
        .accessibilityLabel("Question \(page + 1) of \(questions.count)")
    }

    // MARK: - Checking and sending

    private var review: some View {
        List {
            Section {
                ForEach(Array(questions.enumerated()), id: \.element.id) { index, question in
                    Button { page = index } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(verbatim: question.text).font(.footnote).foregroundStyle(.secondary)
                            Text(verbatim: draft.words(for: question) ?? "Skipped").foregroundStyle(.primary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Change this answer")
                }
            }
            Section { LabeledContent("Goes to", value: record.server) }
        }
        .disabled(step == .sending)
        .safeAreaInset(edge: .bottom) {
            LinkContinueBar(
                problem: nil, agreement: nil, isBusy: step == .sending, canContinue: !draft.isEmpty,
                identifier: "survey.send", title: "Send Answers", action: send)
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
            if isWaiting { Text("\(record.business)’s server can’t take them right now. They go by themselves as soon as it can.") }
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

    static let yes = "Yes", no = "No"

    /// With the decimal mark of the person's own region. "82,5" is not 825.
    static func number(_ text: String, locale: Locale = .current) -> Double? {
        let mark = locale.decimalSeparator ?? "."
        let plain = text.replacingOccurrences(of: mark, with: ".").replacingOccurrences(of: ",", with: ".")
        guard !plain.isEmpty, plain.allSatisfy({ $0.isNumber || $0 == "." || $0 == "-" }) else { return nil }
        return Double(plain).flatMap { $0.isFinite ? $0 : nil }
    }

    /// The answer as the check page reads it.
    func words(for question: MemberSurvey.Question) -> String? {
        switch value(for: question) {
        case .number(let number):
            let text = number.formatted(.number.precision(.fractionLength(0...4)).grouping(.never))
            if question.kind == MemberSurvey.Question.Kind.scale.rawValue { return "\(text) of \(question.scale.upperBound)" }
            return question.unit.map { "\(text) \($0)" } ?? text
        case .text(let text): return text
        case .yes(let yes): return yes ? Self.yes : Self.no
        case .choices(let choices): return choices.formatted(.list(type: .and))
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
                TextField("0", text: text)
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
                        Text("\(number)")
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
                if let label = question.minLabel { Text(verbatim: "\(question.scale.lowerBound), \(label)") }
                Spacer(minLength: 20)
                if let label = question.maxLabel { Text(verbatim: "\(question.scale.upperBound), \(label)") }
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
                        Text(verbatim: option).multilineTextAlignment(.leading)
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
            Section("Answered") {
                ForEach(record.doneRounds) { round in
                    LabeledContent {
                        Text(round.answeredAt.formatted(.dateTime.month(.wide).day()))
                    } label: {
                        Text(verbatim: round.title)
                    }
                }
            }
        }
        .navigationTitle("Surveys")
        .navigationBarTitleDisplayMode(.inline)
    }
}
