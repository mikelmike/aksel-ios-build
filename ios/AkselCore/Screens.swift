import SwiftUI
import PDFKit
import UniformTypeIdentifiers

struct ProgressExportDocument: FileDocument {
    static var readableContentTypes: [UTType] { [UTType.json] }
    var data: Data

    init(data: Data) { self.data = data }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

// MARK: - Root Router

public struct RootRouterView: View {
    @EnvironmentObject var ctx: AppContext

    public init() {}

    public var body: some View {
        if ctx.isMultiState && !ctx.hasPickedState {
            StatePickView(isSwitching: false)
        } else if !ctx.stats.setupDone {
            SetupView()
        } else if !ctx.stats.diagnosticDismissed && ctx.stats.examHistory().isEmpty {
            DiagnosticFlowView()
        } else if ctx.pack.tabsUi {
            TabsShellView()
        } else {
            TodayBoardView()
        }
    }
}

// MARK: - Disclaimer & Official Sources Views (Apple / Play Policy Parity)

public struct DisclaimerCardView: View {
    public let pack: Pack

    public init(pack: Pack) {
        self.pack = pack
    }

    private var disclaimer: String {
        let d = pack.s("disclaimer")
        return d.isEmpty ? pack.s("terms") : d
    }

    private var sourceLines: [(label: String, url: URL?)] {
        let raw = pack.s("sources")
        guard !raw.isEmpty else { return [] }
        return raw.components(separatedBy: "\n").compactMap { line in
            let t = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !t.isEmpty else { return nil }
            if let range = t.range(of: #"https?://\S+"#, options: .regularExpression),
               let url = URL(string: String(t[range])) {
                let lbl = t[..<range.lowerBound].trimmingCharacters(in: CharacterSet(charactersIn: " :•-"))
                return (lbl.isEmpty ? url.absoluteString : lbl, url)
            }
            return (t, nil)
        }
    }

    public var body: some View {
        if !disclaimer.isEmpty || !sourceLines.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text("Disclaimer & Sources")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(Color(hex: pack.accentHex))
                if !disclaimer.isEmpty {
                    Text(disclaimer)
                        .font(.system(size: 12))
                        .foregroundColor(AkselTheme.dim)
                }
                ForEach(Array(sourceLines.enumerated()), id: \.offset) { _, src in
                    if let url = src.url {
                        Link(destination: url) {
                            Text("• \(src.label): \(url.absoluteString)")
                                .font(.system(size: 11))
                                .foregroundColor(Color(hex: pack.accentHex))
                                .multilineTextAlignment(.leading)
                        }
                    } else {
                        Text(src.label)
                            .font(.system(size: 11))
                            .foregroundColor(AkselTheme.dim)
                    }
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(AkselTheme.surface)
            .cornerRadius(16)
        }
    }
}

public struct DisclaimerFooterView: View {
    public let pack: Pack
    @State private var showSheet = false

    public init(pack: Pack) {
        self.pack = pack
    }

    public var body: some View {
        let line = pack.s("footer_disclaimer")
        if !line.isEmpty {
            Button(action: { showSheet = true }) {
                Text("\(line)  ·  Sources")
                    .font(.system(size: 11))
                    .foregroundColor(AkselTheme.dim)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
            }
            .buttonStyle(.plain)
            .sheet(isPresented: $showSheet) {
                NavigationStack {
                    ScrollView {
                        DisclaimerCardView(pack: pack)
                            .padding(16)
                    }
                    .background(AkselTheme.bg.ignoresSafeArea())
                    .navigationTitle("Disclaimer & Sources")
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Close") { showSheet = false }
                        }
                    }
                }
            }
        }
    }
}

// MARK: - State Picker (Permit 11-state pack)

public struct StatePickView: View {
    @EnvironmentObject var ctx: AppContext
    @Environment(\.dismiss) var dismiss
    public let isSwitching: Bool

    public init(isSwitching: Bool = false) {
        self.isSwitching = isSwitching
    }

    public var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    let pickSub = ctx.pack.s("pick_sub").isEmpty
                        ? "Every state's test is different — your app loads the public driver handbook for yours."
                        : ctx.pack.s("pick_sub")
                    Text(pickSub)
                        .font(.system(size: 14))
                        .foregroundColor(AkselTheme.dim)
                        .padding(.bottom, 4)

                    ForEach(ctx.states) { st in
                        Button(action: {
                            ctx.selectState(st.dir)
                            if isSwitching { dismiss() }
                        }) {
                            HStack {
                                Text(st.label)
                                    .font(.system(size: 16, weight: .bold))
                                    .foregroundColor(AkselTheme.text)
                                Spacer()
                                Text("›")
                                    .font(.system(size: 20, weight: .bold))
                                    .foregroundColor(Color(hex: ctx.pack.accentHex))
                            }
                            .padding(16)
                            .background(AkselTheme.surface)
                            .cornerRadius(16)
                        }
                        .buttonStyle(.plain)
                    }

                    DisclaimerCardView(pack: ctx.pack)
                        .padding(.top, 8)
                }
                .padding(16)
            }
            .background(AkselTheme.bg.ignoresSafeArea())
            .navigationTitle(ctx.pack.s("pick_title").isEmpty ? "Pick your state" : ctx.pack.s("pick_title"))
        }
    }
}

// MARK: - First-Run Setup

public struct SetupView: View {
    @EnvironmentObject var ctx: AppContext
    @State private var goal: Int = 10
    @State private var pickedOptionalSecs: Set<String> = []
    @State private var initialized = false

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text(ctx.pack.s("setup_title").isEmpty ? ctx.pack.name : ctx.pack.s("setup_title"))
                    .font(.system(size: 28, weight: .bold))
                    .foregroundColor(AkselTheme.text)

                VStack(spacing: 10) {
                    Text(ctx.pack.s("mascot").isEmpty ? "📘" : ctx.pack.s("mascot"))
                        .font(.system(size: 44))
                    Text(ctx.pack.s("setup_tagline").isEmpty ? "Every answer carries its source." : ctx.pack.s("setup_tagline"))
                        .font(.system(size: 18, weight: .bold))
                        .multilineTextAlignment(.center)
                    if !ctx.pack.s("setup_sub").isEmpty {
                        Text(ctx.pack.s("setup_sub"))
                            .font(.system(size: 14))
                            .foregroundColor(AkselTheme.dim)
                            .multilineTextAlignment(.center)
                    }
                    if !ctx.pack.s("setup_coverage").isEmpty {
                        Text(ctx.pack.s("setup_coverage"))
                            .font(.system(size: 12))
                            .foregroundColor(AkselTheme.dim)
                            .multilineTextAlignment(.center)
                    }
                }
                .padding(20)
                .frame(maxWidth: .infinity)
                .background(AkselTheme.surface)
                .cornerRadius(18)

                if !ctx.pack.optionalSections.isEmpty {
                    Text(ctx.pack.s("scope_prompt").isEmpty ? "What are you testing for?" : ctx.pack.s("scope_prompt"))
                        .font(.system(size: 14))
                        .foregroundColor(AkselTheme.dim)
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                        ForEach(ctx.pack.optionalSections, id: \.self) { sec in
                            let on = pickedOptionalSecs.contains(sec)
                            Button(action: {
                                if on { pickedOptionalSecs.remove(sec) }
                                else { pickedOptionalSecs.insert(sec) }
                            }) {
                                Text(ctx.pack.label(sec))
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundColor(on ? .white : AkselTheme.text)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 10)
                                    .background(on ? ctx.pack.sectionColor(sec) : AkselTheme.surface2)
                                    .cornerRadius(12)
                            }
                        }
                    }
                }

                Text("Daily goal — cards per day")
                    .font(.system(size: 14))
                    .foregroundColor(AkselTheme.dim)
                HStack(spacing: 10) {
                    ForEach([5, 10, 20], id: \.self) { g in
                        Button(action: { goal = g }) {
                            Text("\(g)")
                                .font(.system(size: 16, weight: .bold))
                                .foregroundColor(goal == g ? .white : AkselTheme.text)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                                .background(goal == g ? Color(hex: ctx.pack.accentHex) : AkselTheme.surface)
                                .cornerRadius(12)
                        }
                    }
                }

                Button(action: {
                    ctx.stats.dailyGoal = goal
                    if pickedOptionalSecs.count == ctx.pack.optionalSections.count {
                        ctx.stats.enabledSections = nil
                    } else {
                        ctx.stats.enabledSections = ctx.pack.coreSections.union(pickedOptionalSecs)
                    }
                    ctx.stats.setupDone = true
                    ctx.notifyChanged()
                }) {
                    Text("Start →")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                        .background(Color(hex: ctx.pack.accentHex))
                        .cornerRadius(16)
                }
                .padding(.top, 10)
                .accessibilityIdentifier("setup_start")

                DisclaimerCardView(pack: ctx.pack)
            }
            .padding(20)
        }
        .background(AkselTheme.bg.ignoresSafeArea())
        .onAppear {
            if !initialized {
                pickedOptionalSecs = Set(ctx.pack.optionalSections)
                initialized = true
            }
        }
    }
}

// MARK: - Diagnostic Gate Flow

public struct DiagnosticFlowView: View {
    @EnvironmentObject var ctx: AppContext
    @State private var finishedOutcomes: [SessionOutcome]? = nil

    public var body: some View {
        if let results = finishedOutcomes {
            let earned = results.reduce(0.0) { $0 + $1.score }
            let fractional = results.contains { $0.score > 0.0 && $0.score < 1.0 }
            let right = Int(earned.rounded())
            let rightLabel = fractional ? (earned.truncatingRemainder(dividingBy: 1) == 0 ? String(Int(earned)) : String(format: "%.1f", earned)) : String(right)
            let pct = results.isEmpty ? 0 : Int((100.0 * earned / Double(results.count)).rounded())
            VStack(spacing: 20) {
                Spacer()
                Text("Your Result")
                    .font(.system(size: 28, weight: .bold))
                VStack(spacing: 12) {
                    Text("\(pct)%")
                        .font(.system(size: 36, weight: .bold))
                        .foregroundColor(Color(hex: ctx.pack.accentHex))
                    Text("Baseline score")
                        .font(.system(size: 16, weight: .bold))
                    Text("Correct Answers  \(rightLabel)/\(results.count)")
                        .font(.system(size: 14))
                        .foregroundColor(AkselTheme.dim)
                }
                .padding(24)
                .frame(maxWidth: .infinity)
                .background(AkselTheme.cardTint)
                .cornerRadius(20)

                Button(action: {
                    ctx.notifyChanged()
                }) {
                    Text("Start studying →")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                        .background(Color(hex: ctx.pack.accentHex))
                        .cornerRadius(16)
                }
                Spacer()
            }
            .padding(20)
            .background(AkselTheme.bg.ignoresSafeArea())
        } else {
            VStack(spacing: 0) {
                HStack {
                    Spacer()
                    Button("Skip to home") {
                        ctx.stats.diagnosticDismissed = true
                        ctx.notifyChanged()
                    }
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(Color(hex: ctx.pack.accentHex))
                    .padding(.trailing, 16)
                    .padding(.top, 8)
                    .accessibilityIdentifier("skip_diagnostic")
                }
                .background(AkselTheme.surface)

                SessionView(
                    title: "Diagnostic Test",
                    subtitle: "\(ctx.pack.evalSize) questions across the board — every answer shows why.",
                    items: Array(ctx.planner.examSession(size: ctx.pack.evalSize, seed: ctx.stats.examAttempts()).prefix(ctx.pack.evalSize)),
                    examMode: false
                ) { results in
                    let right = Int(results.reduce(0.0) { $0 + $1.score }.rounded())
                    var bySec: [String: (Int, Int)] = [:]
                    for r in results {
                        let cur = bySec[r.item.section] ?? (0, 0)
                        bySec[r.item.section] = (cur.0 + (r.correct ? 1 : 0), cur.1 + 1)
                    }
                    ctx.stats.completeSession(cards: results.count)
                    ctx.stats.noteSessionResult(right: right, total: results.count)
                    ctx.stats.recordExamRun(
                        right: right,
                        total: results.count,
                        bySection: bySec,
                        missed: results.filter { !$0.correct }.map { ($0.item.id, SessionView.displayPicked($0.picked)) },
                        run: results.map { ($0.item.id, $0.correct) },
                        kind: StatsStore.examDiagnostic
                    )
                    finishedOutcomes = results
                }
            }
        }
    }
}

// MARK: - Tabs Shell (SAT, ACT, GED)

public struct TabsShellView: View {
    @EnvironmentObject var ctx: AppContext
    @State private var selectedTab: Int = 0

    public var body: some View {
        TabView(selection: $selectedTab) {
            HomeTabView(switchToTest: { selectedTab = 1 })
                .tabItem { Label("Study", systemImage: "book.fill") }
                .tag(0)

            TestMenuTabView()
                .tabItem { Label("Test", systemImage: "checkmark.seal.fill") }
                .tag(1)

            QuizMenuTabView()
                .tabItem { Label("Quiz", systemImage: "bolt.fill") }
                .tag(2)

            NavigationStack {
                ManualReaderSheet(chip: nil, embedded: true)
                    .environmentObject(ctx)
            }
                .tabItem { Label("Reference", systemImage: "book.closed.fill") }
                .tag(3)

            StatsTabView()
                .tabItem { Label("Statistics", systemImage: "chart.bar.fill") }
                .tag(4)
        }
        .tint(Color(hex: ctx.pack.accentHex))
    }
}

public struct HomeTabView: View {
    @EnvironmentObject var ctx: AppContext
    public let switchToTest: () -> Void
    @State private var activeSession: ActiveSessionConfig? = nil
    @State private var showSettings = false

    private var passingChance: Int {
        var right = 0, total = 0
        for sec in ctx.pack.orderedSections(bank: ctx.bank) {
            let (c, a) = ctx.stats.sectionScore(sec)
            right += c; total += a
        }
        return total > 0 ? (100 * right + total / 2) / total : 0
    }

    public var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Good day")
                                .font(.system(size: 26, weight: .bold))
                            Text(ctx.pack.name)
                                .font(.system(size: 13))
                                .foregroundColor(AkselTheme.dim)
                        }
                        Spacer()
                        Text("🔥 \(ctx.stats.streak())")
                            .font(.system(size: 15, weight: .bold))
                        Button(action: { showSettings = true }) {
                            Image(systemName: "line.3.horizontal")
                                .font(.system(size: 22, weight: .bold))
                                .foregroundColor(AkselTheme.text)
                        }
                        .padding(.leading, 8)
                    }

                    // Passing chance card
                    HStack(spacing: 14) {
                        ZStack {
                            Circle().stroke(Color.white.opacity(0.6), lineWidth: 6).frame(width: 56, height: 56)
                            Text("\(passingChance)%")
                                .font(.system(size: 14, weight: .bold))
                                .foregroundColor(Color(hex: ctx.pack.accentHex))
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(ctx.pack.name) Passing Chance")
                                .font(.system(size: 15, weight: .bold))
                            Text(passingChance >= 70 ? "Level: Strong" : (passingChance > 0 ? "Level: Improver" : "Take a quiz to map your level"))
                                .font(.system(size: 12))
                                .foregroundColor(AkselTheme.dim)
                        }
                        Spacer()
                        Button(action: {
                            let sec = ctx.planner.weakestSection() ?? ctx.pack.orderedSections(bank: ctx.bank).first
                            activeSession = ActiveSessionConfig(
                                title: "Improve",
                                subtitle: "Focused weak-spot drill",
                                items: ctx.planner.practiceSession(size: 10, focus: sec),
                                examMode: false
                            )
                        }) {
                            Text("Improve >")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundColor(.white)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 8)
                                .background(Color(hex: ctx.pack.accentHex))
                                .cornerRadius(12)
                        }
                    }
                    .padding(16)
                    .background(AkselTheme.cardTint)
                    .cornerRadius(18)

                    // Question of the Day
                    if let daily = ctx.planner.dailyItem() {
                        let done = ctx.stats.qotdDate == StatsStore.isoDate()
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Question of the Day")
                                    .font(.system(size: 15, weight: .bold))
                                Text(done ? "Done — come back tomorrow" : "Keep your streak alive")
                                    .font(.system(size: 12))
                                    .foregroundColor(AkselTheme.dim)
                            }
                            Spacer()
                            Button(done ? "Review" : "Start") {
                                ctx.stats.qotdDate = StatsStore.isoDate()
                                activeSession = ActiveSessionConfig(
                                    title: "Question of the Day",
                                    subtitle: "One card, every day",
                                    items: [daily],
                                    examMode: false
                                )
                            }
                            .font(.system(size: 14, weight: .bold))
                            .foregroundColor(Color(hex: ctx.pack.accentHex))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(AkselTheme.surface)
                            .cornerRadius(10)
                        }
                        .padding(16)
                        .background(AkselTheme.chipTint)
                        .cornerRadius(16)
                    }

                    Text("Learning Topics")
                        .font(.system(size: 20, weight: .bold))
                        .padding(.top, 4)

                    ForEach(ctx.pack.orderedSections(bank: ctx.bank), id: \.self) { sec in
                        let (correct, attempts) = ctx.stats.sectionScore(sec)
                        let total = ctx.bank.bySection(sec).count
                        let shown = min(correct, total)
                        let pct = total > 0 ? (shown * 100) / total : 0
                        Button(action: {
                            activeSession = ActiveSessionConfig(
                                title: "Drill · \(ctx.pack.label(sec))",
                                subtitle: "Instant feedback with full explanations",
                                items: ctx.planner.practiceSession(size: 10, focus: sec),
                                examMode: false
                            )
                        }) {
                            HStack(spacing: 14) {
                                Text(ctx.pack.s("mascot").isEmpty ? "📘" : ctx.pack.s("mascot"))
                                    .font(.system(size: 24))
                                    .frame(width: 50, height: 50)
                                    .background(AkselTheme.surface2)
                                    .cornerRadius(14)
                                VStack(alignment: .leading, spacing: 6) {
                                    Text(ctx.pack.label(sec))
                                        .font(.system(size: 16, weight: .bold))
                                        .foregroundColor(AkselTheme.text)
                                    Text(attempts == 0 ? "Not started yet" : "\(shown) of \(total) correct")
                                        .font(.system(size: 12))
                                        .foregroundColor(AkselTheme.dim)
                                    ProgressView(value: Double(pct), total: 100)
                                        .tint(ctx.pack.sectionColor(sec))
                                }
                            }
                            .padding(16)
                            .background(AkselTheme.surface)
                            .cornerRadius(16)
                        }
                        .buttonStyle(.plain)
                    }

                    DisclaimerFooterView(pack: ctx.pack)
                }
                .padding(16)
            }
            .background(AkselTheme.bg.ignoresSafeArea())
            .fullScreenCover(item: $activeSession) { cfg in
                SessionRunnerModal(config: cfg)
                    .environmentObject(ctx)
            }
            .sheet(isPresented: $showSettings) {
                NavigationStack {
                    SettingsView().environmentObject(ctx)
                }
            }
        }
    }
}

// MARK: - Today Board (Receipt Packs: CDL, Permit, Civics, etc.)

public struct TodayBoardView: View {
    @EnvironmentObject var ctx: AppContext
    @State private var activeSession: ActiveSessionConfig? = nil
    @State private var showManual = false
    @State private var showStats = false
    @State private var showSettings = false

    public var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text("🔥 \(ctx.stats.streak())-day")
                                .font(.system(size: 14, weight: .bold))
                            Spacer()
                            Text("\(ctx.stats.miles()) \(ctx.pack.s("unit").isEmpty ? "pts" : ctx.pack.s("unit"))")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(AkselTheme.dim)
                        }

                        // NEXT MOVE Hero Card
                        let weakest = ctx.planner.weakestSection() ?? ctx.pack.orderedSections(bank: ctx.bank).first ?? ""
                        Button(action: {
                            activeSession = ActiveSessionConfig(
                                title: "Practice · \(ctx.pack.label(weakest))",
                                subtitle: "Every answer shows the exact regulation receipt",
                                items: ctx.planner.practiceSession(size: 10, focus: weakest),
                                examMode: false
                            )
                        }) {
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text("\(ctx.pack.s("mascot").isEmpty ? "📘" : ctx.pack.s("mascot"))  NEXT MOVE")
                                        .font(.system(size: 11, weight: .bold))
                                        .foregroundColor(Color(hex: ctx.pack.accentHex))
                                    Spacer()
                                    Text("→")
                                        .font(.system(size: 18, weight: .bold))
                                        .foregroundColor(Color(hex: ctx.pack.accentHex))
                                }
                                Text("Drill \(ctx.pack.label(weakest))")
                                    .font(.system(size: 20, weight: .bold))
                                    .foregroundColor(AkselTheme.text)
                                Text("10 questions steered at your weakest section — every answer cites the source.")
                                    .font(.system(size: 13))
                                    .foregroundColor(AkselTheme.dim)
                            }
                            .padding(18)
                            .background(AkselTheme.surface)
                            .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color(hex: ctx.pack.accentHex), lineWidth: 1.5))
                            .cornerRadius(16)
                        }
                        .buttonStyle(.plain)

                        // Question of the Day
                        if let daily = ctx.planner.dailyItem() {
                            Button(action: {
                                ctx.stats.qotdDate = StatsStore.isoDate()
                                activeSession = ActiveSessionConfig(
                                    title: "Question of the day",
                                    subtitle: "One card, every day",
                                    items: [daily],
                                    examMode: false
                                )
                            }) {
                                menuRow(glyph: "💡", title: "Question of the day")
                            }
                            .buttonStyle(.plain)
                            .background(AkselTheme.surface)
                            .cornerRadius(16)
                        }

                        // Action Stack
                        VStack(spacing: 0) {
                            ForEach(ctx.pack.orderedSections(bank: ctx.bank), id: \.self) { sec in
                                Button(action: {
                                    activeSession = ActiveSessionConfig(
                                        title: "Study · \(ctx.pack.label(sec))",
                                        subtitle: "Clear the section — instant receipts",
                                        items: ctx.planner.practiceSession(size: 15, focus: sec),
                                        examMode: false
                                    )
                                }) {
                                    menuRow(glyph: "📚", title: "Study · \(ctx.pack.label(sec))")
                                }
                                .buttonStyle(.plain)
                                Divider()
                            }

                            Button(action: {
                                let m = ctx.pack.mock
                                let items = m != nil
                                    ? ctx.planner.mockSession(seed: ctx.stats.examAttempts())
                                    : ctx.planner.examSession(size: ctx.pack.evalSize, seed: ctx.stats.examAttempts())
                                activeSession = ActiveSessionConfig(
                                    title: m != nil ? "Full mock" : "Practice test",
                                    subtitle: "Pass bar: \(ctx.pack.passPct)%",
                                    items: items,
                                    examMode: true,
                                    limitSecs: (m?.minutes ?? 0) * 60,
                                    examKind: m != nil ? StatsStore.examMock : StatsStore.examQuickEval
                                )
                            }) {
                                menuRow(glyph: "🎓", title: ctx.pack.mock != nil ? "Full mock" : "Practice test")
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("home_full_mock")
                            Divider()

                            Button(action: {
                                let due = ctx.planner.reviewSession()
                                activeSession = ActiveSessionConfig(
                                    title: "Review (\(due.count) due)",
                                    subtitle: "Spaced repetition: next session → +3d → +7d",
                                    items: due.isEmpty ? ctx.planner.practiceSession(size: 10) : due,
                                    examMode: false
                                )
                            }) {
                                menuRow(glyph: "🔁", title: "Review")
                            }
                            .buttonStyle(.plain)
                            Divider()

                            Button(action: {
                                let flagged = ctx.planner.flaggedSession()
                                activeSession = ActiveSessionConfig(
                                    title: "Marked Cards",
                                    subtitle: "Questions you bookmarked with ★",
                                    items: flagged,
                                    examMode: false
                                )
                            }) {
                                menuRow(glyph: "🔖", title: "Marked (\(ctx.stats.bookmarkedIds().count))")
                            }
                            .buttonStyle(.plain)
                        }
                        .background(AkselTheme.surface)
                        .cornerRadius(16)

                        DisclaimerFooterView(pack: ctx.pack)
                    }
                    .padding(16)
                }

                // Bottom Utility Bar (Stats | Manual | Settings)
                HStack(spacing: 10) {
                    Button(action: { showStats = true }) {
                        bottomPill("Stats")
                    }
                    Button(action: { showManual = true }) {
                        bottomPill("Manual")
                    }
                    Button(action: { showSettings = true }) {
                        bottomPill("Settings")
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(AkselTheme.bg)
            }
            .background(AkselTheme.bg.ignoresSafeArea())
            .fullScreenCover(item: $activeSession) { cfg in
                SessionRunnerModal(config: cfg).environmentObject(ctx)
            }
            .sheet(isPresented: $showManual) {
                NavigationStack { ManualReaderSheet(chip: nil).environmentObject(ctx) }
            }
            .sheet(isPresented: $showStats) {
                NavigationStack { StatsTabView().environmentObject(ctx) }
            }
            .sheet(isPresented: $showSettings) {
                NavigationStack { SettingsView().environmentObject(ctx) }
            }
        }
    }

    private func menuRow(glyph: String, title: String) -> some View {
        HStack(spacing: 14) {
            Text(glyph)
                .font(.system(size: 20))
                .frame(width: 40, height: 40)
                .background(AkselTheme.surface2)
                .cornerRadius(12)
            Text(title)
                .font(.system(size: 15, weight: .bold))
                .foregroundColor(AkselTheme.text)
            Spacer()
            Text("›")
                .font(.system(size: 18))
                .foregroundColor(AkselTheme.dim)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .contentShape(Rectangle())
    }

    private func bottomPill(_ label: String) -> some View {
        Text(label)
            .font(.system(size: 14, weight: .semibold))
            .foregroundColor(AkselTheme.dim)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .background(AkselTheme.surface2)
            .cornerRadius(14)
    }
}

// MARK: - Test & Quiz & Stats Tabs

public struct TestMenuTabView: View {
    @EnvironmentObject var ctx: AppContext
    @State private var activeSession: ActiveSessionConfig? = nil

    public var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if let m = ctx.pack.mock {
                        Button(action: {
                            activeSession = ActiveSessionConfig(
                                title: "Full Mock Exam",
                                subtitle: "\(m.size) questions · \(m.minutes) min · silent until report",
                                items: ctx.planner.mockSession(seed: ctx.stats.examAttempts()),
                                examMode: true,
                                limitSecs: m.minutes * 60,
                                examKind: StatsStore.examMock
                            )
                        }) {
                            HStack(spacing: 14) {
                                Text("🏁").font(.system(size: 24)).frame(width: 48, height: 48).background(AkselTheme.surface2).cornerRadius(14)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Full Mock Exam").font(.system(size: 16, weight: .bold)).foregroundColor(AkselTheme.text)
                                    Text("\(m.size) questions · \(m.minutes) min").font(.system(size: 12)).foregroundColor(AkselTheme.dim)
                                }
                                Spacer()
                                Text("›").font(.system(size: 20)).foregroundColor(AkselTheme.dim)
                            }
                            .padding(16).background(AkselTheme.surface).cornerRadius(16)
                        }
                        .buttonStyle(.plain)
                    }

                    Text("Section Practice Tests")
                        .font(.system(size: 18, weight: .bold))
                        .padding(.top, 8)

                    ForEach(ctx.pack.orderedSections(bank: ctx.bank), id: \.self) { sec in
                        let sz = ctx.pack.examSize(sec)
                        Button(action: {
                            activeSession = ActiveSessionConfig(
                                title: "Test · \(ctx.pack.label(sec))",
                                subtitle: "\(sz) questions · explanations as you go",
                                items: ctx.planner.examSectionSession(section: sec, size: sz, seed: ctx.stats.examAttempts()),
                                examMode: false,
                                examKind: StatsStore.examSection
                            )
                        }) {
                            HStack(spacing: 14) {
                                Text("📖").font(.system(size: 22)).frame(width: 44, height: 44).background(AkselTheme.surface2).cornerRadius(12)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(ctx.pack.label(sec)).font(.system(size: 16, weight: .bold)).foregroundColor(AkselTheme.text)
                                    Text("\(sz) questions").font(.system(size: 12)).foregroundColor(AkselTheme.dim)
                                }
                                Spacer()
                                Text("›").font(.system(size: 20)).foregroundColor(AkselTheme.dim)
                            }
                            .padding(16).background(AkselTheme.surface).cornerRadius(16)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(16)
            }
            .background(AkselTheme.bg.ignoresSafeArea())
            .navigationTitle("Test")
            .fullScreenCover(item: $activeSession) { cfg in
                SessionRunnerModal(config: cfg).environmentObject(ctx)
            }
        }
    }
}

public struct QuizMenuTabView: View {
    @EnvironmentObject var ctx: AppContext
    @State private var activeSession: ActiveSessionConfig? = nil

    public var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                        quizTile(glyph: "⏱", label: "Quick Eval") {
                            activeSession = ActiveSessionConfig(
                                title: "Quick Eval",
                                subtitle: "\(ctx.pack.evalSize) proportional questions",
                                items: ctx.planner.examSession(size: ctx.pack.evalSize, seed: ctx.stats.examAttempts()),
                                examMode: false,
                                examKind: StatsStore.examQuickEval
                            )
                        }
                        quizTile(glyph: "🎲", label: "Random 20") {
                            activeSession = ActiveSessionConfig(
                                title: "Random Quiz",
                                subtitle: "20 questions across subjects",
                                items: ctx.planner.practiceSession(size: 20),
                                examMode: false
                            )
                        }
                        quizTile(glyph: "🔖", label: "Saved Quiz") {
                            activeSession = ActiveSessionConfig(
                                title: "Saved Questions",
                                subtitle: "Your bookmarked cards",
                                items: ctx.planner.flaggedSession(),
                                examMode: false
                            )
                        }
                        quizTile(glyph: "↻", label: "Missed Quiz") {
                            let due = ctx.planner.reviewSession()
                            activeSession = ActiveSessionConfig(
                                title: "Missed Questions",
                                subtitle: "Due on the spaced review ladder",
                                items: due.isEmpty ? ctx.planner.practiceSession(size: 10) : due,
                                examMode: false
                            )
                        }
                    }
                }
                .padding(16)
            }
            .background(AkselTheme.bg.ignoresSafeArea())
            .navigationTitle("Quiz")
            .fullScreenCover(item: $activeSession) { cfg in
                SessionRunnerModal(config: cfg).environmentObject(ctx)
            }
        }
    }

    private func quizTile(glyph: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 10) {
                Text(glyph)
                    .font(.system(size: 26))
                    .frame(width: 56, height: 56)
                    .background(AkselTheme.surface2)
                    .cornerRadius(16)
                Text(label)
                    .font(.system(size: 15, weight: .bold))
                    .foregroundColor(AkselTheme.text)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 18)
            .background(AkselTheme.surface)
            .cornerRadius(20)
        }
        .buttonStyle(.plain)
    }
}

public struct StatsTabView: View {
    @EnvironmentObject var ctx: AppContext

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Topic Performance")
                    .font(.system(size: 20, weight: .bold))

                ForEach(ctx.planner.weakSections(), id: \.self) { sec in
                    let (seen, total) = ctx.stats.sectionCoverage(sec, bank: ctx.bank)
                    let mastered = ctx.stats.masteredCount(sec, bank: ctx.bank)
                    let ready = ctx.stats.sectionReadiness(sec, bank: ctx.bank)
                    HStack(spacing: 14) {
                        Text("\(ready)%")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundColor(ctx.pack.sectionColor(sec))
                            .frame(width: 48, height: 48)
                            .background(AkselTheme.surface2)
                            .clipShape(Circle())
                        VStack(alignment: .leading, spacing: 4) {
                            Text(ctx.pack.label(sec))
                                .font(.system(size: 16, weight: .bold))
                            Text("practice \(seen)/\(total) · \(mastered) mastered")
                                .font(.system(size: 12))
                                .foregroundColor(AkselTheme.dim)
                        }
                        Spacer()
                    }
                    .padding(16)
                    .background(AkselTheme.surface)
                    .cornerRadius(16)
                }
            }
            .padding(16)
        }
        .background(AkselTheme.bg.ignoresSafeArea())
        .navigationTitle("Statistics")
    }
}

// MARK: - Manual Reader & PDF Viewer

public struct ManualReaderSheet: View {
    @EnvironmentObject var ctx: AppContext
    @Environment(\.dismiss) var dismiss
    public let chip: String?
    /// true when hosted as a root tab — the sheet's Close button is
    /// meaningless there, so the toolbar is skipped
    public var embedded: Bool = false

    @State private var searchTerm: String = ""
    @State private var selectedSection: ManualIndex.Section? = nil
    @State private var pdfBookToOpen: Pack.PBook? = nil

    public var body: some View {
        VStack(spacing: 0) {
            if let sec = selectedSection {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        Button("← All sections") {
                            selectedSection = nil
                        }
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(Color(hex: ctx.pack.accentHex))

                        Text(sec.label.replacingOccurrences(of: "§", with: "").trimmingCharacters(in: .whitespaces))
                            .font(.system(size: 18, weight: .bold))
                            .foregroundColor(Color(hex: ctx.pack.accentHex))

                        Text(sec.text)
                            .font(.system(size: 15))
                            .foregroundColor(AkselTheme.text)
                    }
                    .padding(16)
                }
            } else {
                VStack(spacing: 10) {
                    TextField("Search the manual…", text: $searchTerm)
                        .textFieldStyle(.roundedBorder)
                        .padding(.horizontal, 16)
                        .padding(.top, 8)

                    List {
                        let pdfBooks = ctx.pack.books.filter { $0.asset != nil && $0.title != nil }
                        if !pdfBooks.isEmpty {
                            Section("Bundled Handbooks (PDF)") {
                                ForEach(pdfBooks) { b in
                                    Button(action: { pdfBookToOpen = b }) {
                                        HStack {
                                            Text("📕")
                                            VStack(alignment: .leading) {
                                                Text(b.title ?? b.label).font(.system(size: 15, weight: .bold))
                                                if let sub = b.sub {
                                                    Text(sub).font(.system(size: 12)).foregroundColor(.secondary)
                                                }
                                            }
                                            Spacer()
                                            Text("open →").font(.system(size: 12)).foregroundColor(Color(hex: ctx.pack.accentHex))
                                        }
                                    }
                                }
                            }
                        }
                        Section("Regulation Sections") {
                            ForEach(ctx.manual.search(term: searchTerm)) { sec in
                                Button(action: { selectedSection = sec }) {
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(sec.label.replacingOccurrences(of: "§", with: "").trimmingCharacters(in: .whitespaces))
                                            .font(.system(size: 14, weight: .bold))
                                            .foregroundColor(Color(hex: ctx.pack.accentHex))
                                        Text(String(sec.text.prefix(120)) + (sec.text.count > 120 ? "…" : ""))
                                            .font(.system(size: 12))
                                            .foregroundColor(AkselTheme.dim)
                                    }
                                }
                            }
                        }

                        if !ctx.pack.s("disclaimer").isEmpty || !ctx.pack.s("sources").isEmpty {
                            Section("Disclaimer & Official Sources") {
                                DisclaimerCardView(pack: ctx.pack)
                                    .listRowInsets(EdgeInsets())
                                    .listRowBackground(Color.clear)
                            }
                        }
                    }
                    .listStyle(.insetGrouped)
                }
            }
        }
        .navigationTitle("Manual")
        .toolbar {
            if !embedded {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
        }
        .onAppear {
            if let c = chip, let found = ctx.manual.findByChip(c) {
                selectedSection = found
            }
        }
        .sheet(item: $pdfBookToOpen) { b in
            if let asset = b.asset,
               let url = AppContext.findPackResourceURL(dir: ctx.currentPackDir, relativePath: asset) {
                NavigationStack {
                    PDFKitRepresentable(url: url)
                        .navigationTitle(b.title ?? "Manual")
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button("Done") { pdfBookToOpen = nil }
                            }
                        }
                }
            }
        }
    }
}

public struct PDFKitRepresentable: UIViewRepresentable {
    public let url: URL
    public func makeUIView(context: Context) -> PDFView {
        let v = PDFView()
        v.autoScales = true
        v.document = PDFDocument(url: url)
        return v
    }
    public func updateUIView(_ uiView: PDFView, context: Context) {}
}

// MARK: - Settings View

public struct SettingsView: View {
    @EnvironmentObject var ctx: AppContext
    @Environment(\.dismiss) var dismiss
    @AppStorage("aksel_theme_mode") private var themeMode: String = "system"
    @State private var showStatePicker = false
    @State private var showResetConfirm = false
    @State private var showExport = false
    @State private var showImport = false
    @State private var exportDocument: ProgressExportDocument? = nil
    @State private var pendingImportData: Data? = nil
    @State private var showImportConfirm = false
    @State private var transferMessage: String? = nil

    public var body: some View {
        List {
            Section("Appearance") {
                Picker("Theme", selection: $themeMode) {
                    Text("System").tag("system")
                    Text("Light").tag("light")
                    Text("Dark").tag("dark")
                }
                .pickerStyle(.segmented)
            }

            Section("Study Tools") {
                NavigationLink(destination: ExamHistoryView().environmentObject(ctx)) { Label("Exam history", systemImage: "clock.arrow.circlepath") }
                NavigationLink(destination: ProgressDetailView().environmentObject(ctx)) { Label("Progress detail", systemImage: "chart.line.uptrend.xyaxis") }
                NavigationLink(destination: GoalsBadgesView().environmentObject(ctx)) { Label("Goals & badges", systemImage: "rosette") }
                NavigationLink(destination: AskParityView().environmentObject(ctx)) { Label("Ask / search", systemImage: "magnifyingglass") }
                NavigationLink(destination: GlossaryParityView().environmentObject(ctx)) { Label("Glossary", systemImage: "text.book.closed") }
                NavigationLink(destination: LessonsParityView().environmentObject(ctx)) { Label("Study guides", systemImage: "text.append") }
            }

            Section("Daily Goal") {
                Picker("Cards per day", selection: Binding(
                    get: { ctx.stats.dailyGoal },
                    set: { ctx.stats.dailyGoal = $0; ctx.notifyChanged() }
                )) {
                    Text("5 cards").tag(5)
                    Text("10 cards").tag(10)
                    Text("20 cards").tag(20)
                }
                .pickerStyle(.segmented)
            }

            if ctx.isMultiState {
                let trackLabel = ctx.pack.s("track_type").isEmpty ? "State Handbook" : ctx.pack.s("track_type")
                Section(trackLabel) {
                    Button("Switch \(trackLabel)") {
                        showStatePicker = true
                    }
                }
            }

            Section("Backup") {
                Text("Move progress with a local JSON file. Nothing is uploaded.")
                    .font(.system(size: 12))
                    .foregroundColor(.secondary)
                Button("Export progress") {
                    let wrapper: [String: Any] = [
                        "format": "aksel-progress-v1",
                        "app": Bundle.main.bundleIdentifier ?? "unknown",
                        "pack_dir": ctx.currentPackDir,
                        "exported_at": ISO8601DateFormatter().string(from: Date()),
                        "stats": ctx.stats.exportSnapshot()
                    ]
                    if let data = try? JSONSerialization.data(withJSONObject: wrapper, options: [.prettyPrinted]) {
                        exportDocument = ProgressExportDocument(data: data)
                        showExport = true
                    } else {
                        transferMessage = "Export failed: progress could not be written."
                    }
                }
                Button("Import progress") { showImport = true }
            }

            Section("Build & Privacy") {
                Text("Bank · \(ctx.bank.items.count) verified items")
                Text("100% Offline · Zero data collected · Zero network requests")
                    .font(.system(size: 12))
                    .foregroundColor(.secondary)
            }

            if !ctx.pack.s("disclaimer").isEmpty || !ctx.pack.s("sources").isEmpty {
                Section("Disclaimer & Official Sources") {
                    DisclaimerCardView(pack: ctx.pack)
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                }
            }

            Section {
                Button(role: .destructive) {
                    showResetConfirm = true
                } label: {
                    Text("Reset all progress")
                }
            }
        }
        .navigationTitle("Settings")
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Done") { dismiss() }
            }
        }
        .fileExporter(isPresented: $showExport,
                      document: exportDocument,
                      contentType: UTType.json,
                      defaultFilename: "aksel-progress") { result in
            if case .failure(let error) = result {
                transferMessage = "Export failed: \(error.localizedDescription)"
            }
        }
        .fileImporter(isPresented: $showImport,
                      allowedContentTypes: [UTType.json, UTType.plainText]) { result in
            switch result {
            case .success(let url):
                do {
                    let data = try Data(contentsOf: url)
                    guard data.count < 2_000_000 else { throw NSError(domain: "AkselImport", code: 1, userInfo: [NSLocalizedDescriptionKey: "File too large"]) }
                    let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any]
                    guard obj?["format"] as? String == "aksel-progress-v1" else {
                        throw NSError(domain: "AkselImport", code: 2, userInfo: [NSLocalizedDescriptionKey: "Not an Aksel progress export"])
                    }
                    guard obj?["app"] as? String == (Bundle.main.bundleIdentifier ?? "unknown") else {
                        throw NSError(domain: "AkselImport", code: 3, userInfo: [NSLocalizedDescriptionKey: "This file belongs to a different app"])
                    }
                    guard obj?["pack_dir"] as? String == ctx.currentPackDir else {
                        throw NSError(domain: "AkselImport", code: 4, userInfo: [NSLocalizedDescriptionKey: "This file belongs to a different state or track"])
                    }
                    guard obj?["stats"] is [String: Any] else {
                        throw NSError(domain: "AkselImport", code: 5, userInfo: [NSLocalizedDescriptionKey: "Progress data missing"])
                    }
                    pendingImportData = data
                    showImportConfirm = true
                } catch {
                    transferMessage = "Import failed: \(error.localizedDescription)"
                }
            case .failure(let error):
                transferMessage = "Import failed: \(error.localizedDescription)"
            }
        }
        .alert("Import progress?", isPresented: $showImportConfirm) {
            Button("Import", role: .destructive) {
                if let data = pendingImportData,
                   let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                   let snapshot = obj["stats"] as? [String: Any] {
                    ctx.stats.importSnapshot(snapshot)
                    ctx.notifyChanged()
                    transferMessage = "Progress imported."
                }
                pendingImportData = nil
            }
            Button("Cancel", role: .cancel) { pendingImportData = nil }
        } message: {
            Text("This replaces the progress currently stored for \(ctx.pack.name) on this device. Export first if you want a backup.")
        }
        .alert("Backup", isPresented: Binding(
            get: { transferMessage != nil },
            set: { if !$0 { transferMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(transferMessage ?? "")
        }
        .sheet(isPresented: $showStatePicker) {
            StatePickView(isSwitching: true).environmentObject(ctx)
        }
        .alert("Reset all progress?", isPresented: $showResetConfirm) {
            Button("Reset", role: .destructive) {
                ctx.stats.reset()
                ctx.notifyChanged()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Progress, streak, badges, and missed-card schedules will be erased.")
        }
    }
}

// MARK: - Modal Session Wrapper

public struct ActiveSessionConfig: Identifiable {
    public let id = UUID()
    public let title: String
    public let subtitle: String
    public let items: [BankItem]
    public let examMode: Bool
    public var limitSecs: Int = 0
    public var examKind: String? = nil
}

public struct SessionRunnerModal: View {
    @EnvironmentObject var ctx: AppContext
    @Environment(\.dismiss) var dismiss
    public let config: ActiveSessionConfig
    @State private var completedOutcomes: [SessionOutcome]? = nil

    private func scaledEstimate(_ results: [SessionOutcome], scaled: Pack.PScaled) -> Int {
        var bySec: [String: (Int, Int)] = [:]
        for r in results {
            let c = bySec[r.item.section] ?? (0, 0)
            bySec[r.item.section] = (c.0 + (r.correct ? 1 : 0), c.1 + 1)
        }
        let scored = scaled.sections.isEmpty ? bySec : bySec.filter { scaled.sections.contains($0.key) }
        return scaled.composite(sectionScores: scored.map {
            scaled.score(pct: 100.0 * Double($0.value.0) / Double(max(1, $0.value.1)))
        })
    }

    public var body: some View {
        if let results = completedOutcomes {
            let earned = results.reduce(0.0) { $0 + $1.score }
            let fractional = results.contains { $0.score > 0.0 && $0.score < 1.0 }
            let right = Int(earned.rounded())
            let rightLabel = fractional ? (earned.truncatingRemainder(dividingBy: 1) == 0 ? String(Int(earned)) : String(format: "%.1f", earned)) : String(right)
            let pct = results.isEmpty ? 0 : Int((100.0 * earned / Double(results.count)).rounded())
            VStack(spacing: 16) {
                Spacer()
                Text(config.examMode ? "Exam Report" : "Session Done")
                    .font(.system(size: 26, weight: .bold))
                Text("\(rightLabel)/\(results.count)  ·  \(pct)%")
                    .font(.system(size: 22, weight: .bold))
                    .foregroundColor(pct >= ctx.pack.passPct ? Color(hex: "#07C58C") : Color(hex: ctx.pack.accentHex))
                if config.examMode, let sc = ctx.pack.scaled {
                    let est = scaledEstimate(results, scaled: sc)
                    Text("Estimated score: \(est)")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundColor(Color(hex: ctx.pack.accentHex))
                    if !sc.note.isEmpty {
                        Text(sc.note)
                            .font(.system(size: 11))
                            .foregroundColor(AkselTheme.dim)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 12)
                    }
                }
                Button(action: {
                    ctx.notifyChanged()
                    dismiss()
                }) {
                    Text("Done")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 15)
                        .background(Color(hex: ctx.pack.accentHex))
                        .cornerRadius(14)
                }
                Spacer()
            }
            .padding(24)
            .background(AkselTheme.bg.ignoresSafeArea())
        } else {
            SessionView(
                title: config.title,
                subtitle: config.subtitle,
                items: config.items,
                examMode: config.examMode,
                limitSecs: config.limitSecs
            ) { results in
                if let examKind = config.examKind {
                    for o in results {
                        ctx.stats.record(itemId: o.item.id, section: o.item.section, correct: o.correct)
                        if o.correct { ctx.stats.addMiles(StatsStore.miCorrect) }
                    }
                    var bySec: [String: (Int, Int)] = [:]
                    for r in results {
                        let cur = bySec[r.item.section] ?? (0, 0)
                        bySec[r.item.section] = (cur.0 + (r.correct ? 1 : 0), cur.1 + 1)
                    }
                    let right = Int(results.reduce(0.0) { $0 + $1.score }.rounded())
                    ctx.stats.recordExamRun(
                        right: right,
                        total: results.count,
                        bySection: bySec,
                        missed: results.filter { !$0.correct }.map { ($0.item.id, SessionView.displayPicked($0.picked)) },
                        run: results.map { ($0.item.id, $0.correct) },
                        kind: examKind
                    )
                    if examKind == StatsStore.examSection, bySec.count == 1,
                       let sec = bySec.keys.first, let score = bySec[sec], score.1 > 0 {
                        ctx.stats.noteSectionExamScore(sec, pct: 100 * score.0 / score.1)
                    }
                }
                ctx.stats.completeSession(cards: results.count)
                completedOutcomes = results
            }
        }
    }
}
