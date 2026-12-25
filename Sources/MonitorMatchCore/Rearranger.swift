/// 画面を1台つかんで、置ける所へ移すときの計算。
///
/// つかむ前の図（`desk`、mm）の上で、いまつかんでいる場所にいちばん近い置き方を選ぶ。
/// 置き方は、どれかの画面の上下左右に付けるか、2台の間に差し込むか。抜いた所が離れるときは、残りを詰める。
/// 返す配置は、重なりが無く、全部が辺どうしでつながっているものだけ。主画面と解像度は変えない。
public struct Rearranger: Sendable {
    typealias Side = Crossing.Side

    /// 置き方の1つ。
    public struct Option: Equatable, Sendable {
        /// 置いた後の配置。
        public var arrangement: Arrangement
        /// つかんだ画面が収まる場所。つかむ前の図の上での位置（mm）。
        public var target: RectMM
        /// 置いた後の図で、つかむ前の図と同じ場所に描く画面。
        var anchor: DisplayID?
        /// もとの場所に戻すだけ。
        public var isUnchanged: Bool { anchor == nil }

        init(arrangement: Arrangement, target: RectMM, anchor: DisplayID?) {
            self.arrangement = arrangement; self.target = target; self.anchor = anchor
        }
        /// つかんだばかりで、まだどこへも動かしていない。
        public init(unchanged r: Rearranger) { self.init(arrangement: r.before, target: r.desk[r.moving]!, anchor: nil) }
    }

    public let before: Arrangement
    public let moving: DisplayID
    /// つかむ前の図。画面を動かしている間も、これを基準にする。
    public let desk: [DisplayID: RectMM]
    private let fits: [Seam: EdgeFit]
    private let gap: Double
    private let snap: Double
    /// つかんだ画面を抜いて、離れた所を詰めた配置。
    private var rest: [Display] = []

    /// `gap` は、図の画面と画面の間に空ける幅（mm）。`snap` は、端や真ん中がこれより近ければそろえる長さ（mm）。元の場所には、この2倍まで吸い付く。
    public init?(_ arrangement: Arrangement, moving: DisplayID, fits: [Seam: EdgeFit], gap: Double, snap: Double = 0) {
        guard arrangement.displays.count > 1, arrangement[moving] != nil else { return nil }
        before = arrangement; self.moving = moving; self.fits = fits; self.gap = gap; self.snap = snap
        desk = DeskLayout.rects(arrangement, fits: fits, gap: gap)
        rest = closed(arrangement.displays.filter { $0.id != moving })
    }

    // MARK: 選ぶ

    /// 図の上で `rect` の場所に持ってきたとき、いちばん近い置き方。
    public func option(at rect: RectMM) -> Option {
        let home = desk[moving]!, start = Option(unchanged: self)
        // ほとんど動かしていなければ、動かさなかったとみなす。
        if Self.distance(rect, home) < max(max(home.width, home.height) * 0.06, snap * 2) { return start }
        let options = places.compactMap { option($0, dragged: rect) }
        return options.min { $0.distance < $1.distance }?.option ?? start
    }

    /// 辺でつながっていない画面があるとき、どれをどこへ動かせばつながるか。いちばん少し動かすだけで済むもの。全部つながっていれば nil。
    public static func joining(_ arrangement: Arrangement, fits: [Seam: EdgeFit], gap: Double) -> (moving: DisplayID, option: Option)? {
        guard !arrangement.isConnected, let main = arrangement.main else { return nil }
        let near = arrangement.reachable(from: main.id, without: nil)
        let found = arrangement.displays.filter { !near.contains($0.id) }.compactMap { d -> (moving: DisplayID, option: Option, distance: Double)? in
            guard let r = Rearranger(arrangement, moving: d.id, fits: fits, gap: gap) else { return nil }
            return r.joined.map { (d.id, $0.option, $0.distance) }
        }
        return found.min { $0.distance < $1.distance }.map { ($0.moving, $0.option) }
    }

    /// 通れる所が見て分かるように、短い方の辺の半分が接する所まで寄せる。
    private var joined: (option: Option, distance: Double)? {
        let home = desk[moving]!
        return places.filter { $0.pushed.isEmpty }.compactMap { place -> (option: Option, distance: Double)? in
            let next = desk[place.next]!, direction = place.side.direction, half = min(home.length(direction), next.length(direction)) / 2
            var rect = home
            rect.setStart(direction, min(max(home.start(direction), next.start(direction) - home.length(direction) + half), next.end(direction) - half))
            return option(place, dragged: rect).map { ($0.option, Self.distance(home, $0.option.target)) }
        }.min { $0.distance < $1.distance }
    }

    public enum Arrow: Sendable, CaseIterable { case left, right, up, down }

    /// 矢印キーを押したときの、次の置き方。`now` は、いま選んでいる置き方。その向きに置ける所が無ければ nil。
    public func option(_ arrow: Arrow, from now: Option?) -> Option? {
        let here = now?.target ?? desk[moving]!, size = desk[moving]!
        let ahead = (x: arrow == .left ? -1.0 : arrow == .right ? 1 : 0, y: arrow == .up ? -1.0 : arrow == .down ? 1 : 0)
        let start = Option(unchanged: self), links = Set(before.seams)
        let found = [start] + places.compactMap { place -> Option? in
            // となりと真ん中をそろえて置く。並び方が元と同じになるなら、元の場所に戻す。
            let next = desk[place.next]!, centered = RectMM(x: next.midX - size.width / 2, y: next.midY - size.height / 2, width: size.width, height: size.height)
            return option(place, dragged: centered).flatMap { Set($0.option.arrangement.seams) == links ? nil : $0.option }
        }
        let ranked = found.compactMap { option -> (option: Option, isStraight: Bool, far: Double)? in
            let dx = option.target.midX - here.midX, dy = option.target.midY - here.midY
            let along = dx * ahead.x + dy * ahead.y, across = abs(dx * ahead.y) + abs(dy * ahead.x)
            guard along > min(size.width, size.height) * 0.1, option.arrangement.origins != (now?.arrangement ?? before).origins else { return nil }
            let isStraight = across <= along * 0.2
            return (option, isStraight, isStraight ? along : along + across)
        }
        return ranked.min { ($0.isStraight ? 0 : 1, $0.far) < ($1.isStraight ? 0 : 1, $1.far) }?.option
    }

    /// 置いた後の図。つかむ前の図と、続けて見られる位置にそろえてある。
    public func picture(_ option: Option) -> [DisplayID: RectMM] {
        guard let anchor = option.anchor else { return desk }
        let after = DeskLayout.rects(option.arrangement, fits: change(option).keptFits, gap: gap)
        let dx = desk[anchor]!.x - after[anchor]!.x, dy = desk[anchor]!.y - after[anchor]!.y
        return after.mapValues { RectMM(x: $0.x + dx, y: $0.y + dy, width: $0.width, height: $0.height) }
    }

    /// 図の画面の、4つの辺の1つ。
    public struct Edge: Hashable, Sendable {
        public var display: DisplayID
        /// `sideBySide` なら左右の辺、`stacked` なら上下の辺。
        public var direction: SeamDirection
        /// 右か下の辺。
        public var isEnd: Bool
    }

    /// つかんだ画面を付けられる辺。
    public var openEdges: [Edge] {
        let size = desk[moving]!
        return places.filter { place in
            let next = desk[place.next]!
            return option(place, dragged: RectMM(x: next.midX - size.width / 2, y: next.midY - size.height / 2, width: size.width, height: size.height)) != nil
        }.map { Edge(display: $0.next, direction: $0.side.direction, isEnd: $0.side.isForward) }
    }

    // MARK: 並べ替えた後

    /// 並べ替えで、境目がどう変わるか。
    public struct Change: Equatable, Sendable {
        /// 相手は同じままで、段差が変わった境目。前に測った値は、もう合わない。
        public var outdated: [Seam]
        /// 残った、または前に合わせたことのある境目の値。
        public var keptFits: [Seam: EdgeFit]
        /// 続けて線を合わせる境目。
        public var toAlign: [Seam]
    }

    public func change(_ option: Option) -> Change { Self.change(from: before, to: option.arrangement, fits: fits) }

    public static func change(from before: Arrangement, to after: Arrangement, fits: [Seam: EdgeFit]) -> Change {
        let old = Set(before.seams)
        let outdated = after.seams.filter { old.contains($0) && before.offset(of: $0) != after.offset(of: $0) }
        let kept = fits.filter { !outdated.contains($0.key) }
        let steps = MovePlanner.steps(after).filter { kept[$0] == nil && (!old.contains($0) || outdated.contains($0)) }
        return Change(outdated: outdated, keptFits: kept, toAlign: steps)
    }

    // MARK: 置き方

    private struct Place {
        /// となりになる画面と、その画面のどちら側か。
        var next: DisplayID
        var side: Side
        /// 差し込むとき、先へずらす画面。先頭が、つかんだ画面のもう片方のとなり。
        var pushed: [DisplayID] = []
    }

    private var places: [Place] {
        let a = Arrangement(rest)
        var found = rest.flatMap { d in Side.allCases.map { Place(next: d.id, side: $0) } }
        for seam in a.seams where !a.isSliver(seam) {
            let far = a.reachable(from: seam.second, cutting: seam)
            // 輪になっていると、そこだけを広げることはできない。
            guard !far.contains(seam.first) else { continue }
            found.append(Place(next: seam.first, side: seam.direction == .sideBySide ? .right : .bottom,
                               pushed: [seam.second] + far.subtracting([seam.second]).sorted()))
        }
        return found
    }

    /// `dragged` の場所から、その置き方までの近さも返す。置けなければ nil。
    private func option(_ place: Place, dragged: RectMM) -> (option: Option, distance: Double)? {
        let next = desk[place.next]!, direction = place.side.direction
        var target = dragged
        target.setStart(direction, magnet(dragged, next, direction))
        let near = rest.filter { !place.pushed.contains($0.id) }
        guard let put = attach([before[moving]!], by: moving, to: place.next, place.side, of: near, shift: target.start(direction) - next.start(direction)) else { return nil }
        var all = near + put.group, short = put.shortage
        target.setStart(direction, target.start(direction) + put.slid)

        // 境目をまたぐ向きの場所。差し込むときは、2台の真ん中。
        let length = dragged.length(place.side.across)
        var edge = place.side.isForward ? next.end(place.side.across) + gap : next.start(place.side.across) - gap - length
        if let m = place.pushed.first {
            let pushed = rest.filter { place.pushed.contains($0.id) }
            guard let moved = attach(pushed, by: m, to: moving, place.side, of: all, shift: desk[m]!.start(direction) - target.start(direction)) else { return nil }
            all += moved.group
            short = max(short, moved.shortage)
            edge = (next.end(place.side.across) + desk[m]!.start(place.side.across) - length) / 2
        }
        target.setStart(place.side.across, edge)

        let order = before.displays.compactMap { d in all.first { $0.id == d.id } }
        let after = Arrangement(order).anchoredAtMain
        guard order.count == before.displays.count, !after.hasOverlap, after.isConnected else { return nil }
        return (Option(arrangement: after, target: target, anchor: after.origins == before.origins ? nil : place.next), Self.distance(dragged, target) + short)
    }

    /// 上の端・下の端・真ん中がほとんどそろっていたら、そろえる。
    private func magnet(_ d: RectMM, _ next: RectMM, _ direction: SeamDirection) -> Double {
        let free = next.length(direction) - d.length(direction), at = d.start(direction) - next.start(direction)
        let near = [0, free, free / 2].min { abs($0 - at) < abs($1 - at) }!
        return next.start(direction) + (abs(near - at) < max(d.length(direction) * 0.05, snap) ? near : at)
    }

    // MARK: 付ける

    /// `group` をひとかたまりのまま動かして、`g` を `n` の `side` に付ける。`shift` は、机の上での `n` から見た `g` の始まり（mm）。
    /// ほかの画面とぶつかるときは、ぶつからない所までずらす。`slid` はその量、`shortage` は、半分より短くしか接しない分（mm）。
    private func attach(_ group: [Display], by g: DisplayID, to n: DisplayID, _ side: Side, of base: [Display], shift: Double)
        -> (group: [Display], slid: Double, shortage: Double)? {
        let direction = side.direction, across = side.across
        let a = base.first { $0.id == n }!.frame, b = group.first { $0.id == g }!.frame
        let into = side.isForward ? a.start(across) + a.length(across) - b.start(across) : a.start(across) - b.start(across) - b.length(across)
        let wanted = a.start(direction) + offset(of: g, from: n, side, shift) - b.start(direction)

        // 短い方の辺の 1/10 より長く接する範囲。
        let short = min(a.length(direction), b.length(direction)), keep = short / 10 + 1
        let low = a.start(direction) - b.start(direction) - b.length(direction) + keep
        let high = a.start(direction) + a.length(direction) - keep - b.start(direction)
        // ほかの画面と重なる範囲。両端は、ちょうど接する所。
        var taken: [(from: Int, to: Int)] = []
        for h in group.map(\.frame) {
            for r in base.map(\.frame) where h.start(across) + into < r.start(across) + r.length(across) && r.start(across) < h.start(across) + into + h.length(across) {
                taken.append((r.start(direction) - h.start(direction) - h.length(direction), r.start(direction) + r.length(direction) - h.start(direction)))
            }
        }
        func isFree(_ v: Int) -> Bool { (low...max(low, high)).contains(v) && !taken.contains { $0.from < v && v < $0.to } }
        let touching = taken.flatMap { [$0.from, $0.to] }.filter(isFree)
        func nearest(_ all: [Int]) -> Int? { all.min { abs($0 - wanted) < abs($1 - wanted) } }
        // もう少しで別の画面にも接するなら、接する所まで寄せる。
        var best = nearest(touching).flatMap { abs($0 - wanted) <= b.length(direction) / 12 ? $0 : nil }
        best = best ?? nearest(([min(max(wanted, low), high)] + touching + [low, high]).filter(isFree))
        guard let best else { return nil }

        let moved = group.map { d in
            var copy = d
            copy.frame = side.isSideways ? d.frame.moved(dx: into, dy: best) : d.frame.moved(dx: best, dy: into)
            return copy
        }
        let put = moved.first { $0.id == g }!.frame, touch = Arrangement.overlap(a, put, direction)
        return (moved, slid(g, from: n, side, shift, offset: put.start(direction) - a.start(direction)), max(0, Double(short / 2 - touch)) * min(scale(g, direction), scale(n, direction)))
    }

    /// `n` の始まりから見た、`g` の始まり（ポイント）。初めて接する2台でも、前に合わせたことがあれば、その値を使う。
    private func offset(of g: DisplayID, from n: DisplayID, _ side: Side, _ shift: Double) -> Int {
        let direction = side.direction, seam = side.isForward ? Seam(first: n, second: g, direction: direction) : Seam(first: g, second: n, direction: direction)
        let known = before.seams.contains(seam) ? nil : fits[seam]
        let fit = known ?? EdgeFit(firstScale: scale(seam.first, direction), secondScale: scale(seam.second, direction), shift: side.isForward ? shift : -shift)
        let best = fit.bestOffset(firstLength: before[seam.first]!.frame.length(direction), secondLength: before[seam.second]!.frame.length(direction))
        return side.isForward ? best : -best
    }

    /// 頼んだ場所（`shift`）から、実際にはどれだけずれて付くか（mm）。覚えた値を使ったときは、ずれとみなさない。
    private func slid(_ g: DisplayID, from n: DisplayID, _ side: Side, _ shift: Double, offset: Int) -> Double {
        let direction = side.direction, seam = side.isForward ? Seam(first: n, second: g, direction: direction) : Seam(first: g, second: n, direction: direction)
        guard before.seams.contains(seam) || fits[seam] == nil else { return 0 }
        let edges = EdgePair(firstLength: before[seam.first]!.frame.length(direction), secondLength: before[seam.second]!.frame.length(direction),
                             firstScale: scale(seam.first, direction), secondScale: scale(seam.second, direction), offset: side.isForward ? offset : -offset)
        return edges.assumedFit.shift * (side.isForward ? 1 : -1) - shift
    }

    /// 1ポイントの mm。大きさの分からない画面は、図と同じ見込みを使う。
    private func scale(_ id: DisplayID, _ direction: SeamDirection) -> Double {
        desk[id]!.length(direction) / Double(before[id]!.frame.length(direction))
    }

    // MARK: 詰める

    /// 離れたかたまりを、机の上でいちばん少なく動かして付ける。空いた所をまっすぐ詰めるのを、斜めに動かすより先に選ぶ。
    private func closed(_ displays: [Display]) -> [Display] {
        let a = Arrangement(displays)
        var left = displays.map(\.id), groups: [[Display]] = []
        while let first = left.first {
            let ids = a.reachable(from: first, without: nil)
            groups.append(displays.filter { ids.contains($0.id) })
            left.removeAll(where: ids.contains)
        }
        guard groups.count > 1 else { return displays }
        // 主画面のあるかたまりを動かさない。主画面をつかんでいるときは、いちばん多いかたまり。
        let still = groups.firstIndex { $0.contains(where: \.isMain) } ?? groups.indices.max { (groups[$0].count, -$0) < (groups[$1].count, -$1) }!
        var base = groups.remove(at: still), now = desk
        while !groups.isEmpty {
            var best: (index: Int, group: [Display], by: (x: Double, y: Double), distance: Double)?
            for (i, group) in groups.enumerated() {
                for n in base { for g in group { for side in Side.allCases {
                    let p = now[n.id]!, q = now[g.id]!, direction = side.direction
                    guard let put = attach(group, by: g.id, to: n.id, side, of: base, shift: q.start(direction) - p.start(direction)) else { continue }
                    let into = side.isForward ? p.end(side.across) + gap - q.start(side.across) : p.start(side.across) - gap - q.end(side.across)
                    let by = side.isSideways ? (x: into, y: put.slid) : (x: put.slid, y: into)
                    let distance = (by.x * by.x + by.y * by.y).squareRoot() + (abs(put.slid) + put.shortage) * 3
                    if distance < best?.distance ?? .infinity { best = (i, put.group, by, distance) }
                } } }
            }
            // 付けられる所は必ずある（いちばん外の画面の外側は、いつも空いている）。
            guard let best else { break }
            for d in best.group { now[d.id]!.x += best.by.x; now[d.id]!.y += best.by.y }
            base += best.group
            groups.remove(at: best.index)
        }
        return base
    }

    private static func distance(_ a: RectMM, _ b: RectMM) -> Double {
        let x = a.midX - b.midX, y = a.midY - b.midY
        return (x * x + y * y).squareRoot()
    }
}

extension Crossing.Side: CaseIterable {
    static let allCases: [Crossing.Side] = [.left, .right, .top, .bottom]
    /// この側で接する2台の並び方と、境目をまたぐ向き。
    var direction: SeamDirection { isSideways ? .sideBySide : .stacked }
    var across: SeamDirection { isSideways ? .stacked : .sideBySide }
    /// 右か下。
    var isForward: Bool { self == .right || self == .bottom }
}

extension RectMM {
    public var midX: Double { x + width / 2 }
    public var midY: Double { y + height / 2 }
    /// 境目に沿った向きの始まり・終わり・長さ。`GridRect` と同じ数え方。
    func start(_ direction: SeamDirection) -> Double { direction == .sideBySide ? y : x }
    func length(_ direction: SeamDirection) -> Double { direction == .sideBySide ? height : width }
    func end(_ direction: SeamDirection) -> Double { start(direction) + length(direction) }
    mutating func setStart(_ direction: SeamDirection, _ value: Double) {
        if direction == .sideBySide { y = value } else { x = value }
    }
}

extension Arrangement {
    /// 境目の段差（ポイント）。
    func offset(of seam: Seam) -> Int? {
        guard let a = self[seam.first], let b = self[seam.second] else { return nil }
        return b.frame.start(seam.direction) - a.frame.start(seam.direction)
    }

    /// `cutting` の境目を切ったとき、`from` からたどって行ける画面。
    func reachable(from: DisplayID, cutting: Seam) -> Set<DisplayID> {
        let links = seams.filter { $0 != cutting && !isSliver($0) }
        var seen: Set<DisplayID> = [from], queue = [from]
        while let id = queue.popLast() {
            for link in links where link.contains(id) {
                let next = link.first == id ? link.second : link.first
                if seen.insert(next).inserted { queue.append(next) }
            }
        }
        return seen
    }
}
