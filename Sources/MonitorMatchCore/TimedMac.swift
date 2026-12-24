/// 時間の流れる、作り物の Mac。手の動きはすぐカーソルに伝わり、アプリには遅れて届く。
/// 遅れ・まとめて届く間隔・移した後に止まる時間を変えて、実機で起きそうなことを再現する。本物のカーソルには触らない。
public struct TimedMac: Sendable {
    public struct Habits: Sendable {
        /// マウスが動きを伝える間隔（秒）。
        public var sample: Double
        /// アプリに知らせる間隔（秒）。`sample` より長ければ、まとめて1回になる。
        public var report: Double
        /// 起きてからアプリに届くまで（秒）。
        public var lag: Double
        /// カーソルを移した後、手の動きがカーソルに伝わらない時間（秒）。
        public var freeze: Double
        /// 止まっている間も、動いた量だけは届くか。
        public var reportsWhileFrozen: Bool
        /// 移した後も、届く位置が移す前のままになっている時間（秒）。
        public var settling: Double
        /// 移した分が、次に届く「動いた量」に混ざるか。実機（macOS 27.3.1）では毎回混ざった。
        public var mixesWarp: Bool

        public init(sample: Double = 0.008, report: Double = 0.008, lag: Double = 0.007, freeze: Double = 0,
                    reportsWhileFrozen: Bool = false, settling: Double = 0, mixesWarp: Bool = false) {
            self.sample = sample; self.report = report; self.lag = lag; self.freeze = freeze
            self.reportsWhileFrozen = reportsWhileFrozen; self.settling = settling; self.mixesWarp = mixesWarp
        }
    }

    public private(set) var cursor: CursorPoint
    public private(set) var time = 100.0
    public private(set) var isFrozen = false
    private let arrangement: Arrangement
    private let habits: Habits
    private var waiting: [PointerMove] = []
    private var unreported = CursorPoint(x: 0, y: 0)
    private var reportedAt = 100.0
    private var warp: (at: Double, by: CursorPoint)?

    public init(_ arrangement: Arrangement, _ habits: Habits, at cursor: CursorPoint) {
        self.arrangement = arrangement; self.habits = habits; self.cursor = cursor
    }

    /// 手を1回分動かす。
    public mutating func hand(_ dx: Double, _ dy: Double) {
        time += habits.sample
        isFrozen = warp.map { time - $0.at < habits.freeze } ?? false
        if !isFrozen { cursor = Self.moved(cursor, dx, dy, in: arrangement) }
        if !isFrozen || habits.reportsWhileFrozen { unreported = unreported + CursorPoint(x: dx, y: dy) }
        guard time - reportedAt >= habits.report - 1e-9, unreported != CursorPoint(x: 0, y: 0) else { return }
        // 動いた量は整数で届き、余りは次に回る。
        let whole = CursorPoint(x: unreported.x.rounded(.towardZero), y: unreported.y.rounded(.towardZero))
        unreported = unreported - whole
        reportedAt = time
        var location = cursor
        if let warp, time - warp.at < habits.settling { location = location - warp.by }
        waiting.append(PointerMove(time: time, location: location, moved: whole))
    }

    /// もう届いている動きを、古い順に1つ取り出す。
    public mutating func next() -> PointerMove? {
        guard let first = waiting.first, first.time + habits.lag <= time + 1e-9 else { return nil }
        return waiting.removeFirst()
    }

    /// アプリがカーソルを移す。
    public mutating func move(to point: CursorPoint) {
        warp = (time, point - cursor)
        if habits.mixesWarp { unreported = unreported + (point - cursor) }
        cursor = point
    }

    /// 本物と同じように、となりへ通すか、画面の端で止める。
    static func moved(_ p: CursorPoint, _ dx: Double, _ dy: Double, in arrangement: Arrangement) -> CursorPoint {
        let wanted = CursorPoint(x: p.x + dx, y: p.y + dy)
        if arrangement.displays.contains(where: { $0.frame.contains(wanted) }) { return wanted }
        guard let here = arrangement.displays.first(where: { $0.frame.contains(p) }) else { return p }
        return Crossing.clamped(wanted, in: here.frame)
    }
}
