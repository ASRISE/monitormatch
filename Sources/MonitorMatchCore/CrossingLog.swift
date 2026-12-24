import Foundation

/// 補正の記録の1行。位置と時刻だけで、画面の中身・キー入力・アプリの名前は入れない。
public struct CrossingLogLine: Equatable, Sendable {
    public enum Kind: String, Sendable {
        /// 届いた動き。
        case move
        /// 補正で移した。
        case warp
    }
    public var kind: Kind
    /// 動きが起きた時刻と、アプリが受け取った（移し終えた）時刻。秒。
    public var time: Double
    public var seen: Double
    /// 届いた位置と動いた量。
    public var location: CursorPoint
    public var moved: CursorPoint
    /// 読み直した本当の位置。
    public var now: CursorPoint
    /// 移した先と、直すつもりだった量。`move` の行では 0。
    public var target: CursorPoint
    public var shift: CursorPoint
    /// Mac がこれまでにマウスから受け取った動きの数。カーソルが止まっている間も増えていれば、手は動いていた。
    public var hand: Int

    public init(kind: Kind, time: Double, seen: Double, location: CursorPoint, moved: CursorPoint, now: CursorPoint,
                target: CursorPoint = CursorPoint(x: 0, y: 0), shift: CursorPoint = CursorPoint(x: 0, y: 0), hand: Int) {
        self.kind = kind; self.time = time; self.seen = seen; self.location = location; self.moved = moved; self.now = now
        self.target = target; self.shift = shift; self.hand = hand
    }

    var pointer: PointerMove { PointerMove(time: time, location: location, moved: moved) }

    public static let columns = "kind,time,seen,x,y,dx,dy,now_x,now_y,to_x,to_y,shift_x,shift_y,hand"

    public var text: String {
        let numbers = [location.x, location.y, moved.x, moved.y, now.x, now.y, target.x, target.y, shift.x, shift.y]
        return ([kind.rawValue, String(format: "%.4f", time), String(format: "%.4f", seen)]
            + numbers.map { String(format: "%.2f", $0) } + [String(hand)]).joined(separator: ",")
    }

    public init?(_ text: some StringProtocol) {
        let parts = text.split(separator: ",", omittingEmptySubsequences: false)
        guard parts.count == 14, let kind = Kind(rawValue: String(parts[0])), let hand = Int(parts[13]) else { return nil }
        let v = parts[1..<13].compactMap { Double($0) }
        guard v.count == 12, v.allSatisfy(\.isFinite) else { return nil }
        func point(_ i: Int) -> CursorPoint { CursorPoint(x: v[i], y: v[i + 1]) }
        self.init(kind: kind, time: v[0], seen: v[1], location: point(2), moved: point(4), now: point(6), target: point(8), shift: point(10), hand: hand)
    }
}

/// どの動きを残すかを決める。補正した前後だけ、境目の近くだけを残す。
public struct CrossingLogFilter: Sendable {
    /// 補正の前後に残す時間（秒）。
    public static let span = 0.5
    /// 境目からこれより遠い動きは残さない（ポイント）。
    public static let reach = 300.0

    private var before: [CrossingLogLine] = []
    private var until = -Double.infinity

    public init() {}

    /// 書き出す行を返す。
    public mutating func add(_ line: CrossingLogLine, distance: Double) -> [CrossingLogLine] {
        if line.kind == .warp {
            defer { before = [] }
            until = line.seen + Self.span
            return before + [line]
        }
        guard distance <= Self.reach else { return [] }
        if line.seen <= until { return [line] }
        before.removeAll { $0.seen < line.seen - Self.span }
        before.append(line)
        return []
    }
}

/// 記録から、引き戻された量と止まった時間を数える。
public struct CrossingLogReport: Equatable, Sendable {
    public struct Warp: Equatable, Sendable {
        /// 記録の中での時刻（秒）。
        public var at: Double
        /// 動いていた向きと逆に戻された量（ポイント）。
        public var pulledBack: Double
        /// 移してから、カーソルが次に動くまで（秒）。手を止めていたか、記録が切れていて分からないときは nil。
        public var stopped: Double?
        /// 止まっている間に、マウスから届いていた動きの数。
        public var handDuringStop: Int
        /// 次の動きが、移す前の位置の続きで届いた。
        public var cameBack: Bool
        /// 前に移してから 0.3秒以内に、また移した。
        public var isRepeated: Bool
    }

    /// これ以上なら「引き戻された」「止まった」と数える。
    public static let pullLimit = 2.0, stopLimit = 0.1, repeatLimit = 0.3

    public var warps: [Warp] = []
    /// 動きが起きてからアプリに届くまで（秒）。
    public var lags: [Double] = []

    public var pulled: [Warp] { warps.filter { $0.pulledBack >= Self.pullLimit } }
    public var stopped: [Warp] { warps.filter { ($0.stopped ?? 0) >= Self.stopLimit } }

    /// `#` で始まる行は、記録を始めた印。その前後はつながっていないとみなす。
    public init(_ text: String) {
        for part in text.split(separator: "\n").split(whereSeparator: { $0.hasPrefix("#") }) { read(part.compactMap { CrossingLogLine($0) }) }
    }

    private mutating func read(_ lines: [CrossingLogLine]) {
        lags += lines.filter { $0.kind == .move }.map { $0.seen - $0.time }
        var last = -Double.infinity
        for (i, w) in lines.enumerated() where w.kind == .warp {
            // 移す直前の 0.1秒の動き。向きと、手が動いていたかを見る。
            let before = lines[..<i].suffix(120).filter { $0.kind == .move && $0.time > w.seen - 0.1 && $0.time <= w.seen }
            let way = before.reduce(CursorPoint(x: 0, y: 0)) { $0 + $1.moved }
            let length = (way.x * way.x + way.y * way.y).squareRoot()
            // 直した分を除いて、本当の位置からどれだけ戻ったか。
            let lost = w.now + w.shift - w.target
            var result = Warp(at: w.seen, pulledBack: length > 0 ? max(0, (lost.x * way.x + lost.y * way.y) / length) : 0,
                              stopped: nil, handDuringStop: 0, cameBack: false, isRepeated: w.seen - last < Self.repeatLimit)
            last = w.seen

            // 移した後に起きた動きのうち、カーソルが本当に動いた最初の1つ。次に移すまでの間で探す。
            let after = lines[(i + 1)...].prefix { $0.kind == .move }.filter { $0.time > w.seen }
            if let first = after.first, Self.distance(w.now, w.target) >= 8,
               !CrossingTracker.includesWarp(first.pointer, from: w.now, to: w.target, after: before.last?.pointer) {
                let sum = first.moved
                result.cameBack = Self.distance(first.location, w.now + sum) < Self.distance(first.location, w.target + sum)
                    && Self.distance(first.location, w.now) < Self.distance(first.location, w.target)
            }
            let wasMoving = before.count >= 2 && w.seen - before.last!.time < 0.05
            if wasMoving, let next = after.first(where: { Self.distance($0.location, w.target) > 0.5 }) {
                result.stopped = next.time - w.seen
                result.handDuringStop = next.hand - w.hand
            }
            warps.append(result)
        }
    }

    private static func distance(_ a: CursorPoint, _ b: CursorPoint) -> Double {
        let d = a - b
        return (d.x * d.x + d.y * d.y).squareRoot()
    }
}
