/// 続けて届く動きを順に受け取り、いつ、どこへ移すかを決める。
///
/// 動きは、起きてから数ミリ秒遅れて届く。届いた位置で越えたことを見つけ、移す先は、いまの本当の位置から決める。
public struct CrossingTracker: Sendable {
    /// 移すと決めた1回分。
    public struct Step: Equatable, Sendable {
        public var correction: Crossing.Correction
        /// 移す直前の、本当の位置。
        public var now: CursorPoint
        public var target: CursorPoint
    }

    /// 1度移したら、境目からこれだけ離れるまで次は移さない。境目の上で細かく往復しても、続けて飛ばない。
    static let clearance = 16.0
    /// 移した後も、移す前の位置で動きが届くことがある。それを待つ時間（秒）。
    static let settlingTime = 0.1

    public let crossing: Crossing
    /// 続けて、移したはずの所にカーソルが無かった回数。
    public private(set) var ignoredMoves = 0

    private var last: CursorPoint?
    private var movedAt = -Double.infinity
    /// 移した直後だけ入る。`since` は、移してから届いた動きの合計。
    private var justMoved: (from: CursorPoint, to: CursorPoint, since: CursorPoint)?
    /// 直前の手の動き。移した分は入れない。
    private var hand: PointerMove?
    /// 見つけたが、まだ移していないこと。
    private var waiting: Crossing.Correction?
    /// 直前に移した境目。離れたら消える。
    private var recent: Crossing.Correction?
    /// `recent` の間に、行き止まりを押し続けた量。
    private var pushed = 0.0
    /// ほかのアプリがカーソルを固定している。
    private var isHeld = false

    public init(_ crossing: Crossing) { self.crossing = crossing }

    /// `now` は、いまの本当の位置を読む。移すかどうかを決めるときだけ呼ぶ。
    public mutating func handle(_ move: PointerMove, now: () -> CursorPoint?) -> Step? {
        // 移す前に起きた動きが、後から届いたもの。その分は、移す直前に読んだ位置にもう入っている。
        guard move.time > movedAt, !isStillSettling(move) else {
            hand = move
            return nil
        }
        let isFirst = justMoved != nil
        justMoved = nil
        let previous = last
        last = move.location
        guard let previous else { return nil }

        if move.location != previous {
            isHeld = false
        } else if !isFirst, let here = crossing.display(at: previous),
                  !Crossing.isClose(previous, to: Crossing.clamped(previous + move.moved, in: here.frame), moved: move.moved) {
            isHeld = true
        }
        // 移した直後の1回は、移した分が「動いた量」に混ざって届くことがある。
        let moved = isFirst ? move.location - previous : move.moved
        hand = PointerMove(time: move.time, location: move.location, moved: moved)
        if isHeld || Crossing.isJump(from: previous, to: move.location, moved: moved) {
            cancel()
            recent = nil
            return nil
        }
        if let edge = recent, crossing.distance(move.location, fromEdgeOf: edge) >= Self.clearance { recent = nil }
        look(from: previous, moved: moved, to: move.location)

        guard let found = waiting else { return nil }
        if found.kind == .pass { waiting = nil } // 行き止まりは、押している間だけ
        let here = now() ?? move.location
        guard isClear(found, at: here), let target = crossing.target(for: found, now: here) else { return nil }
        return Step(correction: found, now: here, target: target)
    }

    /// 越えたか、行き止まりを押したかを見る。
    private mutating func look(from previous: CursorPoint, moved: CursorPoint, to location: CursorPoint) {
        let found = crossing.correction(from: previous, moved: moved, to: location)
        pushed = found?.kind == .pass ? pushed + max(abs(moved.x), abs(moved.y)) : 0
        let here = crossing.display(at: location)?.id
        if let waiting, here == waiting.start, found?.kind != .pass {
            // 直す前に、元の画面へ戻った。元の画面での位置は正しいままなので、直すものは無い。
            self.waiting = nil
        } else if let found {
            waiting = found
        } else if here != crossing.display(at: previous)?.id {
            waiting = nil
        }
    }

    private func isClear(_ found: Crossing.Correction, at now: CursorPoint) -> Bool {
        if recent == nil { return true }
        return found.kind == .pass ? pushed >= Self.clearance : crossing.distance(now, fromEdgeOf: found) >= Self.clearance
    }

    /// 移した後も、移す前の続きの位置で届いているか。
    private mutating func isStillSettling(_ move: PointerMove) -> Bool {
        guard let (from, to, since) = justMoved else { return false }
        // わずかな移動では見分けが付かない。
        guard Self.distance(from, to) >= 8 else { return false }
        if since == CursorPoint(x: 0, y: 0), Self.includesWarp(move, from: from, to: to, after: hand) {
            // Mac は、移したことを知っている。
            ignoredMoves = 0
            return false
        }
        let sum = since + move.moved, p = move.location
        // 手が速く動いた分も、移した分が「動いた量」に混ざった場合も、間違えないように両方で確かめる。
        let isOld = Self.distance(p, from + sum) < Self.distance(p, to + sum) && Self.distance(p, from) < Self.distance(p, to)
        guard isOld else {
            ignoredMoves = 0
            return false
        }
        justMoved?.since = sum
        if move.time - movedAt < Self.settlingTime { return true }
        // 待っても変わらない。移せていなかった。
        ignoredMoves += 1
        justMoved = nil
        recent = nil
        last = p
        return true
    }

    /// 移した直後の1回の「動いた量」に、移した分が混ざっているか。
    ///
    /// 実機（macOS 27.3.1）では毎回混ざって届き、届いた位置も移した先の続きだった。混ざらずに移す前の位置の続きで届いたときと、
    /// 位置だけでは見分けられない。手の速さは1回の間に大きくは変わらないので、直前の手の動きに近い方を選ぶ。
    static func includesWarp(_ first: PointerMove, from: CursorPoint, to: CursorPoint, after hand: PointerMove?) -> Bool {
        let jump = to - from
        // 間が空いたら、手は止まっていたとみなす。
        let before = hand.flatMap { first.time - $0.time < 0.05 ? $0.moved : nil } ?? CursorPoint(x: 0, y: 0)
        let change = first.moved - before
        return change.x * jump.x + change.y * jump.y > (jump.x * jump.x + jump.y * jump.y) / 2
    }

    /// 移し終えた。`time` より前に起きた動きは、もう古い。
    public mutating func didMove(_ step: Step, at time: Double) {
        justMoved = (step.now, step.target, CursorPoint(x: 0, y: 0))
        last = step.target
        movedAt = time
        recent = step.correction
        waiting = nil
        pushed = 0
    }

    /// 見つけたことを、直さずに忘れる。カーソルが隠れているときなど。
    public mutating func cancel() { waiting = nil }

    private static func distance(_ a: CursorPoint, _ b: CursorPoint) -> Double {
        let d = a - b
        return (d.x * d.x + d.y * d.y).squareRoot()
    }
}
