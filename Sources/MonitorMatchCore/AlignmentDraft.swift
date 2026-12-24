/// 線を合わせている途中の状態。
public struct AlignmentDraft: Equatable, Sendable {
    public let seam: Seam
    public let edges: EdgePair
    public private(set) var line: LinePair
    /// 前に合わせた結果。線を動かすまでは、これをそのまま返す。
    private var known: EdgeFit?

    /// 線は、いまの配置で同じ高さになる所に出す。前に合わせたことがあれば、そのとき同じ高さだった所に出す。
    public init(seam: Seam, edges: EdgePair, known: EdgeFit? = nil) {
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
