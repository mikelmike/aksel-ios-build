import Foundation

public final class StatsStore: ObservableObject {
    public static let key = "aksel.stats.v1"
    public static let recentWindow = 20
    public static let examHistoryLimit = 50
    public static let examLegacy = "legacy"
    public static let examDiagnostic = "diagnostic"
    public static let examQuickEval = "quick_eval"
    public static let examSection = "section"
    public static let examMock = "mock"

    public static let stageOk = 0
    public static let stageMiss = 1
    public static let stageD3 = 2
    public static let stageD7 = 3
    public static let stageMastered = 4

    public static let miCorrect = 10

    public struct Paused: Codable {
        public let cls: String
        public let label: String
        public let section: String?
        public let evalMode: Bool
        public let mockMode: Bool
        public let flaggedOnly: Bool
        public let setIdx: Int
        public let size: Int
        public let dailyMode: Bool
        public let flashMode: Bool
        public let ids: [String]
        public let idx: Int
        public let outcomes: [PausedOutcome]
        /// Optional for backward compatibility with paused sessions saved
        /// before mock-exam flagging existed.
        public let flags: [Int]?

        public init(cls: String, label: String, section: String?, evalMode: Bool,
                    mockMode: Bool, flaggedOnly: Bool, setIdx: Int, size: Int,
                    dailyMode: Bool, flashMode: Bool, ids: [String], idx: Int,
                    outcomes: [PausedOutcome], flags: [Int]? = nil) {
            self.cls = cls
            self.label = label
            self.section = section
            self.evalMode = evalMode
            self.mockMode = mockMode
            self.flaggedOnly = flaggedOnly
            self.setIdx = setIdx
            self.size = size
            self.dailyMode = dailyMode
            self.flashMode = flashMode
            self.ids = ids
            self.idx = idx
            self.outcomes = outcomes
            self.flags = flags
        }
    }

    public struct PausedOutcome: Codable {
        public let id: String
        public let c: Bool
        public let p: String
        /// Fractional structured-item score; absent in pre-partial-credit files.
        public let s: Double?

        public init(id: String, c: Bool, p: String, s: Double? = nil) {
            self.id = id
            self.c = c
            self.p = p
            self.s = s
        }
    }

    public struct ExamRun: Identifiable {
        public var id: String { "\(date)-\(right)-\(total)-\(bySection.count)" }
        public let date: String
        public let right: Int
        public let total: Int
        public let bySection: [String: (Int, Int)]
        public let misses: [(String, String)]
        public let kind: String
    }

    private let defaults: UserDefaults
    private var root: [String: Any]

    public init(suiteName: String = "aksel") {
        self.defaults = UserDefaults(suiteName: suiteName) ?? .standard
        if let raw = defaults.string(forKey: Self.key),
           let data = raw.data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            self.root = obj
        } else {
            self.root = [:]
        }
    }

    private func save() {
        if let data = try? JSONSerialization.data(withJSONObject: root),
           let str = String(data: data, encoding: .utf8) {
            defaults.set(str, forKey: Self.key)
        }
        objectWillChange.send()
    }

    public static func epochDay(_ date: Date = Date()) -> Int {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        let start = cal.startOfDay(for: date)
        return Int(start.timeIntervalSince1970 / 86400)
    }

    public static func isoDate(_ date: Date = Date()) -> String {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: date)
    }

    public static func parseIsoDate(_ str: String) -> Date? {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.dateFormat = "yyyy-MM-dd"
        return f.date(from: str)
    }

    /** Full local-progress snapshot for user-controlled file export. */
    public func exportSnapshot() -> [String: Any] {
        (try? JSONSerialization.jsonObject(
            with: JSONSerialization.data(withJSONObject: root))) as? [String: Any] ?? root
    }

    /** Replace local progress from a validated export. The caller owns the
     *  user confirmation; this method keeps the same single-document store. */
    public func importSnapshot(_ snapshot: [String: Any]) {
        root = snapshot
        save()
    }

    // MARK: - Setup & Goals

    public var setupDone: Bool {
        get { root["setup_done"] as? Bool ?? false }
        set { root["setup_done"] = newValue; save() }
    }

    public var diagnosticDismissed: Bool {
        get { root["diag_dismissed"] as? Bool ?? false }
        set { root["diag_dismissed"] = newValue; save() }
    }

    public var dailyGoal: Int {
        get { root["daily_goal"] as? Int ?? 10 }
        set { root["daily_goal"] = newValue; save() }
    }

    public var examDate: String? {
        get { (root["exam_date"] as? String).flatMap { $0.isEmpty ? nil : $0 } }
        set {
            if let v = newValue, !v.isEmpty { root["exam_date"] = v }
            else { root.removeValue(forKey: "exam_date") }
            save()
        }
    }

    public var scoreGoalPct: Int? {
        get { root["score_goal"] as? Int }
        set {
            if let v = newValue { root["score_goal"] = v }
            else { root.removeValue(forKey: "score_goal") }
            save()
        }
    }

    public var focusSections: Set<String>? {
        get {
            guard let arr = root["focus_secs"] as? [String] else { return nil }
            return Set(arr)
        }
        set {
            if let v = newValue { root["focus_secs"] = Array(v) }
            else { root.removeValue(forKey: "focus_secs") }
            save()
        }
    }

    public var enabledSections: Set<String>? {
        get {
            guard let s = root["secs_on"] as? String, !s.isEmpty else { return nil }
            return Set(s.split(separator: ",").map(String.init))
        }
        set {
            if let v = newValue { root["secs_on"] = v.joined(separator: ",") }
            else { root.removeValue(forKey: "secs_on") }
            save()
        }
    }

    // MARK: - Counters

    public func miles() -> Int { root["miles"] as? Int ?? 0 }
    public func addMiles(_ n: Int) { root["miles"] = miles() + n; save() }

    public func receiptTaps() -> Int { root["receipt_taps"] as? Int ?? 0 }
    public func tapReceipt() { root["receipt_taps"] = receiptTaps() + 1; save() }

    public func examAttempts() -> Int { root["exams"] as? Int ?? 0 }
    public func recordExam() { root["exams"] = examAttempts() + 1; save() }

    public func studyMs() -> Int64 { (root["study_ms"] as? NSNumber)?.int64Value ?? 0 }
    public func addStudyMs(_ ms: Int64) {
        guard ms > 0 else { return }
        root["study_ms"] = studyMs() + ms
        save()
    }

    public var qotdDate: String? {
        get { (root["qotd_date"] as? String).flatMap { $0.isEmpty ? nil : $0 } }
        set {
            if let v = newValue { root["qotd_date"] = v }
            else { root.removeValue(forKey: "qotd_date") }
            save()
        }
    }

    // MARK: - Paused Session

    public func paused() -> Paused? {
        guard let dict = root["paused"] as? [String: Any],
              let data = try? JSONSerialization.data(withJSONObject: dict),
              let p = try? JSONDecoder().decode(Paused.self, from: data) else {
            return nil
        }
        return p
    }

    public func savePaused(_ p: Paused) {
        if let data = try? JSONEncoder().encode(p),
           let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            root["paused"] = dict
            save()
        }
    }

    public func clearPaused() {
        root.removeValue(forKey: "paused")
        save()
    }

    // MARK: - Exam History

    public func examHistory() -> [ExamRun] {
        guard let arr = root["exam_runs"] as? [[String: Any]] else { return [] }
        return arr.map { o in
            let d = o["d"] as? String ?? ""
            let r = o["r"] as? Int ?? 0
            let t = o["t"] as? Int ?? 0
            var secs: [String: (Int, Int)] = [:]
            if let sDict = o["secs"] as? [String: String] {
                for (k, v) in sDict {
                    let parts = v.split(separator: "/")
                    if parts.count == 2, let a = Int(parts[0]), let b = Int(parts[1]) {
                        secs[k] = (a, b)
                    }
                }
            }
            var misses: [(String, String)] = []
            if let mArr = o["miss"] as? [[String]] {
                for pair in mArr where !pair.isEmpty {
                    misses.append((pair[0], pair.count > 1 ? pair[1] : ""))
                }
            }
            let kind = o["k"] as? String ?? Self.examLegacy
            return ExamRun(date: d, right: r, total: t, bySection: secs, misses: misses, kind: kind)
        }.reversed()
    }

    public func recordExamRun(
        right: Int,
        total: Int,
        bySection: [String: (Int, Int)],
        missed: [(String, String)] = [],
        run: [(String, Bool)] = [],
        kind: String = "legacy"
    ) {
        var arr = root["exam_runs"] as? [[String: Any]] ?? []
        var secsDict: [String: String] = [:]
        for (k, v) in bySection {
            secsDict[k] = "\(v.0)/\(v.1)"
        }
        let entry: [String: Any] = [
            "d": Self.isoDate(),
            "r": right,
            "t": total,
            "secs": secsDict,
            "miss": missed.map { [$0.0, $0.1] },
            "run": run.map { [$0.0, $0.1 ? 1 : 0] }
        ]
        var mutableEntry = entry
        if kind != Self.examLegacy { mutableEntry["k"] = kind }
        arr.append(mutableEntry)
        while arr.count > Self.examHistoryLimit { arr.removeFirst() }
        root["exam_runs"] = arr
        recordExam()
    }

    private func sectionScores() -> [String: Int] {
        root["section_scores"] as? [String: Int] ?? [:]
    }

    public func sectionExamBest(_ section: String) -> Int? {
        sectionScores()[section]
    }

    public func noteSectionExamScore(_ section: String, pct: Int) {
        var map = sectionScores()
        map[section] = max(map[section] ?? 0, pct)
        root["section_scores"] = map
        save()
    }

    public func latestRun() -> [(String, Bool)] {
        guard let arr = root["exam_runs"] as? [[String: Any]],
              let last = arr.last,
              let runArr = last["run"] as? [[Any]] else {
            return []
        }
        return runArr.compactMap { pair in
            guard pair.count >= 2, let id = pair[0] as? String else { return nil }
            let ok = (pair[1] as? Int ?? 0) == 1
            return (id, ok)
        }
    }

    // MARK: - Bookmarks

    public func bookmarkedIds() -> Set<String> {
        Set(root["bookmarks"] as? [String] ?? [])
    }

    public func isBookmarked(_ id: String) -> Bool {
        bookmarkedIds().contains(id)
    }

    @discardableResult
    public func toggleBookmark(_ id: String) -> Bool {
        var arr = root["bookmarks"] as? [String] ?? []
        if let idx = arr.firstIndex(of: id) {
            arr.remove(at: idx)
            root["bookmarks"] = arr
            save()
            return false
        } else {
            arr.append(id)
            root["bookmarks"] = arr
            save()
            return true
        }
    }

    // MARK: - Item State & Spaced Repetition

    private func itemsDict() -> [String: [String: Any]] {
        root["items"] as? [String: [String: Any]] ?? [:]
    }

    public func isSeen(_ id: String) -> Bool {
        itemsDict()[id]?["seen"] as? Bool ?? false
    }

    public func itemStage(_ id: String) -> Int {
        itemsDict()[id]?["stage"] as? Int ?? Self.stageOk
    }

    public func itemLapses(_ id: String) -> Int {
        itemsDict()[id]?["lapses"] as? Int ?? 0
    }

    public func dueIds(_ todayEpoch: Int = epochDay()) -> Set<String> {
        var out = Set<String>()
        for (id, obj) in itemsDict() {
            if let due = obj["due"] as? Int, due >= 0 && due <= todayEpoch {
                out.insert(id)
            }
        }
        return out
    }

    public func dueOrdered(_ todayEpoch: Int = epochDay()) -> [String] {
        var pairs: [(String, Int)] = []
        for (id, obj) in itemsDict() {
            if let due = obj["due"] as? Int, due >= 0 && due <= todayEpoch {
                pairs.append((id, due))
            }
        }
        return pairs.sorted { a, b in
            if a.1 != b.1 { return a.1 < b.1 }
            return a.0 < b.0
        }.map { $0.0 }
    }

    public func seenCountInSection(_ section: String, bank: BankStore) -> Int {
        let map = itemsDict()
        return bank.bySection(section).filter { map[$0.id] != nil }.count
    }

    public func sectionCoverage(_ section: String, bank: BankStore) -> (Int, Int) {
        (seenCountInSection(section, bank: bank), bank.bySection(section).count)
    }

    public func masteredCount(_ section: String, bank: BankStore) -> Int {
        let map = itemsDict()
        return bank.bySection(section).filter { (map[$0.id]?["stage"] as? Int) == Self.stageMastered }.count
    }

    public func sectionExamAvg(_ section: String) -> Int? {
        let runs = examHistory().filter { $0.bySection.count == 1 }.compactMap { $0.bySection[section] }
        let total = runs.reduce(0) { $0 + $1.1 }
        guard total > 0 else { return nil }
        let right = runs.reduce(0) { $0 + $1.0 }
        return Int((100.0 * Double(right) / Double(total)).rounded())
    }

    public func record(itemId: String, section: String, correct: Bool, todayEpoch: Int = epochDay()) {
        var map = itemsDict()
        var it = map[itemId] ?? [:]
        it["seen"] = true
        it["n"] = (it["n"] as? Int ?? 0) + 1
        it["sec"] = section

        if correct {
            let st = it["stage"] as? Int ?? Self.stageOk
            switch st {
            case Self.stageMiss:
                it["stage"] = Self.stageD3
                it["due"] = todayEpoch + 3
            case Self.stageD3:
                it["stage"] = Self.stageD7
                it["due"] = todayEpoch + 7
            case Self.stageD7:
                it["stage"] = Self.stageMastered
                it.removeValue(forKey: "due")
            default:
                break
            }
        } else {
            it["stage"] = Self.stageMiss
            it["due"] = todayEpoch
            it["lapses"] = (it["lapses"] as? Int ?? 0) + 1
        }
        map[itemId] = it
        root["items"] = map

        var secs = root["sections"] as? [String: [String: Any]] ?? [:]
        var s = secs[section] ?? ["a": 0, "c": 0, "r": ""]
        s["a"] = (s["a"] as? Int ?? 0) + 1
        if correct {
            s["c"] = (s["c"] as? Int ?? 0) + 1
        }
        let prevR = s["r"] as? String ?? ""
        let nextR = String((prevR + (correct ? "1" : "0")).suffix(Self.recentWindow))
        s["r"] = nextR
        secs[section] = s
        root["sections"] = secs
        save()
    }

    // MARK: - Section Stats & Readiness

    public func sectionScore(_ section: String) -> (Int, Int) {
        guard let secs = root["sections"] as? [String: [String: Any]],
              let s = secs[section] else { return (0, 0) }
        return (s["c"] as? Int ?? 0, s["a"] as? Int ?? 0)
    }

    public func sectionAccuracy(_ section: String) -> Double? {
        guard let secs = root["sections"] as? [String: [String: Any]],
              let s = secs[section] else { return nil }
        let recent = s["r"] as? String ?? ""
        if !recent.isEmpty {
            let ones = recent.filter { $0 == "1" }.count
            return Double(ones) / Double(recent.count)
        }
        let a = s["a"] as? Int ?? 0
        if a > 0 {
            let c = s["c"] as? Int ?? 0
            return Double(c) / Double(a)
        }
        return nil
    }

    public func sectionReadiness(_ section: String, bank: BankStore) -> Int {
        guard let acc = sectionAccuracy(section) else { return 0 }
        let total = bank.bySection(section).count
        guard total > 0 else { return 0 }
        let cov = Double(seenCountInSection(section, bank: bank)) / Double(total)
        let val = Int((100.0 * (0.7 * acc + 0.3 * cov)).rounded())
        return min(100, max(0, val))
    }

    // MARK: - Streak & Sessions

    public func perfectSessions() -> Int { root["perfect_sessions"] as? Int ?? 0 }

    public func noteSessionResult(right: Int, total: Int) {
        if total >= 10 && right == total {
            root["perfect_sessions"] = perfectSessions() + 1
            save()
        }
    }

    public func streak() -> Int { root["streak"] as? Int ?? 0 }

    public func completeSession(cards: Int, today: Date = Date()) {
        let iso = Self.isoDate(today)
        let isToday = (root["today_date"] as? String) == iso
        let prevCount = isToday ? (root["today_count"] as? Int ?? 0) : 0
        root["today_count"] = prevCount + cards
        root["today_date"] = iso

        let last = root["last_active"] as? String ?? ""
        if last != iso {
            let curStreak = streak()
            if last.isEmpty {
                root["streak"] = 1
            } else if let lastDate = Self.parseIsoDate(last) {
                let gap = Self.epochDay(today) - Self.epochDay(lastDate)
                if gap == 1 {
                    root["streak"] = curStreak + 1
                } else if gap == 2 && !freezeUsedRecently(today) {
                    root["streak"] = curStreak + 1
                    root["freeze_last"] = iso
                } else {
                    root["streak"] = 1
                }
            } else {
                root["streak"] = 1
            }
            root["last_active"] = iso
        }
        save()
    }

    private func freezeUsedRecently(_ today: Date) -> Bool {
        guard let f = root["freeze_last"] as? String, !f.isEmpty,
              let fDate = Self.parseIsoDate(f) else { return false }
        return (Self.epochDay(today) - Self.epochDay(fDate)) < 7
    }

    public func reset() {
        root = [:]
        save()
    }
}
