import Foundation
import SwiftUI
import UIKit

// MARK: - Pack Configuration (pack.json)

public struct Pack {
    public struct PMock {
        public let size: Int
        public let minutes: Int
        public let weights: [String: Int]
    }

    public struct PScaled {
        public let bands: [(Int, Int)]
        public let note: String
        public let mode: String
        /// non-empty = only these section ids feed the estimate (AFQT)
        public let sections: [String]

        public func score(pct: Double) -> Int {
            guard !bands.isEmpty else { return 0 }
            if pct <= Double(bands.first!.0) { return bands.first!.1 }
            if pct >= Double(bands.last!.0) { return bands.last!.1 }
            for i in 1..<bands.count {
                let (p1, s1) = bands[i - 1]
                let (p2, s2) = bands[i]
                if pct <= Double(p2) {
                    let ratio = (pct - Double(p1)) / Double(max(1, p2 - p1))
                    return s1 + Int((Double(s2 - s1) * ratio).rounded())
                }
            }
            return bands.last!.1
        }

        public func composite(sectionScores: [Int]) -> Int {
            guard !sectionScores.isEmpty else { return 0 }
            if mode == "avg" {
                return Int((Double(sectionScores.reduce(0, +)) / Double(sectionScores.count)).rounded())
            }
            return sectionScores.reduce(0, +)
        }
    }

    public struct PSection: Identifiable {
        public let id: String
        public let label: String
        public let core: Bool
        public let examSize: Int
        public let colorHex: String
    }

    public struct PBook: Identifiable {
        public let id: String
        public let label: String
        public let title: String?
        public let sub: String?
        public let asset: String?
        public let prefix: String?
        public let secLo: Int?
        public let secHi: Int?
        public let isDefault: Bool
    }

    public struct PFocusBucket: Identifiable {
        public let id: String
        public let label: String
        public let sections: Set<String>
        public let units: Set<String>

        public func owns(section: String, unitId: String) -> Bool {
            sections.contains(section) && units.contains(unitId)
        }
    }

    public let id: String
    public let name: String
    public let evalSize: Int
    public let passPct: Int
    public let milesGoal: Int
    public let sections: [PSection]
    public let books: [PBook]
    public let strings: [String: String]
    public let tabsUi: Bool
    public let accentHex: String
    public let focusBuckets: [PFocusBucket]
    public let mock: PMock?
    public let scaled: PScaled?

    private let byId: [String: PSection]

    public static let defaultExamSize = 20

    public init(
        id: String,
        name: String,
        evalSize: Int = 10,
        passPct: Int = 80,
        milesGoal: Int = 1000,
        sections: [PSection] = [],
        books: [PBook] = [],
        strings: [String: String] = [:],
        tabsUi: Bool = false,
        accentHex: String = "#4372FF",
        focusBuckets: [PFocusBucket] = [],
        mock: PMock? = nil,
        scaled: PScaled? = nil
    ) {
        self.id = id
        self.name = name
        self.evalSize = evalSize
        self.passPct = passPct
        self.milesGoal = milesGoal
        self.sections = sections
        self.books = books
        self.strings = strings
        self.tabsUi = tabsUi
        self.accentHex = accentHex
        self.focusBuckets = focusBuckets
        self.mock = mock
        self.scaled = scaled
        self.byId = Dictionary(uniqueKeysWithValues: sections.map { ($0.id, $0) })
    }

    public func s(_ key: String) -> String {
        strings[key] ?? ""
    }

    public func label(_ section: String) -> String {
        byId[section]?.label ?? section
    }

    public func sectionColor(_ section: String) -> Color {
        Color(hex: byId[section]?.colorHex ?? accentHex)
    }

    public func examSize(_ section: String) -> Int {
        byId[section]?.examSize ?? Self.defaultExamSize
    }

    public var coreSections: Set<String> {
        Set(sections.filter { $0.core }.map { $0.id })
    }

    public var optionalSections: [String] {
        sections.filter { !$0.core }.map { $0.id }
    }

    public func orderedSections(bank: BankStore) -> [String] {
        let have = Set(bank.sections())
        let declared = sections.map { $0.id }.filter { have.contains($0) }
        let extras = bank.sections().filter { byId[$0] == nil }
        return declared + extras
    }

    public func bookOf(_ label: String) -> String {
        var secNum: Int? = nil
        if let range = label.range(of: #"§\s*([\d.]+)"#, options: .regularExpression) {
            let match = String(label[range])
            let digits = match.replacingOccurrences(of: "§", with: "").trimmingCharacters(in: .whitespaces)
            if let firstPart = digits.split(separator: ".").first {
                secNum = Int(firstPart)
            }
        }
        for b in books {
            if let prefix = b.prefix, !prefix.isEmpty, label.hasPrefix(prefix) {
                return b.id
            }
            if let lo = b.secLo, let hi = b.secHi, let n = secNum, (lo...hi).contains(n) {
                return b.id
            }
        }
        return books.first(where: { $0.isDefault })?.id ?? books.first?.id ?? ""
    }

    public static func fromJson(_ data: Data) -> Pack {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return Pack(id: "generic", name: "Prep")
        }
        let accent = (root["accent"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "#4372FF"
        let secArr = root["sections"] as? [[String: Any]] ?? []
        let secs: [PSection] = secArr.map { o in
            PSection(
                id: o["id"] as? String ?? "",
                label: o["label"] as? String ?? "",
                core: o["core"] as? Bool ?? false,
                examSize: o["exam"] as? Int ?? defaultExamSize,
                colorHex: (o["color"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? accent
            )
        }
        let bookArr = root["books"] as? [[String: Any]] ?? []
        let bks: [PBook] = bookArr.map { o in
            PBook(
                id: o["id"] as? String ?? "",
                label: o["label"] as? String ?? "",
                title: (o["title"] as? String).flatMap { $0.isEmpty ? nil : $0 },
                sub: (o["sub"] as? String).flatMap { $0.isEmpty ? nil : $0 },
                asset: (o["asset"] as? String).flatMap { $0.isEmpty ? nil : $0 },
                prefix: (o["prefix"] as? String).flatMap { $0.isEmpty ? nil : $0 },
                secLo: o["secLo"] as? Int,
                secHi: o["secHi"] as? Int,
                isDefault: o["default"] as? Bool ?? false
            )
        }
        let strs = root["strings"] as? [String: String] ?? [:]
        var mockObj: PMock? = nil
        if let m = root["mock"] as? [String: Any], let size = m["size"] as? Int {
            let mins = m["minutes"] as? Int ?? 0
            let w = m["weights"] as? [String: Int] ?? [:]
            mockObj = PMock(size: size, minutes: mins, weights: w)
        }
        var scaledObj: PScaled? = nil
        if let sc = root["scaled"] as? [String: Any], let rawBands = sc["bands"] as? [[Int]] {
            let pairs = rawBands.compactMap { b -> (Int, Int)? in
                guard b.count >= 2 else { return nil }
                return (b[0], b[1])
            }
            scaledObj = PScaled(bands: pairs, note: sc["note"] as? String ?? "", mode: sc["mode"] as? String ?? "sum", sections: sc["sections"] as? [String] ?? [])
        }
        var buckets: [PFocusBucket] = []
        if let focus = root["focus"] as? [String: Any],
           let bArr = focus["buckets"] as? [[String: Any]] {
            buckets = bArr.map { o in
                PFocusBucket(
                    id: o["id"] as? String ?? "",
                    label: o["label"] as? String ?? "",
                    sections: Set(o["sections"] as? [String] ?? []),
                    units: Set(o["units"] as? [String] ?? [])
                )
            }
        }
        return Pack(
            id: root["id"] as? String ?? "generic",
            name: root["name"] as? String ?? "Prep",
            evalSize: root["evalSize"] as? Int ?? 10,
            passPct: root["passPct"] as? Int ?? 80,
            milesGoal: root["milesGoal"] as? Int ?? 1000,
            sections: secs,
            books: bks,
            strings: strs,
            tabsUi: (root["ui"] as? String) == "tabs",
            accentHex: accent,
            focusBuckets: buckets,
            mock: mockObj,
            scaled: scaledObj
        )
    }
}

// MARK: - BankItem & BankStore (bank.json)

public struct BankItem: Identifiable, Equatable {
    public let id: String
    public let unitId: String
    public let kind: String
    public let prompt: String
    public let options: [String]
    public let correctIdx: Int
    public let answer: String
    public let quote: String
    public let chip: String
    public let section: String
    public let stimulus: String
    public let explanation: String
    /// Per-option notes aligned with options; incorrect-choice notes explain why they fail.
    public let optionNotes: [String]
    public let image: String
    public let entry: Bool
    public let group: String
    /// multi (select-all-that-apply) / ordered — full correct-index sets
    public let correctIdxs: [Int]
    /// matrix — rows classified into columns, key = col index per row
    public let matrixRows: [String]
    public let matrixCols: [String]
    public let matrixKey: [Int]
    /// dropdown — cloze blanks, per-blank choices, key = choice index per blank
    public let blanks: [String]
    public let dropdowns: [[String]]
    public let dropdownKey: [Int]

    public var isMulti: Bool { kind == "sata" }
    public var isOrdered: Bool { kind == "ordering" }
    public var isMatrix: Bool { kind == "matrix" }
    public var isDropdown: Bool { kind == "dropdown" }

    public var testable: Bool {
        entry || !options.isEmpty || isMatrix || isDropdown
    }
}

public final class BankStore {
    public let items: [BankItem]
    public let sectionCounts: [String: Int]
    private let byIdMap: [String: BankItem]
    private let orderedSectionKeys: [String]

    public init(items: [BankItem], sectionCounts: [String: Int], orderedSectionKeys: [String]) {
        self.items = items
        self.sectionCounts = sectionCounts
        self.orderedSectionKeys = orderedSectionKeys
        self.byIdMap = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) })
    }

    public func sections() -> [String] {
        orderedSectionKeys
    }

    public func bySection(_ section: String) -> [BankItem] {
        items.filter { $0.section == section }
    }

    public func byId(_ id: String) -> BankItem? {
        byIdMap[id]
    }

    public static func fromJson(_ data: Data) -> BankStore {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return BankStore(items: [], sectionCounts: [:], orderedSectionKeys: [])
        }
        let secDict = root["sections"] as? [String: Int] ?? [:]
        let rawItems = root["items"] as? [[String: Any]] ?? []
        let markerRegex = try? NSRegularExpression(pattern: #"\s*=+\s*§[^=]*=+\s*"#)

        var parsed: [BankItem] = []
        var seenSecs: [String] = []
        var seenSecSet = Set<String>()

        for o in rawItems {
            let rawQuote = o["quote"] as? String ?? ""
            let cleanQuote: String
            if let rx = markerRegex {
                let range = NSRange(rawQuote.startIndex..<rawQuote.endIndex, in: rawQuote)
                cleanQuote = rx.stringByReplacingMatches(in: rawQuote, range: range, withTemplate: " ")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
            } else {
                cleanQuote = rawQuote.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            let sec = o["section"] as? String ?? ""
            if !sec.isEmpty && !seenSecSet.contains(sec) {
                seenSecSet.insert(sec)
                seenSecs.append(sec)
            }
            let opts = o["options"] as? [String] ?? []
            let cIdx = o["correct_idx"] as? Int ?? -1
            let isEntry = o["entry"] as? Bool ?? false
            let rawAns = o["answer"] as? String ?? ""
            let resolvedAns = (rawAns.isEmpty && !isEntry && cIdx >= 0 && cIdx < opts.count) ? opts[cIdx] : rawAns
            parsed.append(
                BankItem(
                    id: o["id"] as? String ?? "",
                    unitId: o["unit_id"] as? String ?? "",
                    kind: o["kind"] as? String ?? "",
                    prompt: o["prompt"] as? String ?? "",
                    options: opts,
                    correctIdx: cIdx,
                    answer: resolvedAns,
                    quote: cleanQuote,
                    chip: o["chip"] as? String ?? "",
                    section: sec,
                    stimulus: o["stimulus"] as? String ?? "",
                    explanation: o["explanation"] as? String ?? "",
                    optionNotes: o["option_notes"] as? [String] ?? [],
                    image: o["image"] as? String ?? "",
                    entry: isEntry,
                    group: o["group"] as? String ?? "",
                    correctIdxs: o["correct_indices"] as? [Int] ?? [],
                    matrixRows: o["matrix_rows"] as? [String] ?? [],
                    matrixCols: o["matrix_cols"] as? [String] ?? [],
                    matrixKey: o["matrix_correct"] as? [Int] ?? [],
                    blanks: (o["dropdowns"] as? [[String: Any]] ?? []).map { $0["label"] as? String ?? "" },
                    dropdowns: (o["dropdowns"] as? [[String: Any]] ?? []).map { $0["options"] as? [String] ?? [] },
                    dropdownKey: (o["dropdowns"] as? [[String: Any]] ?? []).map { $0["correct_idx"] as? Int ?? 0 }
                )
            )
        }
        for k in secDict.keys where !seenSecSet.contains(k) {
            seenSecSet.insert(k)
            seenSecs.append(k)
        }
        return BankStore(items: parsed, sectionCounts: secDict, orderedSectionKeys: seenSecs)
    }
}

// MARK: - ManualIndex (doc.txt)

public final class ManualIndex {
    public struct Section: Identifiable, Equatable {
        public var id: String { "\(start)-\(label)" }
        public let label: String
        public let text: String
        public let start: Int
    }

    public let sections: [Section]
    private let bookOf: (String) -> String

    public init(doc: String, bookOf: @escaping (String) -> String = { _ in "" }) {
        self.bookOf = bookOf
        guard let rx = try? NSRegularExpression(pattern: #"===\s*(.+?)\s*==="#) else {
            self.sections = []
            return
        }
        let ns = doc as NSString
        let matches = rx.matches(in: doc, range: NSRange(location: 0, length: ns.length))
        var out: [Section] = []
        for (i, m) in matches.enumerated() {
            let label = ns.substring(with: m.range(at: 1)).trimmingCharacters(in: .whitespacesAndNewlines)
            let bodyStart = m.range.location + m.range.length
            let bodyEnd = (i + 1 < matches.count) ? matches[i + 1].range.location : ns.length
            let body = ns.substring(with: NSRange(location: bodyStart, length: max(0, bodyEnd - bodyStart)))
                .trimmingCharacters(in: .whitespacesAndNewlines)
            out.append(Section(label: label, text: body, start: m.range.location))
        }
        self.sections = out
    }

    public func search(term: String, book: String? = nil) -> [Section] {
        let q = Set(Self.tokenize(term))
        return sections.filter { s in
            let bookMatch = (book == nil || bookOf(s.label) == book)
            guard bookMatch else { return false }
            if q.isEmpty { return true }
            let toks = Set(Self.tokenize("\(s.label) \(s.text)"))
            return q.isSubset(of: toks)
        }
    }

    public func findByChip(_ chip: String) -> Section? {
        let c = chip.trimmingCharacters(in: .whitespacesAndNewlines)
        if let exact = sections.first(where: { $0.label.caseInsensitiveCompare(c) == .orderedSame }) {
            return exact
        }
        if let numRange = c.range(of: #"§\s*([\d.]+)"#, options: .regularExpression) {
            let numMatch = String(c[numRange])
            var prefix = numMatch
            if let volRange = c.range(of: #"^([A-Za-z]+)\s*§"#, options: .regularExpression) {
                let vol = String(c[volRange]).replacingOccurrences(of: "§", with: "").trimmingCharacters(in: .whitespaces)
                let num = numMatch.replacingOccurrences(of: "§", with: "").trimmingCharacters(in: .whitespaces)
                prefix = "\(vol) § \(num)"
            }
            if let hit = sections.first(where: { $0.label.hasPrefix(prefix) }) {
                return hit
            }
        }
        let prefix16 = String(c.prefix(16))
        return sections.first(where: { $0.label.localizedCaseInsensitiveContains(prefix16) })
    }

    internal static func tokenize(_ text: String) -> [String] {
        let lower = text.lowercased()
        let parts = lower.components(separatedBy: CharacterSet.alphanumerics.inverted)
        return parts.filter { !$0.isEmpty }
    }
}

// MARK: - Adaptive Light / Dark Theme Tokens

public enum AkselTheme {
    private static func dynamic(light: UInt32, dark: UInt32) -> Color {
        Color(UIColor { traits in
            let hex = (traits.userInterfaceStyle == .dark) ? dark : light
            return UIColor(
                red: CGFloat((hex >> 16) & 0xFF) / 255.0,
                green: CGFloat((hex >> 8) & 0xFF) / 255.0,
                blue: CGFloat(hex & 0xFF) / 255.0,
                alpha: 1.0
            )
        })
    }

    public static let bg = dynamic(light: 0xF9F9FB, dark: 0x0D121C)
    public static let surface = dynamic(light: 0xFFFFFF, dark: 0x161E2E)
    public static let surface2 = dynamic(light: 0xEDF1FF, dark: 0x1F2A40)
    public static let text = dynamic(light: 0x212121, dark: 0xEDF1F7)
    public static let dim = dynamic(light: 0x7B7D82, dark: 0x9AA6BA)
    public static let hairline = dynamic(light: 0xE4E4E4, dark: 0x28344B)
    public static let track = dynamic(light: 0xEDEDED, dark: 0x253147)
    public static let cardTint = dynamic(light: 0xE0E7FB, dark: 0x1B2742)
    public static let chipTint = dynamic(light: 0xE9EDF8, dark: 0x1E2A42)
    public static let explTint = dynamic(light: 0xE8ECFB, dark: 0x182236)
    public static let correctTint = dynamic(light: 0xE2F2F0, dark: 0x113028)
    public static let wrongTint = dynamic(light: 0xFBE6E6, dark: 0x35181C)
}

// MARK: - Color Hex Helper

public extension Color {
    init(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&int)
        let r, g, b: UInt64
        switch cleaned.count {
        case 6:
            (r, g, b) = ((int >> 16) & 0xFF, (int >> 8) & 0xFF, int & 0xFF)
        case 8:
            (r, g, b) = ((int >> 16) & 0xFF, (int >> 8) & 0xFF, int & 0xFF)
        default:
            (r, g, b) = (67, 114, 255)
        }
        self.init(
            .sRGB,
            red: Double(r) / 255.0,
            green: Double(g) / 255.0,
            blue: Double(b) / 255.0,
            opacity: 1.0
        )
    }
}
