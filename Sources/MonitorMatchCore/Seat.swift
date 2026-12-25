import Foundation

/// 座った所から見た、立体の計算。目を原点に、画面を好きな所へ好きな向きで置く。
/// 線を合わせた後に残るずれを確かめるテストと、絵のためのもの。画面の配置や補正には使わない。
public struct Seat: Sendable {
    /// 長さは mm。x は右、y は下、z は奥。
    public struct Point: Equatable, Sendable {
        public var x, y, z: Double
        public init(_ x: Double, _ y: Double, _ z: Double) { self.x = x; self.y = y; self.z = z }
        static func + (a: Point, b: Point) -> Point { Point(a.x + b.x, a.y + b.y, a.z + b.z) }
        static func * (k: Double, a: Point) -> Point { Point(k * a.x, k * a.y, k * a.z) }
        func dot(_ b: Point) -> Double { x * b.x + y * b.y + z * b.z }
        func cross(_ b: Point) -> Point { Point(y * b.z - z * b.y, z * b.x - x * b.z, x * b.y - y * b.x) }
        var unit: Point { (1 / dot(self).squareRoot()) * self }
    }

    /// 画面の置き方。角度は度。
    public struct Pose: Equatable, Sendable {
        /// 画面の真ん中。
        public var center: Point
        /// 右の端が手前に来る向き。右に置いた画面を内側へ向けると正、左に置いた画面なら負。
        public var turn: Double
        /// 上の端が奥へ行く向き。後ろへ倒すと正。
        public var lean: Double
        /// 時計回り。
        public var roll: Double

        public init(_ center: Point, turn: Double = 0, lean: Double = 0, roll: Double = 0) {
            self.center = center; self.turn = turn; self.lean = lean; self.roll = roll
        }

        /// 画面の右向きと下向き。
        var axes: (right: Point, down: Point) {
            let (t, l, r) = (turn * .pi / 180, lean * .pi / 180, roll * .pi / 180)
            func put(_ x: Double, _ y: Double) -> Point {
                // 面の中で回し、後ろへ倒し、横へ向ける。
                let a = x * cos(r) - y * sin(r), b = x * sin(r) + y * cos(r), z = -b * sin(l)
                return Point(a * cos(t) + z * sin(t), b * cos(l), -a * sin(t) + z * cos(t))
            }
            return (put(1, 0), put(0, 1))
        }
    }

    public let arrangement: Arrangement
    public let poses: [DisplayID: Pose]

    /// 画面はどれも、大きさが分かっているものにする。
    public init(_ arrangement: Arrangement, _ poses: [DisplayID: Pose]) { self.arrangement = arrangement; self.poses = poses }

    /// 画面の左上から `x`、`y`（mm）の所。
    public func point(_ id: DisplayID, _ x: Double, _ y: Double) -> Point {
        let pose = poses[id]!, size = arrangement[id]!.size!, axes = pose.axes
        return pose.center + (x - size.width / 2) * axes.right + (y - size.height / 2) * axes.down
    }

    /// `gaze` の方を見たときの、見える場所。`gaze` が原点で、右と下が正。
    public func look(_ p: Point, toward gaze: Point) -> (x: Double, y: Double) {
        let f = gaze.unit, right = Point(0, 1, 0).cross(f).unit, down = f.cross(right)
        return (p.dot(right) / p.dot(f), p.dot(down) / p.dot(f))
    }

    // MARK: 境目

    /// 境目に向かい合う辺の、`mm` の所。`out` は、画面の外（相手の方）へ延ばす長さ。
    private func edge(_ seam: Seam, _ side: EdgeMap.Side, _ mm: Double, out: Double = 0) -> Point {
        let id = side == .first ? seam.first : seam.second, size = arrangement[id]!.size!, sideways = seam.direction == .sideBySide
        let across = side == .first ? (sideways ? size.width : size.height) + out : -out
        return sideways ? point(id, across, mm) : point(id, mm, across)
    }

    private func length(_ seam: Seam, _ side: EdgeMap.Side) -> Double {
        let size = arrangement[side == .first ? seam.first : seam.second]!.size!
        return seam.direction == .sideBySide ? size.height : size.width
    }

    /// 境目の真ん中。
    public func middle(_ seam: Seam) -> Point {
        0.5 * (edge(seam, .first, length(seam, .first) / 2) + edge(seam, .second, length(seam, .second) / 2))
    }

    /// `side` の辺の `mm` の所と、座った所から同じ高さ（上下の並びでは、同じ左右の場所）に見える、相手の辺の mm。
    /// 画面と画面の間はあいているので、どちらの線も、見た目のすき間の真ん中までまっすぐ延ばして、そこで比べる。
    public func facing(_ seam: Seam, _ side: EdgeMap.Side, _ mm: Double) -> Double {
        let f = middle(seam).unit, right = Point(0, 1, 0).cross(f).unit, down = f.cross(right)
        let (across, along) = seam.direction == .sideBySide ? (right, down) : (down, right)
        /// `from` から `step` の何倍進むと、`axis` の向きの見える場所が `q` になるか。
        func reach(_ from: Point, _ step: Point, _ axis: Point, _ q: Double) -> Double { (q * from.dot(f) - from.dot(axis)) / (step.dot(axis) - q * step.dot(f)) }
        let middles = [EdgeMap.Side.first, .second].map { edge(seam, $0, length(seam, $0) / 2) }, gap = middles.map { $0.dot(across) / $0.dot(f) }.reduce(0, +) / 2
        func out(_ side: EdgeMap.Side) -> Double {
            let from = middles[side == .first ? 0 : 1]
            return reach(from, edge(seam, side, length(seam, side) / 2, out: 1) + -1 * from, across, gap)
        }
        let p = edge(seam, side, mm, out: out(side)), far = out(side.other), from = edge(seam, side.other, 0, out: far)
        return reach(from, edge(seam, side.other, 1, out: far) + -1 * from, along, p.dot(along) / p.dot(f))
    }

    /// 両方の画面が向かい合って見える範囲（`first` の辺の mm）。
    public func shared(_ seam: Seam) -> ClosedRange<Double>? {
        let a = facing(seam, .second, 0), b = facing(seam, .second, length(seam, .second))
        let low = max(0, a), high = min(length(seam, .first), b)
        return low < high ? low...high : nil
    }

    /// 境目の端から端まで見て、カーソルが、つながって見える所からいちばん大きくて何 mm ずれて出るか。どちらの向きに越えるときも調べる。
    public func worst(_ seam: Seam, _ fit: EdgeFit) -> Double {
        guard let shared = shared(seam) else { return 0 }
        return (0...60).map { i in
            let x = shared.lowerBound + (shared.upperBound - shared.lowerBound) * Double(i) / 60, y = facing(seam, .first, x)
            return max(abs(fit.secondPosition(forFirst: x / fit.firstScale) * fit.secondScale - y), abs(fit.firstPosition(forSecond: y / fit.secondScale) * fit.firstScale - x))
        }.max()!
    }

    /// 座った所から見て、線がつながるように動かす。`ends` は、真ん中の線の後に動かす端の順。`slip` は、手元の狂い（ポイント）。
    /// `second` の側を動かし、画面の外へ出てしまうときだけ `first` の側を動かす。
    public func align(_ start: AlignmentDraft, ends: [AlignmentDraft.End] = [], slip: Int = 0) -> AlignmentDraft {
        var draft = start
        let seam = draft.seam, edges = draft.edges
        func points(_ mm: Double, _ scale: Double) -> Int { Int((mm / scale).rounded()) }
        if let shared = shared(seam), !shared.contains(Double(draft.line.first) * edges.firstScale) {
            draft.slide(.first, by: points((shared.lowerBound + shared.upperBound) / 2, edges.firstScale) - draft.line.first)
        }
        let x = Double(draft.line.first) * edges.firstScale
        draft.slide(.second, by: points(facing(seam, .first, x), edges.secondScale) - draft.line.second + slip)
        draft.chooseEnds()
        let y = Double(draft.line.second) * edges.secondScale
        for (i, end) in ends.enumerated() {
            guard let a = draft.end(end, .first), let b = draft.end(end, .second) else { continue }
            let to = facing(seam, .first, x + a), slip = i % 2 == 0 ? -slip : slip
            if (0...length(seam, .second)).contains(to) {
                draft.slide(end, on: .second, by: points(to - y - b, edges.secondScale) + slip)
            } else {
                draft.slide(end, on: .first, by: points(facing(seam, .second, y + b) - x - a, edges.firstScale) + slip)
            }
            draft.chooseEnds()
        }
        return draft
    }
}
