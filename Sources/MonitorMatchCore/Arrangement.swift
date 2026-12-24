/// 接している2台の境目。`first` が左（または上）、`second` が右（または下）。
public struct Seam: Hashable, Codable, Sendable {
    public let first: DisplayID
    public let second: DisplayID
    public let direction: SeamDirection
    public init(first: DisplayID, second: DisplayID, direction: SeamDirection) {
        self.first = first; self.second = second; self.direction = direction
    }

    public func contains(_ id: DisplayID) -> Bool { first == id || second == id }
}

public struct Arrangement: Equatable, Sendable {
    public var displays: [Display]
    public init(_ displays: [Display]) { self.displays = displays }

    public subscript(id: DisplayID) -> Display? { displays.first { $0.id == id } }
    public var main: Display? { displays.first { $0.isMain } ?? displays.first }

    // MARK: 境目

    /// 接している組を、左から右・上から下の順で返す。角だけで触れている組は含めない。
    public var seams: [Seam] {
        var found: [Seam] = []
        for a in displays {
            for b in displays where a.id != b.id {
                if a.frame.maxX == b.frame.x, Self.overlap(a.frame, b.frame, .sideBySide) > 0 {
                    found.append(Seam(first: a.id, second: b.id, direction: .sideBySide))
                }
                if a.frame.maxY == b.frame.y, Self.overlap(a.frame, b.frame, .stacked) > 0 {
                    found.append(Seam(first: a.id, second: b.id, direction: .stacked))
                }
            }
        }
        return found.sorted { l, r in
            let a = self[l.first]!.frame, b = self[r.first]!.frame
            if a.x != b.x { return a.x < b.x }
            if a.y != b.y { return a.y < b.y }
            let c = self[l.second]!.frame, d = self[r.second]!.frame
            return (c.x, c.y) < (d.x, d.y)
        }
    }

    /// 境目に沿って重なっている長さ（ポイント）。離れていれば負。
    static func overlap(_ a: GridRect, _ b: GridRect, _ direction: SeamDirection) -> Int {
        min(a.start(direction) + a.length(direction), b.start(direction) + b.length(direction))
            - max(a.start(direction), b.start(direction))
    }

    /// 角のあたりでわずかに触れているだけの境目（短い方の辺の 1/10 以下）。
    /// 田の字の並びで1か所を合わせると、斜めの2台の間にできる。
    func isSliver(_ seam: Seam) -> Bool {
        guard let a = self[seam.first]?.frame, let b = self[seam.second]?.frame else { return false }
        return Self.overlap(a, b, seam.direction) * 10 <= min(a.length(seam.direction), b.length(seam.direction))
    }

    /// 境目の2つの辺。実寸が片方でも分からなければ nil。
    public func edges(of seam: Seam) -> EdgePair? {
        guard let a = self[seam.first], let b = self[seam.second],
              let sa = a.scale(seam.direction), let sb = b.scale(seam.direction) else { return nil }
        return EdgePair(
            firstLength: a.frame.length(seam.direction),
            secondLength: b.frame.length(seam.direction),
            firstScale: sa,
            secondScale: sb,
            offset: b.frame.start(seam.direction) - a.frame.start(seam.direction)
        )
    }

    // MARK: 正しい配置か

    public var hasOverlap: Bool {
        for (i, a) in displays.enumerated() {
            for b in displays[(i + 1)...] where a.frame.overlaps(b.frame) { return true }
        }
        return false
    }

    /// 全部の画面が、辺どうしでつながっているか。
    public var isConnected: Bool {
        guard let start = displays.first else { return true }
        return reachable(from: start.id, without: nil).count == displays.count
    }

    /// `without` を通らずに、`from` から境目をたどって行ける画面。
    /// `solidOnly` なら、わずかに触れているだけの境目はたどらない。
    func reachable(from: DisplayID, without: DisplayID?, using allowed: SeamDirection? = nil, solidOnly: Bool = false) -> Set<DisplayID> {
        let links = seams.filter { (allowed == nil || $0.direction == allowed) && !(solidOnly && isSliver($0)) }
        var seen: Set<DisplayID> = [from]
        var queue = [from]
        while let id = queue.popLast() {
            for link in links where link.contains(id) {
                let next = link.first == id ? link.second : link.first
                if next != without, seen.insert(next).inserted { queue.append(next) }
            }
        }
        return seen
    }

    // MARK: 動かす

    public func moving(_ ids: Set<DisplayID>, by delta: Int, along direction: SeamDirection) -> Arrangement {
        var copy = self
        for i in copy.displays.indices where ids.contains(copy.displays[i].id) {
            copy.displays[i].frame = direction == .sideBySide
                ? copy.displays[i].frame.moved(dx: 0, dy: delta)
                : copy.displays[i].frame.moved(dx: delta, dy: 0)
        }
        return copy
    }

    /// 主画面が (0, 0) に来るように全体をずらす。Mac は (0, 0) の画面を主画面として扱うため。
    public var anchoredAtMain: Arrangement {
        guard let main else { return self }
        var copy = self
        for i in copy.displays.indices {
            copy.displays[i].frame = copy.displays[i].frame.moved(dx: -main.frame.x, dy: -main.frame.y)
        }
        return copy
    }

    public var origins: [DisplayID: GridPoint] {
        Dictionary(uniqueKeysWithValues: displays.map { ($0.id, $0.frame.origin) })
    }

    // MARK: 名前

    /// 同じ名前の画面が並んでいるときに、見分けるための印。
    public enum NameMark: Equatable, Sendable { case left, right, top, bottom, number(Int) }

    public var nameMarks: [DisplayID: NameMark] {
        var marks: [DisplayID: NameMark] = [:]
        for group in Dictionary(grouping: displays, by: \.name).values where group.count > 1 {
            let sorted = group.sorted { ($0.frame.x, $0.frame.y) < ($1.frame.x, $1.frame.y) }
            if sorted.count == 2 {
                let sideways = sorted[0].frame.maxX <= sorted[1].frame.x
                let topFirst = sorted.sorted { $0.frame.y < $1.frame.y }
                marks[sideways ? sorted[0].id : topFirst[0].id] = sideways ? .left : .top
                marks[sideways ? sorted[1].id : topFirst[1].id] = sideways ? .right : .bottom
            } else {
                for (i, d) in sorted.enumerated() { marks[d.id] = .number(i + 1) }
            }
        }
        return marks
    }
}
