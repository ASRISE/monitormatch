/// カーソルが境目を越えたときの、通った跡。合わせた線の確かめに使う。
///
/// 実際のカーソルの位置だけから作る。補正が効いていればまっすぐ、ずれていれば段の付いた跡になる。
/// 補正は越えた少し後に届くので、その間の位置は跡に入れない。
public struct CrossingTrail: Sendable {
    /// 1台の画面に描く分。点は、その画面の左上からのポイントで、境目に近い方から順に並ぶ。
    public struct Part: Equatable, Sendable {
        public var display: DisplayID
        public var points: [CursorPoint]
    }

    /// 越えてから、補正が済んだとみなすまで（秒）。
    static let settling = 0.02
    /// 片方の画面に描く長さ（mm）。
    public static let reach = 120.0
    /// 越える前と後の動きを、どれだけの間たどるか（秒）。
    static let memory = 0.6

    private struct Sample {
        var time: Double
        var point: CursorPoint
    }

    private let seam: Seam
    private let first: Display
    private let second: Display
    /// いまの画面での、直前の動き。
    private var recent: [Sample] = []
    private var before: [Sample] = []
    private var after: [Sample] = []
    private var side: EdgeMap.Side?
    private var crossedAt: Double?

    /// 境目の2台のどちらかの実寸が分からなければ nil。
    public init?(_ arrangement: Arrangement, seam: Seam) {
        guard let first = arrangement[seam.first], let second = arrangement[seam.second],
              arrangement.edges(of: seam) != nil else { return nil }
        self.seam = seam; self.first = first; self.second = second
    }

    /// 位置を1つ足す。描く跡が変わったら true。
    public mutating func add(_ point: CursorPoint, at time: Double) -> Bool {
        guard let now = [(EdgeMap.Side.first, first), (.second, second)].first(where: { Self.contains($0.1.frame, point) })?.0 else {
            // ほかの画面へ出た。
            clear()
            side = nil
            recent = []
            return false
        }
        if let side, side != now {
            before = recent
            recent = []
            after = []
            crossedAt = time
        }
        side = now
        if let crossedAt, time - crossedAt < Self.settling { return false }
        recent.append(Sample(time: time, point: point))
        recent.removeAll { time - $0.time > Self.memory }
        guard let crossedAt, time - crossedAt < Self.memory else { return false }
        after.append(Sample(time: time, point: point))
        return true
    }

    /// 跡を消す。次に越えるまで、何も描かない。
    public mutating func clear() {
        before = []
        after = []
        crossedAt = nil
    }

    /// 描く跡。越えていなければ空。
    public var parts: [Part] {
        guard crossedAt != nil, let side, !after.isEmpty else { return [] }
        let here = side == .first ? first : second, there = side == .first ? second : first
        return [part(there, side.other, Array(before.map(\.point).reversed())), part(here, side, after.map(\.point))].filter { $0.points.count > 1 }
    }

    /// 境目に近い順の点を、境目まで伸ばし、決めた長さで切る。
    private func part(_ display: Display, _ side: EdgeMap.Side, _ global: [CursorPoint]) -> Part {
        let f = display.frame, sideways = seam.direction == .sideBySide
        // 境目からの深さと、境目に沿った位置で考える。
        let points = global.map { p -> (depth: Double, along: Double) in
            let x = p.x - Double(f.x), y = p.y - Double(f.y)
            let across = sideways ? x : y, length = Double(sideways ? f.width : f.height)
            return (side == .first ? length - across : across, sideways ? y : x)
        }
        guard let start = points.first else { return Part(display: display.id, points: []) }
        var kept = [start]
        let limit = Self.reach / (display.scale(sideways ? .stacked : .sideBySide) ?? 0.25)
        // 境目までの足りない分は、いまの向きのまま伸ばす。
        let ahead = points.dropFirst().first { abs($0.depth - start.depth) >= 4 }
        let slope = ahead.map { ($0.along - start.along) / ($0.depth - start.depth) } ?? 0
        if start.depth > 0 { kept.insert((0, start.along - start.depth * min(max(slope, -1), 1)), at: 0) }
        for p in points.dropFirst() {
            let last = kept.last!
            if p.depth > limit {
                if last.depth < limit {
                    let t = (limit - last.depth) / (p.depth - last.depth)
                    kept.append((limit, last.along + (p.along - last.along) * t))
                }
                break
            }
            kept.append(p)
        }
        return Part(display: display.id, points: kept.map { p in
            let across = side == .first ? Double(sideways ? f.width : f.height) - p.depth : p.depth
            return sideways ? CursorPoint(x: across, y: p.along) : CursorPoint(x: p.along, y: across)
        })
    }

    private static func contains(_ f: GridRect, _ p: CursorPoint) -> Bool {
        p.x >= Double(f.x) && p.x < Double(f.maxX) && p.y >= Double(f.y) && p.y < Double(f.maxY)
    }
}
