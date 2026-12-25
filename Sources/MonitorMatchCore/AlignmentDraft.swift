/// 線を合わせている途中の状態。
public struct AlignmentDraft: Equatable, Sendable {
    public let seam: Seam
    public let edges: EdgePair
    public private(set) var line: LinePair
    /// 前に合わせた結果。線を動かすまでは、これをそのまま返す。
    private var known: EdgeFit?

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
    }

    /// 並びの中の境目から。`second` が下にあるときだけ、その上の辺の切り欠きをよける。
    public init?(_ arrangement: Arrangement, seam: Seam, known: EdgeFit? = nil) {
        guard let edges = arrangement.edges(of: seam) else { return nil }
        self.init(seam: seam, edges: edges, known: known, notch: seam.direction == .stacked ? arrangement[seam.second]?.notch : nil)
    }

    private init(seam: Seam, edges: EdgePair, known: EdgeFit?) {
        self.seam = seam
        self.edges = edges
        if let known, known.firstScale == edges.firstScale, known.secondScale == edges.secondScale {
            let low = max(0, known.firstPosition(forSecond: 0)), high = min(Double(edges.firstLength), known.firstPosition(forSecond: Double(edges.secondLength)))
            if low < high {
                let middle = ((low + high) / 2).rounded()
                line = LinePair(first: Int(middle), second: min(max(Int(known.secondPosition(forFirst: middle).rounded()), 0), edges.secondLength))
                self.known = known
                return
            }
        }
        let c = edges.contact
        let middle = Int(((c.start + c.end) / 2).rounded())
        line = LinePair(first: middle, second: middle - edges.offset)
    }

    public func position(_ side: EdgeMap.Side) -> Int { side == .first ? line.first : line.second }

    /// 線から見て、両方の画面がある範囲（mm）。いまの2本の線が同じ高さだとしたときのもの。
    public var shared: ClosedRange<Double> {
        let a = Double(line.first) * edges.firstScale, b = Double(line.second) * edges.secondScale
        return -min(a, b)...min(Double(edges.firstLength) * edges.firstScale - a, Double(edges.secondLength) * edges.secondScale - b)
    }

    /// どちらの線も動かせる。画面の端で止まり、もう片方の線は動かない。
    public mutating func slide(_ side: EdgeMap.Side, by delta: Int) {
        if delta != 0 { known = nil }
        switch side {
        case .first: line.first = min(max(line.first + delta, 0), edges.firstLength)
        case .second: line.second = min(max(line.second + delta, 0), edges.secondLength)
        }
    }

    /// いまの2本の位置が、机の上で同じ高さだとしたときの結果。
    public var fit: EdgeFit {
        known ?? EdgeFit(first: Double(line.first), second: Double(line.second), firstScale: edges.firstScale, secondScale: edges.secondScale)
    }
}
