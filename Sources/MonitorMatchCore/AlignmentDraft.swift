/// 線を合わせている途中の状態。真ん中の線と、必要なら、その両側の端の線を合わせる。
public struct AlignmentDraft: Equatable, Sendable {
    public let seam: Seam
    public let edges: EdgePair
    public private(set) var line: LinePair
    /// 前に合わせた結果。線を動かすまでは、これをそのまま返す。
    private var known: EdgeFit?
    /// 線の所から測った、見た目の比と曲がり。意味は `EdgeFit` の `ratio` と `bend` と同じ。
    private var ratio = 1.0, bend = 0.0
    /// `first` の側の、短い線の間隔（mm）。端の線を動かすと、線のその側だけ、または両側が伸び縮みする。
    private var spacing: [End: Double]
    /// 端の線の番号。
    private var ends: [End: Int] = [:]
    /// 自分で動かした端。もう片方を動かしても、こちらは動かない。
    private var touched: Set<End> = []

    /// 線の両側の端。`low` は上（左）、`high` は下（右）。
    public enum End: CaseIterable, Sendable {
        case low, high
        var other: End { self == .low ? .high : .low }
    }

    /// 線は、いまの配置で同じ高さになる所に出す。前に合わせたことがあれば、そのとき同じ高さだった所に出す。
    /// `notch` は、`second` の辺のうち、カメラの切り欠きで見えない範囲。線がそこに来るときは、同じ関係のまま横へよける。
    public init(seam: Seam, edges: EdgePair, known: EdgeFit? = nil, notch: ClosedRange<Int>? = nil) {
        self.init(seam: seam, edges: edges, known: known)
        guard let notch else { return }
        // 線の太さと、線のまわりを見る余裕。
        let fit = self.fit, room = Int((10 / edges.secondScale).rounded(.up)), hidden = (notch.lowerBound - room)...(notch.upperBound + room)
        guard hidden.contains(line.second) else { return }
        let from = max(0, fit.secondPosition(forFirst: 0)) + Double(room), to = min(Double(edges.secondLength), fit.secondPosition(forFirst: Double(edges.firstLength))) - Double(room)
        let now = line.second, open = [hidden.upperBound, hidden.lowerBound].filter { from <= Double($0) && Double($0) <= to }
        guard let next = open.min(by: { abs($0 - now) < abs($1 - now) }) else { return }
        line = LinePair(first: Int(fit.firstPosition(forSecond: Double(next)).rounded()), second: next)
        self.known = fit
        takeShape(of: fit)
        chooseEnds()
    }

    /// 並びの中の境目から。`second` が下にあるときだけ、その上の辺の切り欠きをよける。
    public init?(_ arrangement: Arrangement, seam: Seam, known: EdgeFit? = nil) {
        guard let edges = arrangement.edges(of: seam) else { return nil }
        self.init(seam: seam, edges: edges, known: known, notch: seam.direction == .stacked ? arrangement[seam.second]?.notch : nil)
    }

    private init(seam: Seam, edges: EdgePair, known: EdgeFit?) {
        self.seam = seam
        self.edges = edges
        let every = Self.every(edges)
        spacing = [.low: every, .high: every]
        if let known, known.firstScale == edges.firstScale, known.secondScale == edges.secondScale {
            let low = max(0, known.firstPosition(forSecond: 0)), high = min(Double(edges.firstLength), known.firstPosition(forSecond: Double(edges.secondLength)))
            if low < high {
                let middle = ((low + high) / 2).rounded()
                line = LinePair(first: Int(middle), second: min(max(Int(known.secondPosition(forFirst: middle).rounded()), 0), edges.secondLength))
                self.known = known
                takeShape(of: known)
                chooseEnds()
                return
            }
        }
        let c = edges.contact
        let middle = Int(((c.start + c.end) / 2).rounded())
        line = LinePair(first: middle, second: middle - edges.offset)
        chooseEnds()
    }

    public func position(_ side: EdgeMap.Side) -> Int { side == .first ? line.first : line.second }

    /// どちらの線も動かせる。画面の端で止まり、もう片方の線は動かない。
    public mutating func slide(_ side: EdgeMap.Side, by delta: Int) {
        guard delta != 0 else { return }
        known = nil
        switch side {
        case .first: line.first = min(max(line.first + delta, 0), edges.firstLength)
        case .second: line.second = min(max(line.second + delta, 0), edges.secondLength)
        }
        // 端で合わせた曲がりは、線を大きく動かすと、画面の端でありえない形になる。そのときは、線の所の比だけを残す。
        if isStretched, !isSane {
            bend = 0
            ratio = min(max(ratio, Self.ratios.lowerBound), Self.ratios.upperBound)
            touched = []
        }
    }

    /// いまの2本の位置が、同じ高さに見えるとしたときの結果。
    public var fit: EdgeFit {
        if let known { return known }
        var fit = EdgeFit(first: Double(line.first), second: Double(line.second), firstScale: edges.firstScale, secondScale: edges.secondScale)
        guard isStretched else { return fit }
        // 線の所から測った形を、`second` の辺の始まりから測った形に直す。
        let y = Double(line.second) * edges.secondScale, back = -y / (ratio + bend * y), k = 1 + bend * back
        fit.shift = Double(line.first) * edges.firstScale + back
        fit.ratio = ratio / (k * k)
        fit.bend = bend / k
        return fit
    }

    /// 見た目の大きさの比も合わせてある。
    public var isStretched: Bool { ratio != 1 || bend != 0 }

    private mutating func takeShape(of fit: EdgeFit) {
        let k = 1 + fit.bend * (Double(line.first) * edges.firstScale - fit.shift)
        ratio = fit.ratio / (k * k)
        bend = fit.bend / k
        // 両端で合わせた結果なら、片方を直すときに、もう片方を動かさない。
        touched = bend == 0 ? [] : [.low, .high]
    }

    // MARK: 短い線

    /// 短い線の間隔（mm）。接している所が短いと、40mm ごとでは1本も入らないことがあるので、半分にする。
    /// それより細かくすると、1本ずれてつながっても気付けない。
    private static func every(_ edges: EdgePair) -> Double {
        let c = edges.contact
        return (c.end - c.start) * min(edges.firstScale, edges.secondScale) < 160 ? 20 : 40
    }

    /// 線からの長さ（mm）。`first` の `x` と同じ高さに見える、`second` の側の長さ。
    private func facing(_ x: Double) -> Double { ratio * x / (1 + bend * x) }

    /// `index` 番目の短い線の、線からの長さ（mm）。
    private func tick(_ index: Int) -> (first: Double, second: Double) {
        let x = Double(index) * spacing[index < 0 ? .low : .high]!
        return (x, facing(x))
    }

    private func room(_ side: EdgeMap.Side) -> ClosedRange<Double> {
        let at = Double(position(side)), scale = side == .first ? edges.firstScale : edges.secondScale, length = Double(side == .first ? edges.firstLength : edges.secondLength)
        return -at * scale...(length - at) * scale
    }

    /// 両方の画面の、端から `margin`（mm）より内側にある短い線の番号。
    private func indexes(margin: Double) -> [Int] {
        let a = room(.first), b = room(.second), least = min(spacing[.low]!, spacing[.high]!), count = Int((a.upperBound - a.lowerBound) / least) + 1
        return (-count...count).filter { i in
            guard i != 0, 1 + bend * Double(i) * spacing[i < 0 ? .low : .high]! > EdgeFit.least else { return false }
            let t = tick(i)
            return t.first >= a.lowerBound + margin && t.first <= a.upperBound - margin && t.second >= b.lowerBound + margin && t.second <= b.upperBound - margin
        }
    }

    /// `side` の画面に出す短い線。線からの長さ（mm）。両方の画面がある所にだけ出す。
    public func ticks(_ side: EdgeMap.Side) -> [Double] {
        // 画面の端ぎりぎりの線は、端に隠れて片方だけに見えることがあるので出さない。
        indexes(margin: 1).map { side == .first ? tick($0).first : tick($0).second }
    }

    // MARK: 端の線

    /// これより線に近い所では、わずかな合わせ間違いが、離れた所で大きなずれになる。
    private static let nearest = 40.0

    /// 動かせる端の線。線からの長さ（mm）。接している所が短くて、離れた所を取れなければ無い。
    public func end(_ end: End, _ side: EdgeMap.Side) -> Double? { ends[end].map { side == .first ? tick($0).first : tick($0).second } }

    /// いちばん端の短い線を、動かせる線に選ぶ。もう動かした端は、画面の中にある限り選び直さない。
    public mutating func chooseEnds() {
        let inside = indexes(margin: 6)
        for end in End.allCases {
            if let now = ends[end], touched.contains(end), inside.contains(now) { continue }
            ends[end] = (end == .low ? inside.first { $0 < 0 } : inside.last { $0 > 0 }).flatMap { i in
                min(abs(tick(i).first), abs(tick(i).second)) >= Self.nearest * 0.9 ? i : nil
            }
        }
    }

    /// 端の線を動かす。真ん中の線は動かない。
    /// 初めに片方だけを動かしたときは、全体が同じ割合で伸び縮みする。もう片方も動かすと、初めの方は止まったまま、間がつながる。
    public mutating func slide(_ end: End, on side: EdgeMap.Side, by delta: Int) {
        guard delta != 0, ends[end] != nil else { return }
        known = nil
        touched.insert(end)
        // ありえない比になる手前で止める。
        var step = delta
        while step != 0 {
            if let next = moved(end, side, Double(step)) { return self = next }
            step /= 2
        }
    }

    private func moved(_ end: End, _ side: EdgeMap.Side, _ delta: Double) -> AlignmentDraft? {
        guard let index = ends[end] else { return nil }
        var next = self, (x, y) = tick(index)
        if side == .first { x += delta * edges.firstScale } else { y += delta * edges.secondScale }
        let sign = end == .low ? -1.0 : 1.0
        guard x * sign > 10, y * sign > 10, room(.first).contains(x), room(.second).contains(y) else { return nil }
        next.spacing[end] = x / Double(index)
        if touched.contains(end.other), let still = ends[end.other] {
            // 3点（端・線・反対の端）を通る形。1/比 は、線からの長さに比例して変わる。
            let (u, v) = tick(still), a = x / y, b = u / v, slope = (a - b) / (x - u), base = a - slope * x
            next.ratio = 1 / base
            next.bend = slope / base
        } else {
            next.spacing[end.other] = x / Double(index)
            next.ratio = y / x
            next.bend = 0
        }
        return next.isSane ? next : nil
    }

    /// 見た目の比として、ありえる範囲。距離 500〜800mm、奥行きの差 250mm、角度 30度までの置き方では、0.58〜1.72 に入る。
    static let ratios = 0.4...2.5

    /// どちらの辺の端から端まで、行った先が1か所に決まり、逆戻りしない。
    private var isSane: Bool {
        guard ratio.isFinite, bend.isFinite, Self.ratios.contains(ratio) else { return false }
        for end in End.allCases { if let i = ends[end], !Self.ratios.contains(tick(i).second / tick(i).first) { return false } }
        let least = EdgeFit.least * 1.25, fit = self.fit, first = Double(edges.firstLength) * edges.firstScale, second = Double(edges.secondLength) * edges.secondScale
        return 1 + bend * Double(line.second) * edges.secondScale / ratio > least
            && [0, first].allSatisfy { 1 + fit.bend * ($0 - fit.shift) > least } && 1 - fit.bend * second / fit.ratio > least
    }
}
