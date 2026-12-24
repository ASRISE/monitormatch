/// 作り物の Mac。マウスの動きを渡すと、本物と同じように画面の端で止めたり、となりへ通したりする。
/// 遅れは無い（遅れを確かめるのは `TimedMac`）。テストと `--trace` で使い、本物のカーソルには触らない。
public struct PretendMac: Sendable {
    public private(set) var cursor: CursorPoint
    public private(set) var jumps = 0
    private let arrangement: Arrangement
    private var tracker: CrossingTracker?
    private var time = 0.0

    /// `crossing` が nil なら、補正の無い、ふだんの Mac。
    public init(_ arrangement: Arrangement, crossing: Crossing?, at cursor: CursorPoint) {
        self.arrangement = arrangement
        self.cursor = cursor
        tracker = crossing.map(CrossingTracker.init)
        _ = tracker?.handle(PointerMove(time: 0, location: cursor, moved: CursorPoint(x: 0, y: 0)), now: { cursor })
    }

    public mutating func move(_ dx: Double, _ dy: Double) {
        time += 1
        cursor = TimedMac.moved(cursor, dx, dy, in: arrangement)
        let here = cursor
        guard let step = tracker?.handle(PointerMove(time: time, location: here, moved: CursorPoint(x: dx, y: dy)), now: { here }) else { return }
        cursor = step.target
        jumps += 1
        tracker?.didMove(step, at: time)
    }
}
