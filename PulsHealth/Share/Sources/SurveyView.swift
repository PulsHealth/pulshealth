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

/// One question on a page, then all answers once more before they go.
struct SurveyView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let record: MemberRecord
    let round: SurveyRound
    @State private var draft: SurveyDraft
    @State private var page = 0
    @State private var step = Step.answering
    @State private var asksToClose = false

    private enum Step { case answering, sending, sent }

    init(record: MemberRecord, round: SurveyRound) {
        self.record = record
        self.round = round
        _draft = State(initialValue: SurveyDraft(questions: round.survey.questions))
    }

    private var questions: [MemberSurvey.Question] { round.survey.questions }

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
                        if page == 0 {
                            Button("Cancel") { if draft.isEmpty { dismiss() } else { asksToClose = true } }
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
        .interactiveDismissDisabled(step == .sending || (step == .answering && !draft.isEmpty))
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
                Button { page += 1 } label: { Text("Next").frame(maxWidth: .infinity) }
                    .filledButtonStyle()
                    .controlSize(.large)
                    .disabled(draft.value(for: question) == nil)
                    .accessibilityIdentifier("survey.next")
                if !question.required {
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
                    .multilineTextAlignment(question.unit == nil ? .center : .trailing)
                    .focused($isTyping)
                    .onAppear { isTyping = true }
                    .accessibilityIdentifier("survey.number")
                if let unit = question.unit {
                    Text(verbatim: unit).font(.title2).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(.vertical, 20)
            .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 14))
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
