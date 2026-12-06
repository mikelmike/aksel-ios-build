import Foundation

/// Deterministic RNG (SplitMix64) — session draws stay reproducible per
/// attempt seed without the strided-pick answer-slot correlation.
struct SeededRNG: RandomNumberGenerator {
    private var state: UInt64
    init(seed: Int) { state = UInt64(bitPattern: Int64(seed)) }
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}

public final class StudyPlanner {
    private let bank: BankStore
    private let stats: StatsStore
    private let pack: Pack

    /// Bank-order index — case-study parts unfold in authored order.
    private lazy var bankOrder: [String: Int] = {
        var m: [String: Int] = [:]
        for (i, it) in bank.items.enumerated() { m[it.id] = i }
        return m
    }()

    public init(bank: BankStore, stats: StatsStore, pack: Pack) {
        self.bank = bank
        self.stats = stats
        self.pack = pack
    }

    /// Coalesce a pool into draw units: items sharing a `group` id are
    /// ONE indivisible case study — contiguous, in bank order.
    private func toUnits(_ pool: [BankItem]) -> [[BankItem]] {
        var groupIdx: [String: Int] = [:]
        var units: [[BankItem]] = []
        for it in pool {
            if it.group.isEmpty { units.append([it]); continue }
            if let gi = groupIdx[it.group] {
                units[gi].append(it)
            } else {
                groupIdx[it.group] = units.count
                units.append([it])
            }
        }
        for i in units.indices where units[i].count > 1 {
            units[i].sort {
                (bankOrder[$0.id] ?? .max) < (bankOrder[$1.id] ?? .max)
            }
        }
        return units
    }

    /// Whole units up to `cap` items — a case study never splits.
    private func flattenUpTo(_ units: [[BankItem]], cap: Int) -> [BankItem] {
        var out: [BankItem] = []
        for u in units where out.count + u.count <= cap { out += u }
        return out
    }


    /** Swift String.hashValue is intentionally randomized between launches,
     *  so exams need this stable fingerprint for reproducible shuffles. */
    private func stableHash(_ text: String) -> Int {
        var h: UInt64 = 5381
        for scalar in text.unicodeScalars {
            h = ((h &* 33) &+ UInt64(scalar.value)) & 0x7fffffff
        }
        return Int(h)
    }

    public func dueCount(_ todayEpoch: Int = StatsStore.epochDay()) -> Int {
        stats.dueIds(todayEpoch).count
    }

    public func weakSections() -> [String] {
        let enabled = stats.enabledSections
        return bank.sections()
            .filter { enabled == nil || enabled!.contains($0) }
            .sorted { stats.sectionReadiness($0, bank: bank) < stats.sectionReadiness($1, bank: bank) }
    }

    public func weakestSection() -> String? {
        weakSections().first
    }

    public func weakTopics(limit: Int = 3) -> [(chip: String, misses: Int, ids: [String])] {
        var perChip: [String: [BankItem]] = [:]
        var order: [String] = []
        for item in bank.items {
            if item.chip.isEmpty || !item.testable { continue }
            let st = stats.itemStage(item.id)
            if (StatsStore.stageMiss...StatsStore.stageD7).contains(st) {
                if perChip[item.chip] == nil {
                    order.append(item.chip)
                    perChip[item.chip] = []
                }
                perChip[item.chip]!.append(item)
            }
        }
        return order.map { chip in
            let items = perChip[chip]!
            let lapses = items.reduce(0) { $0 + stats.itemLapses($1.id) }
            return (chip: chip, misses: lapses, ids: items.map { $0.id })
        }
        .sorted { $0.misses > $1.misses }
        .prefix(limit)
        .map { $0 }
    }

    public func practiceSession(size: Int, focus: String? = nil, shuffle: Bool = true) -> [BankItem] {
        let p = pool(focus)
        return ranked(pool: p, cap: size, due: stats.dueIds(), shuffle: shuffle)
    }

    private func pool(_ focus: String?) -> [BankItem] {
        let raw: [BankItem]
        if let f = focus, !f.isEmpty {
            raw = bank.bySection(f)
        } else if let fs = stats.focusSections, !fs.isEmpty {
            raw = bank.items.filter { fs.contains($0.section) }
        } else {
            raw = bank.items
        }
        return raw.filter { $0.testable }
    }

    private func ranked(pool: [BankItem], cap: Int, due: Set<String>, shuffle: Bool) -> [BankItem] {
        // draw units: a due case-study part pulls its whole group
        let units = toUnits(pool)
        let dueUnits = units.filter { u in u.contains { due.contains($0.id) } }
        let freshUnits = units.filter { u in !u.contains { due.contains($0.id) } }
        let dueItems = (shuffle ? dueUnits.shuffled() : dueUnits).flatMap { $0 }
        let freshCap = max(0, cap - dueItems.count)
        if freshUnits.reduce(0, { $0 + $1.count }) <= freshCap {
            return Array((dueItems + freshUnits.flatMap { $0 }).prefix(cap))
        }

        var bySec: [String: [[BankItem]]] = [:]
        for u in (shuffle ? freshUnits.shuffled() : freshUnits) {
            bySec[u[0].section, default: []].append(u)
        }
        for k in bySec.keys {
            bySec[k]?.sort { a, b in
                let sa = stats.isSeen(a[0].id) ? 1 : 0
                let sb = stats.isSeen(b[0].id) ? 1 : 0
                if sa != sb { return sa < sb }
                return shuffle ? false : ((bankOrder[a[0].id] ?? 0) < (bankOrder[b[0].id] ?? 0))
            }
        }

        let secs = bySec.keys.sorted {
            stats.sectionReadiness($0, bank: bank) < stats.sectionReadiness($1, bank: bank)
        }
        var weights: [String: Double] = [:]
        for s in secs {
            weights[s] = 101.0 - Double(stats.sectionReadiness(s, bank: bank))
        }
        let totalW = max(1.0, weights.values.reduce(0, +))
        var raw: [String: Double] = [:]
        var quota: [String: Int] = [:]
        for s in secs {
            let r = Double(freshCap) * (weights[s] ?? 1.0) / totalW
            raw[s] = r
            quota[s] = Int(r)
        }
        var left = freshCap - quota.values.reduce(0, +)
        for s in secs.sorted(by: { (raw[$0]! - Double(quota[$0]!)) > (raw[$1]! - Double(quota[$1]!)) }) {
            if left > 0 {
                quota[s, default: 0] += 1
                left -= 1
            }
        }

        var out: [[BankItem]] = []
        var leftover: [[BankItem]] = []
        for s in secs {
            let q = quota[s] ?? 0
            var acc = 0
            for u in bySec[s] ?? [] {
                if acc + u.count <= q { out.append(u); acc += u.count }
                else { leftover.append(u) }
            }
        }
        var outCount = out.reduce(0) { $0 + $1.count }
        if outCount < freshCap {
            let weakOrder = weakSections()
            leftover.sort { a, b in
                let ia = weakOrder.firstIndex(of: a[0].section) ?? 999
                let ib = weakOrder.firstIndex(of: b[0].section) ?? 999
                if ia != ib { return ia < ib }
                return (stats.isSeen(a[0].id) ? 1 : 0) < (stats.isSeen(b[0].id) ? 1 : 0)
            }
            for u in leftover where u.count <= freshCap - outCount {
                out.append(u)
                outCount += u.count
            }
        }
        return Array((dueItems + flattenUpTo(out.shuffled(), cap: freshCap)).prefix(cap))
    }

    public func reviewSession(cap: Int = 20) -> [BankItem] {
        let dueIds = Set(stats.dueOrdered())
        // a missed case-study part reviews the whole case, in order
        let dueUnits = toUnits(bank.items.filter { $0.testable })
            .filter { u in u.contains { dueIds.contains($0.id) } }
        return flattenUpTo(dueUnits, cap: cap)
    }

    public func byIds(_ ids: [String]) -> [BankItem] {
        ids.compactMap { bank.byId($0) }
    }

    public func examSession(size: Int, seed: Int = 0) -> [BankItem] {
        let enabled = stats.enabledSections
        let secs = bank.sections().filter { enabled == nil || enabled!.contains($0) }
        let inScope = secs.filter { !bank.bySection($0).filter({ $0.testable }).isEmpty }
        let total = inScope.reduce(0) { $0 + bank.bySection($1).filter({ $0.testable }).count }
        guard total > 0 else { return [] }

        var raw: [String: Double] = [:]
        var quota: [String: Int] = [:]
        let oneEach = size >= inScope.count
        for s in inScope {
            let cnt = bank.bySection(s).filter { $0.testable }.count
            let r = Double(size * cnt) / Double(total)
            raw[s] = r
            quota[s] = oneEach ? max(1, Int(r)) : Int(r)
        }
        var left = size - quota.values.reduce(0, +)
        for s in inScope.sorted(by: { (raw[$0]! - Double(quota[$0]!)) > (raw[$1]! - Double(quota[$1]!)) }) {
            if left > 0 {
                quota[s, default: 0] += 1
                left -= 1
            }
        }

        var picks: [BankItem] = []
        for s in inScope {
            let p = bank.bySection(s).filter { $0.testable }
            let n = min(quota[s] ?? 0, p.count)
            guard n > 0 else { continue }
            if p.count <= n {
                picks.append(contentsOf: p)
            } else {
                var rng = SeededRNG(seed: 31 &* seed &+ 7 &+ stableHash(s))
                picks.append(contentsOf:
                    flattenUpTo(toUnits(p.shuffled(using: &rng)), cap: n))
            }
        }
        return Array(picks.prefix(size))
    }

    public func mockSession(seed: Int = 0) -> [BankItem] {
        guard let m = pack.mock else {
            return examSession(size: pack.evalSize, seed: seed)
        }
        let enabled = stats.enabledSections
        let secs = bank.sections().filter { enabled == nil || enabled!.contains($0) }
        var w = m.weights
        if w.isEmpty {
            for s in pack.sections where s.examSize > 0 {
                w[s.id] = s.examSize
            }
        }
        let inScope = secs.filter { (w[$0] ?? 0) > 0 }
        guard !inScope.isEmpty else {
            return examSession(size: m.size, seed: seed)
        }
        let totalW = max(1.0, Double(inScope.reduce(0) { $0 + (w[$1] ?? 0) }))
        var raw: [String: Double] = [:]
        var quota: [String: Int] = [:]
        for s in inScope {
            let r = Double(m.size * (w[s] ?? 0)) / totalW
            raw[s] = r
            quota[s] = Int(r)
        }
        var left = m.size - quota.values.reduce(0, +)
        for s in inScope.sorted(by: { (raw[$0]! - Double(quota[$0]!)) > (raw[$1]! - Double(quota[$1]!)) }) {
            if left > 0 {
                quota[s, default: 0] += 1
                left -= 1
            }
        }
        var picks: [BankItem] = []
        for s in inScope {
            picks.append(contentsOf: examSectionSession(section: s, size: quota[s] ?? 0, seed: seed))
        }
        if picks.count < m.size {
            // pools ran dry under the blueprint — top up with ungrouped
            // items only; a stray case-study part can't ride in alone
            let have = Set(picks.map { $0.id })
            let rest = secs.flatMap { bank.bySection($0) }
                .filter { $0.testable && !have.contains($0.id) && $0.group.isEmpty }
            var rng = SeededRNG(seed: 97 &* seed &+ 5)
            picks.append(contentsOf: rest.shuffled(using: &rng).prefix(m.size - picks.count))
        }
        var final = SeededRNG(seed: 31 &* seed &+ 17)
        return flattenUpTo(toUnits(picks).shuffled(using: &final), cap: m.size)
    }

    public func examSectionSession(section: String, size: Int, seed: Int = 0) -> [BankItem] {
        let p = bank.bySection(section).filter { $0.testable }
        guard !p.isEmpty, size > 0 else { return [] }
        if p.count <= size { return p }
        var rng = SeededRNG(seed: 31 &* seed &+ 7 &+ stableHash(section))
        return flattenUpTo(toUnits(p.shuffled(using: &rng)), cap: size)
    }

    public func sectionChunks(_ section: String) -> [[BankItem]] {
        let p = bank.bySection(section).filter { $0.testable }.sorted { $0.id < $1.id }
        let chunkSize = max(1, pack.examSize(section))
        // chunk at unit boundaries — a case study must not split
        // across Set N / Set N+1
        var out: [[BankItem]] = []
        var cur: [BankItem] = []
        for u in toUnits(p) {
            if cur.count + u.count > chunkSize && !cur.isEmpty {
                out.append(cur)
                cur = []
            }
            cur += u
        }
        if !cur.isEmpty { out.append(cur) }
        return out
    }

    public func flaggedSession(size: Int = 12) -> [BankItem] {
        Array(
            stats.bookmarkedIds()
                .compactMap { bank.byId($0) }
                .filter { $0.testable }
                .sorted { $0.id < $1.id }
                .prefix(size)
        )
    }

    public func dailyItem(_ todayEpoch: Int = StatsStore.epochDay()) -> BankItem? {
        let enabled = stats.enabledSections
        let p = bank.sections()
            .filter { enabled == nil || enabled!.contains($0) }
            .flatMap { bank.bySection($0) }
            .filter { $0.testable }
            .sorted { $0.id < $1.id }
        guard !p.isEmpty else { return nil }
        return p[abs(todayEpoch) % p.count]
    }
}
