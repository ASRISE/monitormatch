/// 実寸（mm）の長方形。図を描くために使う。
public struct RectMM: Equatable, Sendable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double
    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x; self.y = y; self.width = width; self.height = height
    }
    public var maxX: Double { x + width }
    public var maxY: Double { y + height }
}

/// 机の上の並びを、実寸の比率で組み立てる。端でも合わせた画面は、座った所から見た大きさにする。
public enum DeskLayout {
    /// `gap` は、境目を見やすくするために空ける幅（mm）。
    /// 線を合わせた境目はその結果を、まだの境目は「真ん中で合っている」という仮定を使う。
    public static func rects(
        _ arrangement: Arrangement, fits: [Seam: EdgeFit], gap: Double
    ) -> [DisplayID: RectMM] {
        guard let main = arrangement.main else { return [:] }
        func size(_ d: Display) -> SizeMM {
            // 実寸が分からない画面は、よくある 1ポイント 0.25mm として描く。
            d.size ?? SizeMM(width: Double(d.frame.width) * 0.25, height: Double(d.frame.height) * 0.25)
        }
        let known = Arrangement(arrangement.displays.map { d in
            var copy = d
            copy.size = size(d)
            return copy
        })
        let seams = known.seams
        let origin = size(main)
        // 主画面を 1 としたときの、見た目の大きさ。
        var looks = [main.id: 1.0]
        var placed = [main.id: RectMM(x: 0, y: 0, width: origin.width, height: origin.height)]
        var order = [main.id]
        var next = 0
        while next < order.count {
            let id = order[next]
            next += 1
            let here = placed[id]!
            for seam in seams where seam.contains(id) {
                let forward = seam.first == id
                let other = forward ? seam.second : seam.first
                guard placed[other] == nil, let d = known[other], let edges = known.edges(of: seam) else { continue }
                let fit = fits[seam] ?? edges.assumedFit, length = Double(edges.secondLength) * edges.secondScale
                // `first` の辺の mm で測った、`second` の辺の長さの割合。
                let look = fit.along(length) / length, mine = looks[id]!, real = size(d)
                looks[other] = forward ? mine * look : mine / look
                let s = SizeMM(width: real.width * looks[other]!, height: real.height * looks[other]!)
                let shift = fit.shift * (forward ? mine : -looks[other]!)
                var rect = RectMM(x: 0, y: 0, width: s.width, height: s.height)
                switch seam.direction {
                case .sideBySide:
                    rect.x = forward ? here.maxX + gap : here.x - gap - s.width
                    rect.y = here.y + shift
                case .stacked:
                    rect.x = here.x + shift
                    rect.y = forward ? here.maxY + gap : here.y - gap - s.height
                }
                placed[other] = rect
                order.append(other)
            }
        }
        // 角だけで触れている画面。図でも、角の先に離して置く。
        for d in known.displays where placed[d.id] == nil {
            let s = size(d), f = d.frame
            guard let next = order.first(where: { id in
                let n = known[id]!.frame
                return (n.maxX == f.x || f.maxX == n.x) && (n.maxY == f.y || f.maxY == n.y)
            }) else { continue }
            let here = placed[next]!, n = known[next]!.frame
            placed[d.id] = RectMM(x: n.maxX == f.x ? here.maxX + gap : here.x - gap - s.width, y: n.maxY == f.y ? here.maxY + gap : here.y - gap - s.height,
                                  width: s.width, height: s.height)
            order.append(d.id)
        }
        // それでも場所が決まらないもの。
        for d in known.displays where placed[d.id] == nil {
            let s = size(d)
            placed[d.id] = RectMM(x: Double(d.frame.x) * 0.25, y: Double(d.frame.y) * 0.25, width: s.width, height: s.height)
            order.append(d.id)
        }
        separate(&placed, order: order, gap: gap)
        return placed
    }

    /// 大きさの違う画面が輪に並ぶと、図の上で重なることがある。後から置いた方を外へずらす。
    private static func separate(_ placed: inout [DisplayID: RectMM], order: [DisplayID], gap: Double) {
        for _ in 0..<8 {
            var clean = true
            for (i, b) in order.enumerated() {
                for a in order[..<i] {
                    let p = placed[a]!, q = placed[b]!
                    let ox = min(p.maxX, q.maxX) - max(p.x, q.x), oy = min(p.maxY, q.maxY) - max(p.y, q.y)
                    guard ox > 0.5, oy > 0.5 else { continue }
                    clean = false
                    if ox < oy {
                        placed[b]!.x += q.x + q.width / 2 >= p.x + p.width / 2 ? ox + gap : -(ox + gap)
                    } else {
                        placed[b]!.y += q.y + q.height / 2 >= p.y + p.height / 2 ? oy + gap : -(oy + gap)
                    }
                }
            }
            if clean { return }
        }
    }
}
