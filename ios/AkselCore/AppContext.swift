import Foundation
import SwiftUI

public struct StateOption: Identifiable, Equatable {
    public var id: String { dir }
    public let dir: String
    public let label: String
}

public final class AppContext: ObservableObject {
    @Published public private(set) var pack: Pack
    @Published public private(set) var bank: BankStore
    @Published public private(set) var manual: ManualIndex
    @Published public private(set) var stats: StatsStore
    @Published public private(set) var planner: StudyPlanner
    @Published public private(set) var states: [StateOption] = []
    @Published public private(set) var currentPackDir: String

    public var isMultiState: Bool { !states.isEmpty }

    public var hasPickedState: Bool {
        UserDefaults.standard.string(forKey: "aksel.pack_dir") != nil
    }

    public init() {
        let dir = UserDefaults.standard.string(forKey: "aksel.pack_dir") ?? "pack"
        self.currentPackDir = dir
        let loadedStates = Self.loadStates()
        self.states = loadedStates

        let p = Self.loadPack(dir: dir)
        let b = Self.loadBank(dir: dir)
        let m = Self.loadManual(dir: dir, pack: p)
        let suite = (dir == "pack") ? "aksel" : "aksel_\(dir.replacingOccurrences(of: "packs/", with: ""))"
        let st = StatsStore(suiteName: suite)
        let pl = StudyPlanner(bank: b, stats: st, pack: p)

        self.pack = p
        self.bank = b
        self.manual = m
        self.stats = st
        self.planner = pl
    }

    public func selectState(_ dir: String) {
        let resolvedDir = (dir == "pack") ? "pack" : "packs/\(dir)"
        UserDefaults.standard.set(resolvedDir, forKey: "aksel.pack_dir")
        reload(dir: resolvedDir)
    }

    public func reload(dir: String? = nil) {
        let targetDir = dir ?? (UserDefaults.standard.string(forKey: "aksel.pack_dir") ?? "pack")
        self.currentPackDir = targetDir
        let p = Self.loadPack(dir: targetDir)
        let b = Self.loadBank(dir: targetDir)
        let m = Self.loadManual(dir: targetDir, pack: p)
        let suite = (targetDir == "pack") ? "aksel" : "aksel_\(targetDir.replacingOccurrences(of: "packs/", with: ""))"
        let st = StatsStore(suiteName: suite)
        let pl = StudyPlanner(bank: b, stats: st, pack: p)

        self.pack = p
        self.bank = b
        self.manual = m
        self.stats = st
        self.planner = pl
        objectWillChange.send()
    }

    public func notifyChanged() {
        objectWillChange.send()
    }

    // MARK: - Asset Loading from Bundle

    private static func findAssetURL(dir: String, name: String) -> URL? {
        if let u = Bundle.main.url(forResource: name, withExtension: nil, subdirectory: dir) {
            return u
        }
        if let u = Bundle.main.url(forResource: name, withExtension: nil, subdirectory: "assets/\(dir)") {
            return u
        }
        if let u = Bundle.main.url(forResource: name, withExtension: nil) {
            return u
        }
        return nil
    }

    public static func findPackResourceURL(dir: String, relativePath: String) -> URL? {
        if relativePath.hasPrefix("packs/") || relativePath.hasPrefix("pack/") {
            let parts = relativePath.split(separator: "/")
            if let file = parts.last {
                let sub = parts.dropLast().joined(separator: "/")
                if let u = Bundle.main.url(forResource: String(file), withExtension: nil, subdirectory: sub) {
                    return u
                }
            }
        }
        return findAssetURL(dir: dir, name: relativePath)
    }

    private static func loadStates() -> [StateOption] {
        guard let url = findAssetURL(dir: "packs", name: "states.json"),
              let data = try? Data(contentsOf: url),
              let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            return []
        }
        return arr.compactMap { o in
            guard let d = o["dir"] as? String, let l = o["label"] as? String else { return nil }
            return StateOption(dir: d, label: l)
        }
    }

    private static func loadPack(dir: String) -> Pack {
        guard let url = findAssetURL(dir: dir, name: "pack.json"),
              let data = try? Data(contentsOf: url) else {
            return Pack(id: "generic", name: "Aksel Prep")
        }
        return Pack.fromJson(data)
    }

    private static func loadBank(dir: String) -> BankStore {
        guard let url = findAssetURL(dir: dir, name: "bank.json"),
              let data = try? Data(contentsOf: url) else {
            return BankStore(items: [], sectionCounts: [:], orderedSectionKeys: [])
        }
        return BankStore.fromJson(data)
    }

    private static func loadManual(dir: String, pack: Pack) -> ManualIndex {
        guard let url = findAssetURL(dir: dir, name: "doc.txt"),
              let text = try? String(contentsOf: url, encoding: .utf8) else {
            return ManualIndex(doc: "")
        }
        return ManualIndex(doc: text, bookOf: pack.bookOf)
    }
}
