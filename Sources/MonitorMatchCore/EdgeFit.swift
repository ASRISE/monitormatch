/// 境目で向かい合う2つの辺の、いまの配置。長さと位置はポイント、大きさは mm/ポイント。
public struct EdgePair: Equatable, Sendable {
    public var firstLength: Int
    public var secondLength: Int
    public var firstScale: Double
    public var secondScale: Double
    /// `first` の辺の始まりから見た、`second` の辺の始まり。
    public var offset: Int

    public init(firstLength: Int, secondLength: Int, firstScale: Double, secondScale: Double, offset: Int) {
        self.firstLength = firstLength; self.secondLength = secondLength
        self.firstScale = firstScale; self.secondScale = secondScale; self.offset = offset
    }

    /// カーソルが通れる範囲。`first` の辺の始まりからのポイント。
    public func contact(offset: Double) -> (start: Double, end: Double) {
        (max(0, offset), min(Double(firstLength), offset + Double(secondLength)))
    }
    public var contact: (start: Double, end: Double) { contact(offset: Double(offset)) }

    /// 配置をどう動かしても残る、端から端のずれ（mm）。1ポイントの大きさの違いだけで決まる。
    public var spread: Double {
        let c = contact
        return max(0, c.end - c.start) * abs(secondScale - firstScale)
    }

    /// 机の上の位置をまだ測っていないときの仮定。「いまの配置は、通れる範囲の真ん中で合っている」とみなす。
    public var assumedFit: EdgeFit {
        let c = contact
        let middle = (c.start + c.end) / 2
        return EdgeFit(first: middle, second: middle - Double(offset), firstScale: firstScale, secondScale: secondScale)
    }
}

/// 線を合わせて分かった、2つの辺の位置関係。
///
/// 1か所だけ合わせたときは、机の上の位置（mm）がそのまま対応する。手前や奥にある画面、傾けた画面では、座った所から見た大きさが違うので、
/// 端でも合わせてもらい、その比も覚える。まっすぐな辺なら、どこにどう傾けて置いても、対応は `ratio * t / (1 + bend * t)` の形になる
/// （`t` は、`second` の始まりと同じ高さから測った、`first` の辺の mm）。
public struct EdgeFit: Codable, Equatable, Sendable {
    public var firstScale: Double
    public var secondScale: Double
    /// `first` の辺の始まりから見た、`second` の辺の始まり（mm）。
    public var shift: Double
    /// `second` の始まりの所で、`first` の 1mm と同じ長さに見える、`second` の辺の mm。
    public var ratio = 1.0
    /// 辺に沿って進むと、その比がどれだけ変わるか（1mm あたり）。
    public var bend = 0.0

    public init(firstScale: Double, secondScale: Double, shift: Double, ratio: Double = 1, bend: Double = 0) {
        self.firstScale = firstScale; self.secondScale = secondScale; self.shift = shift
        self.ratio = ratio; self.bend = bend
    }

    /// 前の版で覚えた値には、比が無い。
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        firstScale = try c.decode(Double.self, forKey: .firstScale)
        secondScale = try c.decode(Double.self, forKey: .secondScale)
        shift = try c.decode(Double.self, forKey: .shift)
        ratio = try c.decodeIfPresent(Double.self, forKey: .ratio) ?? 1
        bend = try c.decodeIfPresent(Double.self, forKey: .bend) ?? 0
    }

    /// 合わせた線から。`first` と `second` は、それぞれの辺の始まりから線までのポイント。
    public init(first: Double, second: Double, firstScale: Double, secondScale: Double) {
        self.init(firstScale: firstScale, secondScale: secondScale, shift: first * firstScale - second * secondScale)
    }

    // MARK: ずれ

    /// `first` の辺の `position` から境目を越えたとき、カーソルが何 mm ずれて出るか。
    /// 正なら下（上下の並びでは右）へずれる。
    public func error(at position: Double, offset: Double) -> Double {
        shift + along((position - offset) * secondScale) - position * firstScale
    }

    /// `second` の辺の始まりから `mm` の所を、`first` の辺の mm で測った長さ。
    func along(_ mm: Double) -> Double { mm / max(ratio - bend * mm, ratio * Self.least) }

    /// 遠くへ伸ばした所で、割る数が 0 や負にならないようにする下限。`AlignmentDraft` は、辺の上では必ずこれより大きくなる範囲でしか合わせさせない。
    static let least = 0.2

    /// 目で見て分かるほどの違いが無い。同じ配置のまま、もう一度線を離したときなど。
    public func isNearly(_ other: EdgeFit, firstLength: Int) -> Bool {
        [0, Double(firstLength) / 2, Double(firstLength)].allSatisfy { abs(secondPosition(forFirst: $0) - other.secondPosition(forFirst: $0)) * secondScale < 1 }
    }

    public func residual(_ edges: EdgePair, offset: Int) -> Residual {
        let c = edges.contact(offset: Double(offset))
        return Residual(
            start: error(at: c.start, offset: Double(offset)),
            middle: error(at: (c.start + c.end) / 2, offset: Double(offset)),
            end: error(at: c.end, offset: Double(offset))
        )
    }

    /// 通れる範囲の真ん中でずれが 0 になる配置。上下の端のずれが同じ大きさになり、いちばん小さく済む。
    ///
    /// 「いちばん大きいずれを最小にする」と決めると、わずかに触れるだけの配置が選ばれてしまう。
    /// 真ん中で合わせると決めれば答えは1つで、`offset` を増やすとずれは必ず減るので二分法で求まる。
    public func bestOffset(firstLength: Int, secondLength: Int) -> Int {
        let edges = EdgePair(firstLength: firstLength, secondLength: secondLength,
                             firstScale: firstScale, secondScale: secondScale, offset: 0)
        // 実際の位置が大きく離れていても、境目がなくならないように短い方の 1/10 は接したままにする。
        let keep = max(1, min(firstLength, secondLength) / 10)
        var low = Double(keep - secondLength), high = Double(firstLength - keep)
        let limits = (Int(low), Int(high))
        for _ in 0..<60 {
            let mid = (low + high) / 2
            let c = edges.contact(offset: mid)
            if error(at: (c.start + c.end) / 2, offset: mid) > 0 { low = mid } else { high = mid }
        }
        return min(max(Int(((low + high) / 2).rounded()), limits.0), limits.1)
    }

    // MARK: 辺の上の対応づけ（またぐ時の補正が使う）

    /// `first` の辺の点と、机の上で同じ高さにある `second` の辺の点。
    public func secondPosition(forFirst position: Double) -> Double {
        let t = position * firstScale - shift
        return ratio * t / max(1 + bend * t, Self.least) / secondScale
    }

    /// `second` の辺の点と、机の上で同じ高さにある `first` の辺の点。
    public func firstPosition(forSecond position: Double) -> Double {
        (along(position * secondScale) + shift) / firstScale
    }
}

/// 向かい合う辺の上の点を、実寸で対応づける。両方向に使える。
public struct EdgeMap: Equatable, Sendable {
    public enum Side: Sendable {
        case first, second
        public var other: Side { self == .first ? .second : .first }
    }

    public struct Landing: Equatable, Sendable {
        /// 相手の辺の始まりからのポイント。辺の外に出るときは、いちばん近い端。
        public var position: Double
        /// 机の上で、相手の画面が実際に向かい側にあるか。
        public var isFacing: Bool
    }

    public var fit: EdgeFit
    public var firstLength: Int
    public var secondLength: Int

    public init(fit: EdgeFit, firstLength: Int, secondLength: Int) {
        self.fit = fit; self.firstLength = firstLength; self.secondLength = secondLength
    }

    public func cross(from side: Side, at position: Double) -> Landing {
        let raw = side == .first ? fit.secondPosition(forFirst: position) : fit.firstPosition(forSecond: position)
        let limit = Double(side == .first ? secondLength : firstLength)
        return Landing(position: min(max(raw, 0), limit), isFacing: (0...limit).contains(raw))
    }
}

/// 配置を決めたあとに残るずれ（mm、符号つき）。`start` は上（左）の端、`end` は下（右）の端。
public struct Residual: Equatable, Sendable {
    public var start: Double
    public var middle: Double
    public var end: Double
    public init(start: Double, middle: Double, end: Double) {
        self.start = start; self.middle = middle; self.end = end
    }
    /// 1か所だけ合わせたときは、ずれは場所に比例して変わるので、いちばん大きいのは必ずどちらかの端。
    public var worst: Double { max(abs(start), abs(middle), abs(end)) }
    /// 端から端まで、目で見て分かるずれが無い（約1mm 未満）。
    public var isFlush: Bool { worst < 0.95 }
}

/// 1本の線の、それぞれの画面での位置（辺の始まりからのポイント）。
public struct LinePair: Equatable, Sendable {
    public var first: Int
    public var second: Int
    public init(first: Int, second: Int) { self.first = first; self.second = second }
}
