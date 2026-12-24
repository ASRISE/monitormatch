/// カーソルの位置と動いた量。座標は Mac の配置と同じ（左上が原点、y は下へ増える）。
public struct CursorPoint: Equatable, Sendable {
    public var x: Double
    public var y: Double
    public init(x: Double, y: Double) { self.x = x; self.y = y }

    public static func + (a: CursorPoint, b: CursorPoint) -> CursorPoint { CursorPoint(x: a.x + b.x, y: a.y + b.y) }
    public static func - (a: CursorPoint, b: CursorPoint) -> CursorPoint { CursorPoint(x: a.x - b.x, y: a.y - b.y) }
    static func * (a: CursorPoint, k: Double) -> CursorPoint { CursorPoint(x: a.x * k, y: a.y * k) }
}

/// カーソルが境目をまたぐときの補正。机の上で同じ高さ（上下の並びなら同じ左右の位置）に当たる点を計算する。
/// 線を合わせた境目だけを直し、合わせていない境目は Mac の動きのままにする。
public struct Crossing: Equatable, Sendable {
    public let arrangement: Arrangement
    public let maps: [Seam: EdgeMap]

    /// `fits` のうち、いまの配置で本当に接している境目だけを使う。
    public init(_ arrangement: Arrangement, fits: [Seam: EdgeFit]) {
        self.arrangement = arrangement
        var maps: [Seam: EdgeMap] = [:]
        for seam in arrangement.seams {
            guard let fit = fits[seam], let a = arrangement[seam.first], let b = arrangement[seam.second] else { continue }
            maps[seam] = EdgeMap(fit: fit, firstLength: a.frame.length(seam.direction), secondLength: b.frame.length(seam.direction))
        }
        self.maps = maps
    }

    /// 配置だけではずれが残る境目か。
    public func corrects(_ seam: Seam) -> Bool {
        guard let map = maps[seam], let edges = arrangement.edges(of: seam) else { return false }
        return !map.fit.residual(edges, offset: edges.offset).isFlush
    }

    /// 直すものがあるか。無ければ、カーソルを見る必要も無い。
    public var isNeeded: Bool { maps.keys.contains(where: corrects) }

    // MARK: 1回の動き

    /// 1回の動きで見つかった、直すべきこと。
    public struct Correction: Equatable, Sendable {
        public enum Kind: Sendable {
            /// Mac が通した。境目に沿った向きのずれだけを直す。
            case shift
            /// Mac が止めた。机の上では向かいに画面があるので、通す。
            case pass
        }
        public var kind: Kind
        /// 越える前の画面と、Mac がカーソルを置いた画面と、机の上で正しい画面。
        public var start: DisplayID
        public var landed: DisplayID
        public var end: DisplayID
        /// Mac がカーソルを置いた位置と、机の上で正しい位置。
        public var mac: CursorPoint
        public var goal: CursorPoint
        /// 越える前の画面から出た端と、最後の画面に入った向き。
        var leaving: Side
        var entering: Side
        /// 直す量。
        public var shift: CursorPoint { goal - mac }
    }

    /// 前の位置・動いた量・いまの位置から、カーソルを移す先を返す。何もしなくてよいときは nil。
    public func destination(from previous: CursorPoint, moved: CursorPoint, to current: CursorPoint) -> CursorPoint? {
        correction(from: previous, moved: moved, to: current).flatMap { target(for: $0, now: current) }
    }

    /// 直すことがあるかを調べる。Mac が自分で通す所では、Mac が越えるまで待つ。
    public func correction(from previous: CursorPoint, moved: CursorPoint, to current: CursorPoint) -> Correction? {
        guard moved.x.isFinite, moved.y.isFinite, let start = display(at: previous), let now = display(at: current) else { return nil }
        let isStopped = start.id == now.id
        if isStopped, start.frame.contains(previous + moved) { return nil }
        // 動いた量よりずっと遠くにいるなら、ほかのアプリがカーソルを移したということ。
        if !isStopped, Self.isJump(from: previous, to: current, moved: moved) { return nil }
        guard let end = walk(from: previous, on: start, along: isStopped ? moved : current - previous, macWentTo: isStopped ? nil : now.id)
        else { return nil }
        if isStopped, !isDeadEnd(current, of: start.frame, at: end.leaving, moved: moved, from: previous) { return nil }
        let found = Correction(kind: isStopped ? .pass : .shift, start: start.id, landed: now.id, end: end.display.id,
                               mac: current, goal: end.point, leaving: end.leaving, entering: end.entering)
        // Mac の動きとほとんど同じなら触らない。
        guard let target = target(for: found, now: current) else { return nil }
        return end.display.id == now.id && abs(target.x - current.x) < 1 && abs(target.y - current.y) < 1 ? nil : found
    }

    /// 見つけてから今までに、カーソルはさらに動いている。その分を残したまま直した位置を返す。
    /// もう越えた先（行き止まりなら、止まっている端）にいないときは nil。
    public func target(for c: Correction, now: CursorPoint) -> CursorPoint? {
        guard let here = arrangement[c.landed]?.frame, here.contains(now), let f = arrangement[c.end]?.frame else { return nil }
        if c.kind == .pass, !Self.isAtEdge(now, of: here, c.leaving) { return nil }
        let p = c.goal + (now - c.mac), side = c.entering
        // 移す先は整数の位置。端数を残すと、行ったり来たりするうちに少しずつ流れていく。
        // 進む向きは、先へ切り上げる。手前へ戻すことは、わずかでもしない。
        // 0.01 は計算の誤差の分。整数ちょうどのはずの位置が、1つ先へ出ないようにする。
        func ahead(_ v: Double) -> Double { side == .right || side == .bottom ? (v - 0.01).rounded(.up) : (v + 0.01).rounded(.down) }
        let whole = side.isSideways ? CursorPoint(x: ahead(p.x), y: p.y.rounded()) : CursorPoint(x: p.x.rounded(), y: ahead(p.y))
        return Self.awayFromCorner(Self.clamped(whole, in: f), in: f, enteredThrough: side)
    }

    /// Mac がそこで止めていて、配置の上でも、すぐ向こうに画面が無いか。
    private func isDeadEnd(_ p: CursorPoint, of f: GridRect, at side: Side, moved: CursorPoint, from previous: CursorPoint) -> Bool {
        guard Self.isAtEdge(p, of: f, side) else { return false }
        // 端に沿った向きは、手の動きに付いてくるはず。来ないなら、ほかのアプリがカーソルを固定している。
        let wanted = Self.clamped(previous + moved, in: f)
        guard side.isSideways ? abs(p.y - wanted.y) <= 2 + abs(moved.y) * 0.25 : abs(p.x - wanted.x) <= 2 + abs(moved.x) * 0.25 else { return false }
        switch side {
        case .right: return display(at: CursorPoint(x: Double(f.maxX) + 0.5, y: p.y)) == nil
        case .left: return display(at: CursorPoint(x: Double(f.x) - 0.5, y: p.y)) == nil
        case .bottom: return display(at: CursorPoint(x: p.x, y: Double(f.maxY) + 0.5)) == nil
        case .top: return display(at: CursorPoint(x: p.x, y: Double(f.y) - 0.5)) == nil
        }
    }

    static func isJump(from a: CursorPoint, to b: CursorPoint, moved: CursorPoint) -> Bool {
        abs(b.x - a.x) > abs(moved.x) * 2 + 40 || abs(b.y - a.y) > abs(moved.y) * 2 + 40
    }

    /// 越えた境目の線から、どれだけ離れているか。
    func distance(_ p: CursorPoint, fromEdgeOf c: Correction) -> Double {
        guard let f = arrangement[c.end]?.frame else { return .infinity }
        switch c.entering {
        case .right: return abs(p.x - Double(f.x))
        case .left: return abs(p.x - Double(f.maxX))
        case .bottom: return abs(p.y - Double(f.y))
        case .top: return abs(p.y - Double(f.maxY))
        }
    }

    /// いちばん近い、線を合わせた境目までの距離。
    public func distanceToNearestEdge(_ p: CursorPoint) -> Double {
        maps.keys.compactMap { seam -> Double? in
            guard let f = arrangement[seam.second]?.frame else { return nil }
            return seam.direction == .sideBySide ? abs(p.x - Double(f.x)) : abs(p.y - Double(f.y))
        }.min() ?? .infinity
    }

    /// 机の上をたどる。1回の動きで2つ以上の境目を越えることもある。
    /// どこもまたがない、または合わせていない境目に出たときは nil。
    private func walk(from: CursorPoint, on: Display, along: CursorPoint, macWentTo: DisplayID?)
        -> (display: Display, point: CursorPoint, leaving: Side, entering: Side)? {
        var here = on, point = from, rest = along, sides: (first: Side, last: Side)?
        // またぐのは画面の数まで。間に、端で止まって向きが変わる分が入る。
        for _ in 0..<(arrangement.displays.count * 2 + 2) {
            guard let exit = Self.exit(of: here.frame, from: point, along: rest) else {
                return sides.map { (here, point + rest, $0.first, $0.last) }
            }
            point = point + rest * exit.time
            rest = rest * (1 - exit.time)
            switch neighbor(of: here, through: exit.side, at: point, macWentTo: macWentTo) {
            case .unknown:
                return nil
            case .landing(let next, let position):
                point = Self.entry(to: next.frame, through: exit.side, at: position)
                here = next
                sides = (sides?.first ?? exit.side, exit.side)
            case .wall:
                // 向かいに画面が無い。端に沿った動きだけが残る。
                point = Self.settledOnEdge(point, in: here.frame)
                if exit.side.isSideways { rest.x = 0 } else { rest.y = 0 }
            }
        }
        return nil
    }

    private enum Neighbor {
        case landing(Display, position: Double)
        case wall
        /// まだ線を合わせていない境目。どこに出すべきかが分からない。
        case unknown
    }

    private func neighbor(of display: Display, through side: Side, at point: CursorPoint, macWentTo: DisplayID?) -> Neighbor {
        let direction: SeamDirection = side.isSideways ? .sideBySide : .stacked
        let from: EdgeMap.Side = side == .right || side == .bottom ? .first : .second
        let position = (side.isSideways ? point.y : point.x) - Double(display.frame.start(direction))
        var facing: [(Display, Double)] = [], nearest: (Display, Double)?, hasUnknown = false
        for seam in arrangement.seams where seam.direction == direction && (from == .first ? seam.first : seam.second) == display.id {
            guard let map = maps[seam], let other = arrangement[from == .first ? seam.second : seam.first] else {
                hasUnknown = true
                continue
            }
            let landing = map.cross(from: from, at: position)
            if landing.isFacing { facing.append((other, landing.position)) }
            if other.id == macWentTo { nearest = (other, landing.position) }
        }
        // 測り方のわずかなずれで2台が重なって見えるときは、Mac が選んだ方に従う。
        if let best = facing.first(where: { $0.0.id == macWentTo }) ?? facing.first { return .landing(best.0, position: best.1) }
        if hasUnknown { return .unknown }
        // 机の上では向かいに画面が無いのに、Mac は通した。通したままにして、出る場所だけをいちばん近い端に寄せる。
        if let nearest { return .landing(nearest.0, position: nearest.1) }
        return .wall
    }

    // MARK: 画面の端

    enum Side: Sendable {
        case left, right, top, bottom
        var isSideways: Bool { self == .left || self == .right }
    }

    func display(at p: CursorPoint) -> Display? { arrangement.displays.first { $0.frame.contains(p) } }

    /// 進む途中で最初に出る端と、そこまでの割合（0〜1）。画面の中で終わるなら nil。
    private static func exit(of f: GridRect, from p: CursorPoint, along v: CursorPoint) -> (side: Side, time: Double)? {
        let end = p + v
        var found: [(side: Side, time: Double)] = []
        if end.x >= Double(f.maxX), v.x > 0 { found.append((.right, (Double(f.maxX) - p.x) / v.x)) }
        if end.x < Double(f.x), v.x < 0 { found.append((.left, (Double(f.x) - p.x) / v.x)) }
        if end.y >= Double(f.maxY), v.y > 0 { found.append((.bottom, (Double(f.maxY) - p.y) / v.y)) }
        if end.y < Double(f.y), v.y < 0 { found.append((.top, (Double(f.y) - p.y) / v.y)) }
        return found.min { $0.time < $1.time }.map { ($0.side, min(max($0.time, 0), 1)) }
    }

    /// 端のすぐ内側に置くための、ごくわずかな幅。
    private static let hair = 1e-6

    private static func entry(to f: GridRect, through side: Side, at position: Double) -> CursorPoint {
        let along = side.isSideways ? Double(f.y) + position : Double(f.x) + position
        let point: CursorPoint
        switch side {
        case .right: point = CursorPoint(x: Double(f.x), y: along)
        case .left: point = CursorPoint(x: Double(f.maxX), y: along)
        case .bottom: point = CursorPoint(x: along, y: Double(f.y))
        case .top: point = CursorPoint(x: along, y: Double(f.maxY))
        }
        return settledOnEdge(point, in: f)
    }

    private static func settledOnEdge(_ p: CursorPoint, in f: GridRect) -> CursorPoint {
        CursorPoint(x: min(max(p.x, Double(f.x)), Double(f.maxX) - hair), y: min(max(p.y, Double(f.y)), Double(f.maxY) - hair))
    }

    /// Mac が画面の端で止めたときの位置。
    static func clamped(_ p: CursorPoint, in f: GridRect) -> CursorPoint {
        CursorPoint(x: min(max(p.x, Double(f.x)), Double(f.maxX - 1)), y: min(max(p.y, Double(f.y)), Double(f.maxY - 1)))
    }

    /// 端で止まっているか。Mac は、画面の右と下では最後の1ポイントの中で止める。
    private static func isAtEdge(_ p: CursorPoint, of f: GridRect, _ side: Side) -> Bool {
        switch side {
        case .right: return p.x >= Double(f.maxX - 1)
        case .left: return p.x <= Double(f.x)
        case .bottom: return p.y >= Double(f.maxY - 1)
        case .top: return p.y <= Double(f.y)
        }
    }

    /// 角にカーソルを置くと動く Mac の機能（ホットコーナー）を、思わず動かさないために空ける幅。
    static let cornerMargin = 3.0

    /// 角に出るときは、境目に沿って少しだけ内側に寄せる。
    private static func awayFromCorner(_ p: CursorPoint, in f: GridRect, enteredThrough side: Side) -> CursorPoint {
        let left = Double(f.x), right = Double(f.maxX - 1), top = Double(f.y), bottom = Double(f.maxY - 1), m = cornerMargin
        guard min(p.x - left, right - p.x) < m, min(p.y - top, bottom - p.y) < m else { return p }
        return side.isSideways ? CursorPoint(x: p.x, y: min(max(p.y, top + m), bottom - m))
                               : CursorPoint(x: min(max(p.x, left + m), right - m), y: p.y)
    }

    /// 動いた量は整数で届くことがあり、位置とぴったりは合わない。
    static func isClose(_ a: CursorPoint, to b: CursorPoint, moved: CursorPoint) -> Bool {
        abs(a.x - b.x) <= 2 + abs(moved.x) * 0.25 && abs(a.y - b.y) <= 2 + abs(moved.y) * 0.25
    }
}

/// マウスの動き1回分。
public struct PointerMove: Equatable, Sendable {
    /// 起きた時刻（秒）。アプリに届くのは、これより少し後になる。
    public var time: Double
    public var location: CursorPoint
    public var moved: CursorPoint
    public init(time: Double, location: CursorPoint, moved: CursorPoint) {
        self.time = time; self.location = location; self.moved = moved
    }
}

extension GridRect {
    /// 右と下の端は、その画面に入らない。
    func contains(_ p: CursorPoint) -> Bool {
        p.x >= Double(x) && p.x < Double(maxX) && p.y >= Double(y) && p.y < Double(maxY)
    }
}
