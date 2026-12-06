import SwiftUI

public struct SessionOutcome: Identifiable {
    public var id: String { item.id }
    public let item: BankItem
    public let correct: Bool
    public let picked: String
    public let secs: Int
    public let score: Double

    public init(item: BankItem, correct: Bool, picked: String, secs: Int, score: Double? = nil) {
        self.item = item
        self.correct = correct
        self.picked = picked
        self.secs = secs
        self.score = score ?? (correct ? 1.0 : 0.0)
    }
}

public struct SessionView: View {
    @EnvironmentObject var ctx: AppContext
    @Environment(\.dismiss) var dismiss

    public let title: String
    public let subtitle: String
    public let items: [BankItem]
    public let examMode: Bool
    public let flashcards: Bool
    public let limitSecs: Int
    public let onComplete: ([SessionOutcome]) -> Void

    @State private var idx: Int = 0
    @State private var outcomes: [SessionOutcome] = []
    @State private var pickedIdx: Int? = nil
    @State private var pickedMulti: Set<Int> = []
    @State private var orderedPicks: [Int] = []
    @State private var matrixPicks: [Int: Int] = [:]
    @State private var dropdownPicks: [Int: Int] = [:]
    @State private var entryInput: String = ""
    @State private var revealed: Bool = false
    @State private var entryWasCorrect: Bool = false
    @State private var itemStartTime: Date = Date()
    @State private var sessionStartTime: Date = Date()
    @State private var elapsedSecs: Int = 0
    @State private var receiptChipToOpen: String? = nil
    @State private var attemptedRestore: Bool = false
    @State private var examAnswers: [Int: SessionOutcome] = [:]
    @State private var examFlags: Set<Int> = []
    @State private var showQuestionGrid: Bool = false
    @State private var showExamReview: Bool = false
    @State private var submitted: Bool = false
    @State private var crossOuts: [Int: Set<Int>] = [:]
    @State private var scratchpads: [Int: String] = [:]
    @State private var showScratchpad: Bool = false
    @State private var showCalculator: Bool = false
    @State private var scratchInput: String = ""
    @State private var scratchPos: Int = 0
    @State private var calcInput: String = ""

    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    public init(
        title: String,
        subtitle: String = "",
        items: [BankItem],
        examMode: Bool = false,
        flashcards: Bool = false,
        limitSecs: Int = 0,
        onComplete: @escaping ([SessionOutcome]) -> Void
    ) {
        self.title = title
        self.subtitle = subtitle
        self.items = items
        self.examMode = examMode
        self.flashcards = flashcards
        self.limitSecs = limitSecs
        self.onComplete = onComplete
    }

    public var body: some View {
        VStack(spacing: 0) {
            headerBar
            if idx < items.count {
                let item = items[idx]
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        progressSubheader(for: item)
                        if !item.stimulus.isEmpty {
                            stimulusCard(item.stimulus)
                        }
                        if !item.image.isEmpty {
                            figureCard(item.image)
                        }
                        promptCard(item.prompt)
                        interactionArea(for: item)
                        if examMode {
                            examNavigationControls
                        }
                        if revealed {
                            explanationCard(for: item)
                            Button(action: advance) {
                                Text(idx + 1 < items.count ? "Next →" : "Finish")
                                    .font(.system(size: 16, weight: .bold))
                                    .foregroundColor(.white)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 15)
                                    .background(Color(hex: ctx.pack.accentHex))
                                    .cornerRadius(14)
                            }
                            .padding(.top, 4)
                        }
                    }
                    .padding(16)
                }
            }
        }
        .background(AkselTheme.bg.ignoresSafeArea())
        .onReceive(timer) { _ in
            // Wall-clock time: backgrounding or a dropped timer tick must not
            // hand an exam-timer user free extra minutes.
            elapsedSecs = max(elapsedSecs, Int(Date().timeIntervalSince(sessionStartTime)))
            if limitSecs > 0 && elapsedSecs >= limitSecs {
                timeUp()
            }
        }
        .onAppear {
            restorePausedIfNeeded()
        }
        .sheet(item: Binding(
            get: { receiptChipToOpen.map { ChipSelection(chip: $0) } },
            set: { receiptChipToOpen = $0?.chip }
        )) { sel in
            NavigationStack {
                ManualReaderSheet(chip: sel.chip)
                    .environmentObject(ctx)
            }
        }
        .sheet(isPresented: $showQuestionGrid) {
            NavigationStack {
                examQuestionGrid
            }
        }
        .sheet(isPresented: $showExamReview) {
            NavigationStack {
                examReviewView
            }
        }
        .sheet(isPresented: $showScratchpad) {
            NavigationStack {
                scratchpadView
            }
        }
        .sheet(isPresented: $showCalculator) {
            NavigationStack {
                calculatorView
            }
        }
    }

    // MARK: - Header & Progress

    private var headerBar: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Button(action: { dismiss() }) {
                    Text("←")
                        .font(.system(size: 22, weight: .bold))
                        .foregroundColor(AkselTheme.text)
                }
                Text(title)
                    .font(.system(size: 18, weight: .bold))
                    .foregroundColor(AkselTheme.text)
                Spacer()
                if idx < items.count {
                    let item = items[idx]
                    if examMode {
                        Button(action: { showQuestionGrid = true }) {
                            Text("☷")
                                .font(.system(size: 19, weight: .bold))
                                .foregroundColor(AkselTheme.text)
                        }
                        .accessibilityIdentifier("exam_grid")
                        Button(action: { toggleExamFlag(idx) }) {
                            Text(examFlags.contains(idx) ? "⚑" : "⚐")
                                .font(.system(size: 19, weight: .bold))
                                .foregroundColor(examFlags.contains(idx) ? Color(hex: "#FFD43B") : AkselTheme.dim)
                        }
                        .accessibilityIdentifier("exam_flag")
                    }
                    Button(action: {
                        ctx.stats.toggleBookmark(item.id)
                        ctx.notifyChanged()
                    }) {
                        Text(ctx.stats.isBookmarked(item.id) ? "★" : "☆")
                            .font(.system(size: 20))
                            .foregroundColor(ctx.stats.isBookmarked(item.id) ? Color(hex: "#FFD43B") : Color(hex: "#7B7D82"))
                    }
                }
            }
            if !subtitle.isEmpty {
                Text(subtitle)
                    .font(.system(size: 12))
                    .foregroundColor(AkselTheme.dim)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(AkselTheme.surface)
    }

    private func progressSubheader(for item: BankItem) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(timerText)
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor((limitSecs > 0 && limitSecs - elapsedSecs <= 60) ? Color(hex: "#E05555") : AkselTheme.text)
                Text(examMode ?
                    "Question \(idx + 1) of \(items.count) · \(examAnswers.count) answered" :
                    "Question \(idx + 1) of \(items.count)")
                    .font(.system(size: 13))
                    .foregroundColor(AkselTheme.dim)
                Spacer()
                Text(ctx.pack.label(item.section))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(AkselTheme.dim)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(AkselTheme.surface2)
                    .cornerRadius(8)
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 4)
                        .fill(AkselTheme.track)
                        .frame(height: 6)
                    RoundedRectangle(cornerRadius: 4)
                        .fill(ctx.pack.sectionColor(item.section))
                        .frame(width: geo.size.width * CGFloat(idx + 1) / CGFloat(max(1, items.count)), height: 6)
                }
            }
            .frame(height: 6)
        }
    }

    private var timerText: String {
        if limitSecs > 0 {
            let left = max(0, limitSecs - elapsedSecs)
            return String(format: "⏱ %d:%02d", left / 60, left % 60)
        } else {
            return String(format: "%d:%02d", elapsedSecs / 60, elapsedSecs % 60)
        }
    }

    // MARK: - Mock-exam navigation, flagging, and review

    private var orderedExamAnswers: [SessionOutcome] {
        items.indices.compactMap { examAnswers[$0] }
    }

    private var finalExamResults: [SessionOutcome] {
        items.indices.map { pos in
            examAnswers[pos] ?? SessionOutcome(item: items[pos], correct: false, picked: "", secs: 0)
        }
    }

    private var unansweredExamPositions: [Int] {
        items.indices.filter { examAnswers[$0] == nil }
    }

    private var examNavigationControls: some View {
        VStack(spacing: 10) {
            examToolsRow
            HStack(spacing: 10) {
                Button(action: { goTo(idx - 1) }) {
                    Text("← Back")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundColor(idx == 0 ? AkselTheme.dim : AkselTheme.text)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(AkselTheme.surface)
                        .cornerRadius(12)
                }
                .disabled(idx == 0)
                .accessibilityIdentifier("exam_back")

                Button(action: { showExamReview = true }) {
                    Text("Review")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundColor(Color(hex: ctx.pack.accentHex))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(AkselTheme.surface)
                        .cornerRadius(12)
                }
                .accessibilityIdentifier("exam_review")

                Button(action: advance) {
                    Text(idx + 1 < items.count ? "Next →" : "Review →")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(Color(hex: ctx.pack.accentHex))
                        .cornerRadius(12)
                }
                .accessibilityIdentifier("exam_next")
            }
            if !unansweredExamPositions.isEmpty {
                Text("\(unansweredExamPositions.count) unanswered")
                    .font(.system(size: 12))
                    .foregroundColor(AkselTheme.dim)
                    .frame(maxWidth: .infinity, alignment: .center)
            }
        }
        .padding(.top, 4)
    }

    private var examQuestionGrid: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 54), spacing: 10)], spacing: 10) {
                ForEach(0..<items.count, id: \.self) { pos in
                    let answered = examAnswers[pos] != nil
                    let flagged = examFlags.contains(pos)
                    Button(action: {
                        showQuestionGrid = false
                        goTo(pos)
                    }) {
                        ZStack(alignment: .topTrailing) {
                            Text("\(pos + 1)")
                                .font(.system(size: 15, weight: .bold))
                                .foregroundColor(answered ? .white : AkselTheme.text)
                                .frame(maxWidth: .infinity, minHeight: 46)
                                .background(pos == idx ? Color(hex: ctx.pack.accentHex) :
                                    answered ? Color(hex: "#5B8DEF") : AkselTheme.surface)
                                .overlay(RoundedRectangle(cornerRadius: 10)
                                    .stroke(flagged ? Color(hex: "#FFD43B") : AkselTheme.hairline,
                                            lineWidth: flagged ? 2.5 : 1))
                                .cornerRadius(10)
                            if flagged {
                                Text("⚑")
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundColor(Color(hex: "#FFD43B"))
                                    .padding(3)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("grid_question_\(pos + 1)")
                }
            }
            .padding(16)
        }
        .background(AkselTheme.bg.ignoresSafeArea())
        .navigationTitle("Questions")
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Done") { showQuestionGrid = false }
            }
        }
    }

    private var examReviewView: some View {
        let unanswered = unansweredExamPositions
        let flagged = examFlags.sorted()
        return ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Review before submitting")
                    .font(.system(size: 23, weight: .bold))
                    .foregroundColor(AkselTheme.text)
                HStack(spacing: 10) {
                    reviewCountCard("\(examAnswers.count)", "answered")
                    reviewCountCard("\(unanswered.count)", "unanswered")
                    reviewCountCard("\(flagged.count)", "flagged")
                }
                Button(action: submitExam) {
                    Text(unanswered.isEmpty ? "Submit exam" : "Submit with \(unanswered.count) unanswered")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 15)
                        .background(Color(hex: "#E05555"))
                        .cornerRadius(14)
                }
                .padding(.top, 8)
                .accessibilityIdentifier("exam_submit")

                if !unanswered.isEmpty {
                    Text("Unanswered questions score wrong. Tap one to go back and answer it.")
                        .font(.system(size: 13))
                        .foregroundColor(Color(hex: "#E05555"))
                    ForEach(Array(unanswered.prefix(80)), id: \.self) { pos in
                        reviewJumpRow(pos: pos, label: "Question \(pos + 1)", detail: "Unanswered")
                    }
                }
                if !flagged.isEmpty {
                    Text("Flagged for review")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundColor(AkselTheme.text)
                    ForEach(flagged, id: \.self) { pos in
                        reviewJumpRow(pos: pos, label: "Question \(pos + 1)",
                                      detail: examAnswers[pos] == nil ? "Unanswered" : "Answered")
                    }
                }
            }
            .padding(16)
        }
        .background(AkselTheme.bg.ignoresSafeArea())
        .navigationTitle("Exam review")
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Keep working") { showExamReview = false }
            }
        }
    }

    private func reviewCountCard(_ value: String, _ label: String) -> some View {
        VStack(spacing: 3) {
            Text(value)
                .font(.system(size: 20, weight: .bold))
                .foregroundColor(AkselTheme.text)
            Text(label)
                .font(.system(size: 11))
                .foregroundColor(AkselTheme.dim)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .background(AkselTheme.surface)
        .cornerRadius(12)
    }

    private func reviewJumpRow(pos: Int, label: String, detail: String) -> some View {
        Button(action: {
            showExamReview = false
            goTo(pos)
        }) {
            HStack {
                Text(label)
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(AkselTheme.text)
                Spacer()
                Text(detail)
                    .font(.system(size: 12))
                    .foregroundColor(AkselTheme.dim)
                Text("›")
                    .foregroundColor(Color(hex: ctx.pack.accentHex))
            }
            .padding(12)
            .background(AkselTheme.surface)
            .cornerRadius(10)
        }
        .buttonStyle(.plain)
    }

    private func toggleExamFlag(_ pos: Int) {
        if examFlags.contains(pos) { examFlags.remove(pos) } else { examFlags.insert(pos) }
        persistPause()
    }

    private func goTo(_ pos: Int) {
        guard !items.isEmpty else { return }
        idx = min(max(0, pos), items.count - 1)
        itemStartTime = Date()
        loadDraftForCurrentItem()
        persistPause()
    }

    private func resetDraft() {
        pickedIdx = nil
        pickedMulti = []
        orderedPicks = []
        matrixPicks = [:]
        dropdownPicks = [:]
        entryInput = ""
        revealed = false
        entryWasCorrect = false
    }

    private func loadDraftForCurrentItem() {
        resetDraft()
        guard examMode, let out = examAnswers[idx] else { return }
        let picked = out.picked
        if picked.hasPrefix("@@I:") {
            pickedIdx = Self.decodeIndices(picked, kind: "I").first
        } else if picked.hasPrefix("@@M:") {
            pickedMulti = Set(Self.decodeIndices(picked, kind: "M"))
        } else if picked.hasPrefix("@@O:") {
            orderedPicks = Self.decodeIndices(picked, kind: "O")
        } else if picked.hasPrefix("@@X:") {
            for (row, choice) in Self.decodeIndices(picked, kind: "X").enumerated() {
                matrixPicks[row] = choice
            }
        } else if picked.hasPrefix("@@D:") {
            for (blank, choice) in Self.decodeIndices(picked, kind: "D").enumerated() {
                dropdownPicks[blank] = choice
            }
        } else if picked.hasPrefix("@@T:") {
            entryInput = Self.displayPicked(picked)
        }
    }

    private func isCrossedOut(_ optIdx: Int) -> Bool {
        crossOuts[idx]?.contains(optIdx) == true
    }

    private func toggleCrossOut(_ optIdx: Int) {
        var set = crossOuts[idx] ?? []
        if set.contains(optIdx) { set.remove(optIdx) } else { set.insert(optIdx) }
        crossOuts[idx] = set.isEmpty ? nil : set
    }

    private var examToolsRow: some View {
        HStack(spacing: 10) {
            Button(action: {
                scratchPos = idx
                scratchInput = scratchpads[idx] ?? ""
                showScratchpad = true
            }) {
                Text("Scratchpad")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(AkselTheme.text)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(AkselTheme.surface)
                    .cornerRadius(10)
            }
            if calculatorMode() != "none" {
                Button(action: { showCalculator = true }) {
                    Text(calculatorMode() == "basic" ? "Calculator" : "Sci calculator")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundColor(AkselTheme.text)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(AkselTheme.surface)
                        .cornerRadius(10)
                }
            }
        }
    }

    private var scratchpadView: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Scratchpad · question \(scratchPos + 1)")
                .font(.system(size: 20, weight: .bold))
                .foregroundColor(AkselTheme.text)
            TextEditor(text: $scratchInput)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(8)
                .background(AkselTheme.surface)
                .cornerRadius(12)
            HStack(spacing: 10) {
                Button("Cancel") { showScratchpad = false }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(AkselTheme.surface)
                    .cornerRadius(12)
                Button("Save") {
                    let text = scratchInput.trimmingCharacters(in: .whitespacesAndNewlines)
                    scratchpads[scratchPos] = text.isEmpty ? nil : scratchInput
                    showScratchpad = false
                }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .foregroundColor(.white)
                    .background(Color(hex: ctx.pack.accentHex))
                    .cornerRadius(12)
            }
        }
        .padding(16)
        .background(AkselTheme.bg.ignoresSafeArea())
    }

    /** Calculator policy mirrors the real exam at pack granularity. */
    private func calculatorMode() -> String {
        switch ctx.pack.id {
        case "sat": return "graphing"
        case "act", "ged": return "scientific"
        case "nursing", "ptce": return "basic"
        default: return "none"
        }
    }

    private var calculatorView: some View {
        let mode = calculatorMode()
        var resultParser = ExpressionParser(calcInput, x: 0)
        let result = resultParser.parse()
        let graphable = mode == "graphing" &&
            calcInput.range(of: "x", options: .caseInsensitive) != nil && result != nil
        return ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text(mode == "basic" ? "Calculator" : "Scientific calculator")
                    .font(.system(size: 22, weight: .bold))
                    .foregroundColor(AkselTheme.text)
                TextField(mode == "basic" ? "12.5*4/2" : "sqrt(18)+sin(0.5)", text: $calcInput)
                    .textFieldStyle(.roundedBorder)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
                Text(result.map { String($0) } ?? "Invalid expression")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundColor(result == nil ? Color(hex: "#E05555") : AkselTheme.text)
                if mode != "basic" {
                    Text("Functions: + − × ÷ ^, parentheses, sqrt, sin, cos, tan, log, ln, abs, pi, e" +
                         (mode == "graphing" ? "; use x for graphing" : ""))
                        .font(.system(size: 11))
                        .foregroundColor(AkselTheme.dim)
                }
                if graphable {
                    MiniGraphView(expression: calcInput)
                        .frame(height: 210)
                        .background(AkselTheme.surface)
                        .cornerRadius(12)
                }
                Button("Done") { showCalculator = false }
                    .font(.system(size: 15, weight: .bold))
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(Color(hex: ctx.pack.accentHex))
                    .cornerRadius(12)
            }
            .padding(16)
        }
        .background(AkselTheme.bg.ignoresSafeArea())
    }

    // MARK: - Content Cards

    private func stimulusCard(_ stimulus: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            let lines = stimulus.components(separatedBy: "\n")
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                if trimmed.hasPrefix("|") && trimmed.hasSuffix("|") {
                    let cells = trimmed.split(separator: "|").map { $0.trimmingCharacters(in: .whitespaces) }
                    if !cells.allSatisfy({ $0.allSatisfy({ $0 == "-" || $0 == ":" }) }) {
                        HStack {
                            ForEach(Array(cells.enumerated()), id: \.offset) { _, cell in
                                Text(cell)
                                    .font(.system(size: 13, design: .monospaced))
                                    .foregroundColor(AkselTheme.text)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                        .padding(.vertical, 4)
                        Divider()
                    }
                } else if !trimmed.isEmpty {
                    Text(trimmed)
                        .font(.system(size: 14))
                        .foregroundColor(AkselTheme.dim)
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AkselTheme.surface)
        .cornerRadius(16)
    }

    private func figureCard(_ imageName: String) -> some View {
        Group {
            if let url = AppContext.findPackResourceURL(dir: ctx.currentPackDir, relativePath: "img/\(imageName)"),
               let data = try? Data(contentsOf: url),
               let uiImg = UIImage(data: data) {
                Image(uiImage: uiImg)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity)
                    .padding(12)
                    .background(Color.white)
                    .cornerRadius(16)
            }
        }
    }

    private func promptCard(_ prompt: String) -> some View {
        Text(prompt)
            .font(.system(size: 17, weight: .medium))
            .foregroundColor(AkselTheme.text)
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(AkselTheme.surface)
            .cornerRadius(16)
    }

    // MARK: - Interaction

    @ViewBuilder
    private func interactionArea(for item: BankItem) -> some View {
        if flashcards {
            if !revealed {
                Button(action: { revealed = true }) {
                    Text("Show answer")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(Color(hex: ctx.pack.accentHex))
                        .cornerRadius(14)
                }
            } else {
                HStack(spacing: 12) {
                    Button(action: {
                        recordOutcome(item: item, correct: true, picked: item.answer)
                        advance()
                    }) {
                        Text("Knew it ✓")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundColor(Color(hex: "#07C58C"))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(AkselTheme.correctTint)
                            .cornerRadius(12)
                    }
                    Button(action: {
                        recordOutcome(item: item, correct: false, picked: "")
                        advance()
                    }) {
                        Text("Missed it")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundColor(Color(hex: "#E05555"))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(AkselTheme.wrongTint)
                            .cornerRadius(12)
                    }
                }
            }
        } else if item.entry {
            VStack(spacing: 10) {
                TextField("Type your answer…", text: $entryInput)
                    .textFieldStyle(.roundedBorder)
                    .disabled(revealed)
                if !revealed {
                    Button(action: {
                        let ok = Self.entryMatches(raw: entryInput, expected: item.answer)
                        entryWasCorrect = ok
                        let picked = examMode ? Self.encodePicked("T", [], entryInput) : entryInput
                        recordOutcome(item: item, correct: ok, picked: picked)
                        if !examMode {
                            revealed = true
                        }
                    }) {
                        Text(examMode ? "Save answer" : "Check")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(Color(hex: ctx.pack.accentHex))
                            .cornerRadius(14)
                    }
                }
            }
        } else if item.isMulti || item.isOrdered || item.isMatrix || item.isDropdown {
            structuredInteraction(for: item)
        } else {
            VStack(spacing: 10) {
                ForEach(Array(item.options.enumerated()), id: \.offset) { optIdx, optText in
                    optionRow(item: item, optIdx: optIdx, text: optText)
                }
            }
        }
    }

    // MARK: - Structured formats (multi / ordered / matrix / dropdown)

    /// Exact-match scoring across every part — a half-right grid is wrong,
    /// same as the Android engine and the real exams these formats mirror.
    private func structuredInteraction(for item: BankItem) -> some View {
        VStack(spacing: 10) {
            if item.isMulti {
                Text("Select all that apply")
                    .font(.system(size: 12)).foregroundColor(AkselTheme.dim)
                    .frame(maxWidth: .infinity, alignment: .leading)
                ForEach(Array(item.options.enumerated()), id: \.offset) { optIdx, optText in
                    multiRow(item: item, optIdx: optIdx, text: optText)
                }
                checkButton(enabled: !pickedMulti.isEmpty && !revealed) {
                    let wanted = Set(item.correctIdxs)
                    let rightPicks = pickedMulti.filter { wanted.contains($0) }.count
                    let wrongPicks = pickedMulti.count - rightPicks
                    let score = Double(max(0, rightPicks - wrongPicks)) / Double(max(1, wanted.count))
                    let correct = score >= 0.999
                    let display = pickedMulti.sorted().map { item.options[$0] }.joined(separator: "; ")
                    let encoded = Self.encodePicked("M", pickedMulti.sorted(), display)
                    recordOutcome(item: item, correct: correct,
                                  picked: examMode ? encoded : display,
                                  score: score)
                    if !examMode { revealed = true }
                }
            } else if item.isOrdered {
                Text("Tap the steps in the correct order")
                    .font(.system(size: 12)).foregroundColor(AkselTheme.dim)
                    .frame(maxWidth: .infinity, alignment: .leading)
                ForEach(Array(item.options.enumerated()), id: \.offset) { optIdx, optText in
                    orderedRow(item: item, optIdx: optIdx, text: optText)
                }
                checkButton(enabled: orderedPicks.count == item.options.count && !revealed) {
                    let rightPositions = orderedPicks.indices.filter { orderedPicks[$0] == item.correctIdxs[$0] }.count
                    let score = Double(rightPositions) / Double(max(1, item.correctIdxs.count))
                    let correct = score >= 0.999
                    let display = orderedPicks.map { item.options[$0] }.joined(separator: " -> ")
                    let encoded = Self.encodePicked("O", orderedPicks, display)
                    recordOutcome(item: item, correct: correct,
                                  picked: examMode ? encoded : display,
                                  score: score)
                    if !examMode { revealed = true }
                }
            } else if item.isMatrix {
                ForEach(Array(item.matrixRows.enumerated()), id: \.offset) { rowIdx, rowText in
                    matrixRow(item: item, rowIdx: rowIdx, text: rowText)
                }
                checkButton(enabled: matrixPicks.count == item.matrixRows.count && !revealed) {
                    let rightRows = item.matrixRows.indices.filter { matrixPicks[$0] == item.matrixKey[$0] }.count
                    let score = Double(rightRows) / Double(max(1, item.matrixRows.count))
                    let correct = score >= 0.999
                    let display = item.matrixRows.indices.map { "\(item.matrixRows[$0]): \(item.matrixCols[matrixPicks[$0] ?? 0])" }.joined(separator: "; ")
                    let indices = item.matrixRows.indices.map { matrixPicks[$0] ?? 0 }
                    let encoded = Self.encodePicked("X", indices, display)
                    recordOutcome(item: item, correct: correct,
                                  picked: examMode ? encoded : display,
                                  score: score)
                    if !examMode { revealed = true }
                }
            } else {
                ForEach(Array(item.blanks.enumerated()), id: \.offset) { blankIdx, blankLabel in
                    dropdownRow(item: item, blankIdx: blankIdx, label: blankLabel)
                }
                checkButton(enabled: dropdownPicks.count == item.blanks.count && !revealed) {
                    let rightBlanks = item.blanks.indices.filter { dropdownPicks[$0] == item.dropdownKey[$0] }.count
                    let score = Double(rightBlanks) / Double(max(1, item.blanks.count))
                    let correct = score >= 0.999
                    let display = item.blanks.indices.map { i in "\(item.blanks[i]): \(item.dropdowns[i][dropdownPicks[i] ?? 0])" }.joined(separator: "; ")
                    let indices = item.blanks.indices.map { dropdownPicks[$0] ?? 0 }
                    let encoded = Self.encodePicked("D", indices, display)
                    recordOutcome(item: item, correct: correct,
                                  picked: examMode ? encoded : display,
                                  score: score)
                    if !examMode { revealed = true }
                }
            }
        }
    }

    private func checkButton(enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(examMode ? "Save answer" : "Check")
                .font(.system(size: 16, weight: .bold))
                .foregroundColor(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(enabled ? Color(hex: ctx.pack.accentHex) : AkselTheme.hairline)
                .cornerRadius(14)
        }
        .disabled(!enabled)
    }

    private func multiRow(item: BankItem, optIdx: Int, text: String) -> some View {
        let on = pickedMulti.contains(optIdx)
        let isCorrectOpt = item.correctIdxs.contains(optIdx)
        let bg: Color = {
            guard revealed else { return on ? Color(hex: ctx.pack.accentHex).opacity(0.12) : AkselTheme.surface }
            if isCorrectOpt { return AkselTheme.correctTint }
            if on && !isCorrectOpt { return AkselTheme.wrongTint }
            return AkselTheme.surface
        }()
        return Button(action: {
            guard !revealed else { return }
            if on { pickedMulti.remove(optIdx) } else { pickedMulti.insert(optIdx) }
        }) {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 6)
                        .stroke(revealed && isCorrectOpt ? Color(hex: "#07C58C") : AkselTheme.hairline, lineWidth: 1.5)
                        .frame(width: 24, height: 24)
                    if revealed && isCorrectOpt {
                        RoundedRectangle(cornerRadius: 6).fill(Color(hex: "#07C58C")).frame(width: 24, height: 24)
                        Text("\u{2713}").font(.system(size: 13, weight: .bold)).foregroundColor(.white)
                    } else if !revealed && on {
                        RoundedRectangle(cornerRadius: 6).fill(Color(hex: ctx.pack.accentHex)).frame(width: 24, height: 24)
                        Text("\u{2713}").font(.system(size: 13, weight: .bold)).foregroundColor(.white)
                    } else if revealed && on && !isCorrectOpt {
                        RoundedRectangle(cornerRadius: 6).fill(Color(hex: "#E05555")).frame(width: 24, height: 24)
                        Text("\u{2715}").font(.system(size: 13, weight: .bold)).foregroundColor(.white)
                    }
                }
                Text(text).font(.system(size: 15)).foregroundColor(AkselTheme.text)
                    .strikethrough(isCrossedOut(optIdx), color: AkselTheme.dim)
                    .opacity(isCrossedOut(optIdx) ? 0.45 : 1.0)
                    .multilineTextAlignment(.leading)
                Spacer()
            }
            .padding(14)
            .background(bg)
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(AkselTheme.hairline, lineWidth: 1.5))
            .cornerRadius(14)
        }
        .buttonStyle(.plain)
        .simultaneousGesture(LongPressGesture(minimumDuration: 0.45).onEnded { _ in
            toggleCrossOut(optIdx)
        })
    }

    private func orderedRow(item: BankItem, optIdx: Int, text: String) -> some View {
        let position = orderedPicks.firstIndex(of: optIdx)
        let correctPosition = item.correctIdxs.firstIndex(of: optIdx)
        return Button(action: {
            guard !revealed else { return }
            if position != nil {
                orderedPicks.removeAll { $0 == optIdx }
            } else {
                orderedPicks.append(optIdx)
            }
        }) {
            HStack(spacing: 12) {
                ZStack {
                    Circle()
                        .stroke(AkselTheme.hairline, lineWidth: 1.5)
                        .frame(width: 28, height: 28)
                    if let pos = position {
                        Circle().fill(revealed
                            ? (pos == correctPosition ? Color(hex: "#07C58C") : Color(hex: "#E05555"))
                            : Color(hex: ctx.pack.accentHex)).frame(width: 28, height: 28)
                        Text("\(pos + 1)").font(.system(size: 13, weight: .bold)).foregroundColor(.white)
                    }
                }
                Text(text).font(.system(size: 15)).foregroundColor(AkselTheme.text)
                    .multilineTextAlignment(.leading)
                Spacer()
            }
            .padding(14)
            .background(AkselTheme.surface)
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(AkselTheme.hairline, lineWidth: 1.5))
            .cornerRadius(14)
        }
        .buttonStyle(.plain)
    }

    private func matrixRow(item: BankItem, rowIdx: Int, text: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(text).font(.system(size: 14)).foregroundColor(AkselTheme.text)
                .multilineTextAlignment(.leading)
            HStack(spacing: 8) {
                ForEach(Array(item.matrixCols.enumerated()), id: \.offset) { colIdx, colText in
                    let picked = matrixPicks[rowIdx] == colIdx
                    let correct = item.matrixKey[rowIdx] == colIdx
                    Button(action: {
                        guard !revealed else { return }
                        matrixPicks[rowIdx] = colIdx
                    }) {
                        Text(colText)
                            .font(.system(size: 12, weight: .bold))
                            .foregroundColor(picked ? .white : AkselTheme.text)
                            .padding(.horizontal, 10).padding(.vertical, 8)
                            .background(
                                revealed && correct ? Color(hex: "#07C58C") :
                                revealed && picked && !correct ? Color(hex: "#E05555") :
                                picked ? Color(hex: ctx.pack.accentHex) : AkselTheme.surface)
                            .overlay(RoundedRectangle(cornerRadius: 10).stroke(AkselTheme.hairline, lineWidth: 1))
                            .cornerRadius(10)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(12)
        .background(AkselTheme.surface)
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(AkselTheme.hairline, lineWidth: 1.5))
        .cornerRadius(14)
    }

    private func dropdownRow(item: BankItem, blankIdx: Int, label: String) -> some View {
        HStack(spacing: 10) {
            Text(label).font(.system(size: 14)).foregroundColor(AkselTheme.text)
                .frame(maxWidth: .infinity, alignment: .leading)
            Menu {
                ForEach(Array(item.dropdowns[blankIdx].enumerated()), id: \.offset) { choiceIdx, choice in
                    Button(choice) {
                        guard !revealed else { return }
                        dropdownPicks[blankIdx] = choiceIdx
                    }
                }
            } label: {
                let picked = dropdownPicks[blankIdx]
                let correct = item.dropdownKey[blankIdx]
                Text(picked != nil ? item.dropdowns[blankIdx][picked!] : "Choose\u{2026}")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(
                        revealed ? (picked == correct ? Color(hex: "#07C58C") : Color(hex: "#E05555")) :
                        picked != nil ? Color(hex: ctx.pack.accentHex) : AkselTheme.dim)
                    .padding(.horizontal, 10).padding(.vertical, 8)
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(AkselTheme.hairline, lineWidth: 1))
            }
        }
        .padding(12)
        .background(AkselTheme.surface)
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(AkselTheme.hairline, lineWidth: 1.5))
        .cornerRadius(14)
    }

    private func optionRow(item: BankItem, optIdx: Int, text: String) -> some View {
        let isCorrectOpt = (optIdx == item.correctIdx)
        let isPicked = (pickedIdx == optIdx)
        let bg: Color = {
            guard revealed else {
                return examMode && isPicked ? Color(hex: ctx.pack.accentHex).opacity(0.12) : AkselTheme.surface
            }
            if isCorrectOpt { return AkselTheme.correctTint }
            if isPicked && !isCorrectOpt { return AkselTheme.wrongTint }
            return AkselTheme.surface
        }()
        let border: Color = {
            guard revealed else {
                return examMode && isPicked ? Color(hex: ctx.pack.accentHex) : AkselTheme.hairline
            }
            if isCorrectOpt { return Color(hex: "#07C58C") }
            if isPicked && !isCorrectOpt { return Color(hex: "#E05555") }
            return AkselTheme.hairline
        }()

        return Button(action: {
            guard !revealed else { return }
            pickedIdx = optIdx
            let ok = (optIdx == item.correctIdx)
            let picked = examMode ? Self.encodePicked("I", [optIdx], text) : text
            recordOutcome(item: item, correct: ok, picked: picked)
            if !examMode {
                revealed = true
            }
        }) {
            HStack(spacing: 12) {
                ZStack {
                    Circle()
                        .stroke(border, lineWidth: 1.5)
                        .frame(width: 24, height: 24)
                    if revealed && isCorrectOpt {
                        Circle().fill(Color(hex: "#07C58C")).frame(width: 24, height: 24)
                        Text("✓").font(.system(size: 13, weight: .bold)).foregroundColor(.white)
                    } else if revealed && isPicked && !isCorrectOpt {
                        Circle().fill(Color(hex: "#E05555")).frame(width: 24, height: 24)
                        Text("✕").font(.system(size: 13, weight: .bold)).foregroundColor(.white)
                    } else if examMode && !revealed && isPicked {
                        Circle().fill(Color(hex: ctx.pack.accentHex)).frame(width: 24, height: 24)
                    }
                }
                Text(text)
                    .font(.system(size: 15))
                    .foregroundColor(AkselTheme.text)
                    .strikethrough(isCrossedOut(optIdx), color: AkselTheme.dim)
                    .opacity(isCrossedOut(optIdx) ? 0.45 : 1.0)
                    .multilineTextAlignment(.leading)
                Spacer()
            }
            .padding(14)
            .contentShape(Rectangle())
            .background(bg)
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(border, lineWidth: 1.5))
            .cornerRadius(14)
        }
        .buttonStyle(.plain)
        .simultaneousGesture(LongPressGesture(minimumDuration: 0.45).onEnded { _ in
            toggleCrossOut(optIdx)
        })
        .accessibilityIdentifier("option_\(optIdx)")
    }

    // MARK: - Explanation / Receipt Card

    private func explanationCard(for item: BankItem) -> some View {
        let wasRight: Bool = {
            if item.entry { return entryWasCorrect }
            if let p = pickedIdx { return p == item.correctIdx }
            return true
        }()
        let wrongNoteLines: [String] = item.options.indices.compactMap { idx in
            guard idx != item.correctIdx, idx < item.optionNotes.count else { return nil }
            let note = item.optionNotes[idx]
            return note.isEmpty ? nil : "• \(item.options[idx]) — \(note)"
        }
        return VStack(alignment: .leading, spacing: 8) {
            Text(wasRight ? "Correct! +\(StatsStore.miCorrect) \(ctx.pack.s("unit").isEmpty ? "pts" : ctx.pack.s("unit"))" : "Not quite!")
                .font(.system(size: 15, weight: .bold))
                .foregroundColor(wasRight ? Color(hex: "#07C58C") : Color(hex: "#E05555"))

            if !item.answer.isEmpty {
                Text("“\(item.answer)”")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(AkselTheme.text)
            }
            if !item.quote.isEmpty && item.quote != item.answer {
                Text(item.quote)
                    .font(.system(size: 13))
                    .foregroundColor(AkselTheme.dim)
            }
            if !item.explanation.isEmpty {
                Text(ctx.pack.s("explain_title").isEmpty ? "Why:" : ctx.pack.s("explain_title"))
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(AkselTheme.dim)
                Text(item.explanation)
                    .font(.system(size: 14, design: .serif))
                    .italic()
                    .foregroundColor(AkselTheme.text)
            }
            if !wrongNoteLines.isEmpty {
                Text("Why the wrong choices fail:")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(AkselTheme.dim)
                ForEach(wrongNoteLines, id: \.self) { line in
                    Text(line)
                        .font(.system(size: 13))
                        .foregroundColor(AkselTheme.text)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if !item.chip.isEmpty {
                Button(action: {
                    ctx.stats.tapReceipt()
                    receiptChipToOpen = item.chip
                }) {
                    Text(item.chip.replacingOccurrences(of: "§", with: "").trimmingCharacters(in: .whitespaces))
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(Color(hex: ctx.pack.accentHex))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(AkselTheme.surface2)
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color(hex: ctx.pack.accentHex), lineWidth: 1))
                        .cornerRadius(10)
                }
                .padding(.top, 4)
            }

            Button(action: { reportQuestion(item) }) {
                Text("Report this question")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(AkselTheme.dim)
            }
            .buttonStyle(.plain)
            .padding(.top, 4)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AkselTheme.explTint)
        .cornerRadius(16)
    }

    // MARK: - Helpers

    private func reportQuestion(_ item: BankItem) {
        let email = "info@aksellabs.com"
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "unknown"
        let subject = "Question report — \(ctx.pack.name) — \(item.id)"
        let body = """
        Please fix or review this question.

        App: \(Bundle.main.bundleIdentifier ?? "unknown")
        App version: \(version)
        Pack: \(ctx.pack.name) (\(ctx.pack.id))
        Pack directory: \(ctx.currentPackDir)
        Item id: \(item.id)  (ids can shift; prompt below is the stable match)
        Section: \(item.section)
        Receipt chip: \(item.chip)

        Prompt:
        \(item.prompt)

        Correct answer:
        \(item.answer)

        What is wrong?

        """
        func enc(_ value: String) -> String {
            value.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? value
        }
        guard let url = URL(string: "mailto:\(email)?subject=\(enc(subject))&body=\(enc(body))") else { return }
        #if canImport(UIKit)
        UIApplication.shared.open(url)
        #endif
    }

    private func recordOutcome(item: BankItem, correct: Bool, picked: String, score: Double? = nil) {
        let secs = max(1, Int(Date().timeIntervalSince(itemStartTime)))
        let outcome = SessionOutcome(item: item, correct: correct, picked: picked, secs: secs, score: score)
        if examMode {
            examAnswers[idx] = outcome
        } else {
            outcomes.append(outcome)
            ctx.stats.record(itemId: item.id, section: item.section, correct: correct)
            if correct { ctx.stats.addMiles(StatsStore.miCorrect) }
        }
        persistPause()
    }

    /** Save enough state to resume this exact item sequence. Mock exams save
     *  answers keyed by position plus the current position and flags, so a
     *  candidate can leave mid-review without losing editable work. */
    private func persistPause() {
        let savedOutcomes = examMode ? orderedExamAnswers : outcomes
        ctx.stats.savePaused(StatsStore.Paused(
            cls: title,
            label: title,
            section: nil,
            evalMode: false,
            mockMode: examMode,
            flaggedOnly: false,
            setIdx: 0,
            size: items.count,
            dailyMode: false,
            flashMode: flashcards,
            ids: items.map { $0.id },
            idx: examMode ? idx : outcomes.count,
            outcomes: savedOutcomes.map {
                StatsStore.PausedOutcome(id: $0.item.id, c: $0.correct, p: $0.picked, s: $0.score)
            },
            flags: examMode ? examFlags.sorted() : nil
        ))
    }

    private func restorePausedIfNeeded() {
        guard !attemptedRestore else { return }
        attemptedRestore = true
        guard let paused = ctx.stats.paused(),
              paused.ids == items.map({ $0.id }),
              paused.idx >= 0,
              paused.idx < items.count else { return }

        if examMode {
            var restored: [Int: SessionOutcome] = [:]
            for outcome in paused.outcomes {
                guard let pos = items.firstIndex(where: { $0.id == outcome.id }) else { continue }
                let item = items[pos]
                let base = SessionOutcome(item: item, correct: outcome.c, picked: outcome.p, secs: 1, score: outcome.s)
                restored[pos] = rescoredOutcome(item: item, outcome: base, storedScore: outcome.s)
            }
            examAnswers = restored
            examFlags = Set(paused.flags ?? [])
            idx = paused.idx
            itemStartTime = Date()
            loadDraftForCurrentItem()
            return
        }

        guard paused.idx > 0 else { return }
        var restored: [SessionOutcome] = []
        for outcome in paused.outcomes {
            guard let item = items.first(where: { $0.id == outcome.id }) else { continue }
            restored.append(SessionOutcome(item: item, correct: outcome.c, picked: outcome.p, secs: 1, score: outcome.s))
        }
        guard restored.count == paused.idx else {
            ctx.stats.clearPaused()
            return
        }
        outcomes = restored
        idx = paused.idx
        itemStartTime = Date()
    }

    private func rescoredOutcome(item: BankItem, outcome: SessionOutcome, storedScore: Double?) -> SessionOutcome {
        guard storedScore == nil,
              let score = Self.scoreEncoded(item: item, picked: outcome.picked) else { return outcome }
        return SessionOutcome(item: item,
                              correct: score >= 0.999,
                              picked: outcome.picked,
                              secs: outcome.secs,
                              score: score)
    }

    private func advance() {
        if examMode {
            if idx + 1 < items.count {
                goTo(idx + 1)
            } else {
                showExamReview = true
            }
            return
        }
        resetDraft()
        itemStartTime = Date()
        if idx + 1 < items.count {
            idx += 1
        } else {
            ctx.stats.clearPaused()
            onComplete(outcomes)
        }
    }

    private func submitExam() {
        guard !submitted else { return }
        submitted = true
        showExamReview = false
        showQuestionGrid = false
        ctx.stats.clearPaused()
        onComplete(finalExamResults)
    }

    private func timeUp() {
        if examMode {
            submitExam()
            return
        }
        guard !submitted else { return }
        submitted = true
        for i in outcomes.count..<items.count {
            outcomes.append(SessionOutcome(item: items[i], correct: false, picked: "", secs: 0))
        }
        ctx.stats.clearPaused()
        onComplete(outcomes)
    }

    /** Machine-readable answer encoding used only for mock drafts. The text
     *  after `|` remains human-readable for reports and history. */
    public static func encodePicked(_ kind: String, _ indices: [Int], _ display: String) -> String {
        "@@\(kind):\(indices.map(String.init).joined(separator: ","))|\(display)"
    }

    public static func decodeIndices(_ picked: String, kind: String) -> [Int] {
        let prefix = "@@\(kind):"
        guard picked.hasPrefix(prefix) else { return [] }
        let payload = String(picked.dropFirst(prefix.count))
        guard let head = payload.split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false).first else { return [] }
        if head.isEmpty { return [] }
        return head.split(separator: ",").compactMap { Int($0) }
    }

    public static func displayPicked(_ picked: String) -> String {
        guard picked.hasPrefix("@@"), let pipe = picked.firstIndex(of: "|") else { return picked }
        return String(picked[picked.index(after: pipe)...])
    }

    /** Recompute fractional scores for paused structured answers saved before
     *  score values were persisted. Returns nil for malformed/legacy text. */
    public static func scoreEncoded(item: BankItem, picked: String) -> Double? {
        if picked.hasPrefix("@@I:") {
            guard let idx = decodeIndices(picked, kind: "I").first else { return nil }
            return idx == item.correctIdx ? 1.0 : 0.0
        }
        if picked.hasPrefix("@@T:") {
            return entryMatches(raw: displayPicked(picked), expected: item.answer) ? 1.0 : 0.0
        }
        if picked.hasPrefix("@@M:") {
            let wanted = Set(item.correctIdxs)
            guard !wanted.isEmpty else { return nil }
            let chosen = Set(decodeIndices(picked, kind: "M"))
            let right = chosen.filter { wanted.contains($0) }.count
            let wrong = chosen.count - right
            return Double(max(0, right - wrong)) / Double(wanted.count)
        }
        if picked.hasPrefix("@@O:") {
            let indices = decodeIndices(picked, kind: "O")
            guard indices.count == item.correctIdxs.count, !indices.isEmpty else { return nil }
            let right = indices.indices.filter { indices[$0] == item.correctIdxs[$0] }.count
            return Double(right) / Double(indices.count)
        }
        if picked.hasPrefix("@@X:") {
            let indices = decodeIndices(picked, kind: "X")
            guard indices.count == item.matrixRows.count, !indices.isEmpty else { return nil }
            let right = indices.indices.filter { indices[$0] == item.matrixKey[$0] }.count
            return Double(right) / Double(indices.count)
        }
        if picked.hasPrefix("@@D:") {
            let indices = decodeIndices(picked, kind: "D")
            guard indices.count == item.blanks.count, !indices.isEmpty else { return nil }
            let right = indices.indices.filter { indices[$0] == item.dropdownKey[$0] }.count
            return Double(right) / Double(indices.count)
        }
        return nil
    }

    public static func entryMatches(raw: String, expected: String) -> Bool {
        func parseNum(_ s: String) -> Double? {
            let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
                .replacingOccurrences(of: ",", with: "")
                .replacingOccurrences(of: "$", with: "")
                .replacingOccurrences(of: "%", with: "")
                .replacingOccurrences(of: " ", with: "")
            guard !t.isEmpty else { return nil }
            let parts = t.split(separator: "/")
            if parts.count == 2, let n = Double(parts[0]), let d = Double(parts[1]), d != 0 {
                return n / d
            }
            return Double(t)
        }
        if let a = parseNum(raw), let b = parseNum(expected) {
            return abs(a - b) <= 1e-6 * max(1.0, abs(b))
        }
        return raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .caseInsensitiveCompare(expected.trimmingCharacters(in: .whitespacesAndNewlines)) == .orderedSame
    }
}

/** Small recursive-descent expression parser for the offline exam calculator. */
private struct ExpressionParser {
    private let chars: [Character]
    private let xValue: Double
    private var pos: Int = 0

    init(_ text: String, x: Double = 0) {
        self.chars = Array(text)
        self.xValue = x
    }

    mutating func parse() -> Double? {
        guard let value = expression() else { return nil }
        skip()
        return pos == chars.count ? value : nil
    }

    private mutating func skip() {
        while pos < chars.count && chars[pos].isWhitespace { pos += 1 }
    }

    private mutating func eat(_ ch: Character) -> Bool {
        skip()
        guard pos < chars.count && chars[pos] == ch else { return false }
        pos += 1
        return true
    }

    private mutating func expression() -> Double? {
        guard var value = term() else { return nil }
        while true {
            if eat("+") {
                guard let rhs = term() else { return nil }
                value += rhs
            } else if eat("-") {
                guard let rhs = term() else { return nil }
                value -= rhs
            } else {
                return value
            }
        }
    }

    private mutating func term() -> Double? {
        guard var value = power() else { return nil }
        while true {
            if eat("*") || eat("×") {
                guard let rhs = power() else { return nil }
                value *= rhs
            } else if eat("/") || eat("÷") {
                guard let rhs = power() else { return nil }
                value /= rhs
            } else {
                return value
            }
        }
    }

    private mutating func power() -> Double? {
        guard let base = unary() else { return nil }
        if eat("^") {
            guard let exponent = power() else { return nil }
            return pow(base, exponent)
        }
        return base
    }

    private mutating func unary() -> Double? {
        if eat("+") { return unary() }
        if eat("-") {
            guard let value = unary() else { return nil }
            return -value
        }
        return primary()
    }

    private mutating func primary() -> Double? {
        skip()
        if eat("(") {
            guard let value = expression(), eat(")") else { return nil }
            return value
        }
        guard pos < chars.count else { return nil }
        if chars[pos].isNumber || chars[pos] == "." {
            let start = pos
            while pos < chars.count && (chars[pos].isNumber || chars[pos] == ".") { pos += 1 }
            return Double(String(chars[start..<pos]))
        }
        if chars[pos].isLetter {
            let start = pos
            while pos < chars.count && chars[pos].isLetter { pos += 1 }
            let name = String(chars[start..<pos]).lowercased()
            switch name {
            case "pi": return Double.pi
            case "e": return exp(1.0)
            case "x": return xValue
            case "sqrt": return primary().map { sqrt($0) }
            case "sin": return primary().map { sin($0) }
            case "cos": return primary().map { cos($0) }
            case "tan": return primary().map { tan($0) }
            case "log": return primary().map(log10)
            case "ln": return primary().map { log($0) }
            case "abs": return primary().map { abs($0) }
            default: return nil
            }
        }
        return nil
    }
}

/** Minimal offline f(x) plot used by SAT's graphing-calculator mode. */
private struct MiniGraphView: View {
    let expression: String

    var body: some View {
        Canvas { context, size in
            let samples = 160
            let xMin = -10.0
            let xMax = 10.0
            var points: [(Double, Double)] = []
            var yMin = Double.infinity
            var yMax = -Double.infinity
            for i in 0...samples {
                let x = xMin + (xMax - xMin) * Double(i) / Double(samples)
                var parser = ExpressionParser(expression, x: x)
                guard let y = parser.parse(), y.isFinite, abs(y) < 1_000_000 else { continue }
                points.append((x, y))
                yMin = min(yMin, y)
                yMax = max(yMax, y)
            }
            guard points.count > 1, yMin.isFinite, yMax.isFinite else { return }
            if yMin == yMax { yMin -= 1; yMax += 1 }
            let pad = (yMax - yMin) * 0.08
            yMin -= pad
            yMax += pad
            func sx(_ x: Double) -> CGFloat {
                CGFloat((x - xMin) / (xMax - xMin)) * size.width
            }
            func sy(_ y: Double) -> CGFloat {
                size.height - CGFloat((y - yMin) / (yMax - yMin)) * size.height
            }
            var axes = Path()
            if xMin < 0 && xMax > 0 {
                axes.move(to: CGPoint(x: sx(0), y: 0))
                axes.addLine(to: CGPoint(x: sx(0), y: size.height))
            }
            if yMin < 0 && yMax > 0 {
                axes.move(to: CGPoint(x: 0, y: sy(0)))
                axes.addLine(to: CGPoint(x: size.width, y: sy(0)))
            }
            context.stroke(axes, with: .color(.gray.opacity(0.45)), lineWidth: 1)
            var curve = Path()
            var penDown = false
            for (x, y) in points {
                let point = CGPoint(x: sx(x), y: sy(y))
                if penDown { curve.addLine(to: point) } else { curve.move(to: point) }
                penDown = true
            }
            context.stroke(curve, with: .color(.blue), lineWidth: 2.5)
        }
    }
}

private struct ChipSelection: Identifiable {
    var id: String { chip }
    let chip: String
}
