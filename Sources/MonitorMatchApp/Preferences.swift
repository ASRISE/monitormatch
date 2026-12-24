import Foundation
import MonitorMatchCore

public enum Language: String, CaseIterable, Sendable {
    case ja, en

    /// Mac の言語の並び順で、先に出てくる方。どちらも無ければ英語。
    public static func preferred(_ codes: [String]) -> Language {
        for code in codes {
            if code.hasPrefix("ja") { return .ja }
            if code.hasPrefix("en") { return .en }
        }
        return .en
    }
}

/// この Mac の中だけに置く設定。外へは何も送らない。
public final class Preferences: RecordStore, SizeOverrides, DeskStore {
    private let defaults: UserDefaults
    /// Mac の言語に合わせる。
    public let language: Language
    public init(_ defaults: UserDefaults = .standard, language: Language = .preferred(Locale.preferredLanguages)) {
        self.defaults = defaults; self.language = language
    }

    public var previous: ArrangementRecord? {
        get { decoded("previousArrangement") }
        set { setEncoded(newValue, "previousArrangement") }
    }

    /// 線を合わせた結果。画面の組と解像度ごと。
    public var desks: [DeskFits] {
        get { decoded("desks") ?? [] }
        set { setEncoded(newValue, "desks") }
    }

    /// カーソルの補正を切っている。
    public var correctionIsOff: Bool {
        get { flag("correctionIsOff") }
        set { setFlag(newValue, "correctionIsOff") }
    }

    /// 窓を閉じても補正が続くことを、もう伝えた。
    public var knowsClosing: Bool {
        get { flag("knowsClosing") }
        set { setFlag(newValue, "knowsClosing") }
    }

    private func flag(_ key: String) -> Bool { (defaults.object(forKey: key) as? NSNumber)?.boolValue ?? false }
    private func setFlag(_ on: Bool, _ key: String) { set(on ? NSNumber(value: true) : nil, key) }

    public func inches(for id: DisplayID) -> Double? {
        ((defaults.object(forKey: "inches") as? [String: Any])?[id.key] as? NSNumber)?.doubleValue
    }

    public func setInches(_ value: Double?, for id: DisplayID) {
        var all = defaults.object(forKey: "inches") as? [String: Any] ?? [:]
        all[id.key] = value.map { NSNumber(value: $0) }
        defaults.set(all, forKey: "inches")
    }

    private func set(_ value: Any?, _ key: String) {
        if let value { defaults.set(value, forKey: key) } else { defaults.removeObject(forKey: key) }
    }

    private func decoded<T: Decodable>(_ key: String) -> T? {
        (defaults.object(forKey: key) as? Data).flatMap { try? JSONDecoder().decode(T.self, from: $0) }
    }

    private func setEncoded<T: Encodable>(_ value: T?, _ key: String) {
        set(value.flatMap { try? JSONEncoder().encode($0) }, key)
    }
}

/// 何も保存しない設定の置き場所。テストと `--check` と `--demo` で使い、本物の設定に触らない。
public final class MemoryDefaults: UserDefaults {
    private var values: [String: Any] = [:]
    public init() { super.init(suiteName: nil)! }
    public override func object(forKey key: String) -> Any? { values[key] }
    public override func set(_ value: Any?, forKey key: String) { values[key] = value }
    public override func removeObject(forKey key: String) { values[key] = nil }
}
