/// 1つの机（画面の組と解像度）で、線を合わせて分かったこと。
public struct DeskFits: Codable, Equatable, Sendable {
    public var desk: ArrangementRecord
    public var fits: [Seam: EdgeFit]
    /// 「元に戻す」で戻る先。いちばん新しい合わせ始めの前に使っていた値。
    public var before: [Seam: EdgeFit]?

    public init(desk: ArrangementRecord, fits: [Seam: EdgeFit] = [:], before: [Seam: EdgeFit]? = nil) {
        self.desk = desk; self.fits = fits; self.before = before
    }
}

public protocol DeskStore: AnyObject {
    var desks: [DeskFits] { get set }
}

/// 合わせた結果を、画面の組と解像度ごとに覚える。書くたびに保存するので、途中でアプリが落ちても残る。
public final class FitMemory {
    private let store: DeskStore
    private var now: DeskFits?
    /// 合わせ始めてから、何か覚えたか。
    private var hasRecorded = false

    public init(store: DeskStore) { self.store = store }

    public var fits: [Seam: EdgeFit] { now?.fits ?? [:] }

    /// つないである画面が変わった。位置だけの違いなら、同じ机とみなす。
    public func load(_ arrangement: Arrangement?) {
        guard let arrangement else { return now = nil }
        if let now, now.desk.fits(arrangement) { return }
        hasRecorded = false
        now = store.desks.first { $0.desk.fits(arrangement) } ?? DeskFits(desk: ArrangementRecord(arrangement))
    }

    /// 新しく合わせ始める。
    public func begin() { hasRecorded = false }

    /// 何度測り直しても、`undoAll` は合わせ始める前まで戻る。
    public func record(_ fit: EdgeFit, for seam: Seam) {
        guard now != nil else { return }
        if !hasRecorded { now!.before = now!.fits }
        hasRecorded = true
        now!.fits[seam] = fit
        save()
    }

    /// 画面を並べ替えた。段差の変わった境目の値だけを忘れる。
    /// 続けて線を合わせても、`undoAll` は並べ替える前まで戻る。
    public func rearranged(forgetting outdated: [Seam]) {
        guard now != nil else { return }
        now!.before = now!.fits
        hasRecorded = true
        outdated.forEach { now!.fits[$0] = nil }
        save()
    }

    public var canUndoAll: Bool { now?.before.map { $0 != now?.fits } ?? false }

    /// 合わせ始める前の値に戻す。
    public func undoAll() {
        guard now != nil, let before = now!.before else { return }
        now!.fits = before
        now!.before = nil
        hasRecorded = false
        save()
    }

    /// 大きさを入れ直した画面が入っている机は、測った値の mm が変わるので、全部忘れる。
    public func forget(_ id: DisplayID) {
        store.desks.removeAll { $0.desk.items.contains { $0.id == id } }
        if now?.desk.items.contains(where: { $0.id == id }) == true {
            now!.fits = [:]
            now!.before = nil
            hasRecorded = false
        }
    }

    private func save() {
        guard let now else { return }
        // 新しく使った順に、20組まで。
        let others = store.desks.filter { $0.desk.key != now.desk.key }
        store.desks = Array(([now] + others).prefix(20))
    }
}

private extension ArrangementRecord {
    /// 位置を除いた、画面の組と解像度。
    var key: [String] { items.map { "\($0.id.key) \($0.frame.width) \($0.frame.height)" } }
}
