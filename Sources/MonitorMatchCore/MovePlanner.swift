/// 境目を合わせるための、新しい配置の案。
public struct MovePlan: Equatable, Sendable {
    public var before: Arrangement
    public var after: Arrangement
    /// 合わせた境目に残るずれ。
    public var residual: Residual
    /// 一緒に位置関係が変わる、ほかの境目。輪のようにつながった並びでだけ起きる。
    public var alsoChanged: [Seam]
    /// ほかの画面があって配置を動かせないので、カーソルの補正だけで合わせる。
    public var needsCorrectionOnly = false

    public var changesAnything: Bool { before.origins != after.origins }
}

public enum PlanError: Error, Equatable, Sendable {
    /// その境目がもう無い、または実寸が分からない。
    case seamUnavailable
}

public enum MovePlanner {
    /// `keeping` は、もう合わせ終わった境目。これがずれる動かし方はしない。
    /// どう動かしても、ほかの画面と重なる・離れる・`keeping` がずれるときは、配置をそのままにした案を返す。
    public static func plan(_ arrangement: Arrangement, seam: Seam, fit: EdgeFit, keeping: [Seam] = []) throws -> MovePlan {
        guard arrangement.seams.contains(seam), let edges = arrangement.edges(of: seam) else {
            throw PlanError.seamUnavailable
        }
        let best = fit.bestOffset(firstLength: edges.firstLength, secondLength: edges.secondLength)
        guard let after = move(arrangement, seam: seam, delta: best - edges.offset, keeping: keeping) else {
            return MovePlan(before: arrangement, after: arrangement, residual: fit.residual(edges, offset: edges.offset), alsoChanged: [], needsCorrectionOnly: true)
        }
        let changed = arrangement.seams.filter { $0 != seam && shifted($0, arrangement, after) }
        return MovePlan(before: arrangement, after: after, residual: fit.residual(edges, offset: best), alsoChanged: changed)
    }

    /// 境目をはさむ2台の位置関係が変わったか。
    private static func shifted(_ seam: Seam, _ before: Arrangement, _ after: Arrangement) -> Bool {
        guard let a = before[seam.first], let b = before[seam.second],
              let c = after[seam.first], let d = after[seam.second] else { return false }
        return b.frame.x - a.frame.x != d.frame.x - c.frame.x || b.frame.y - a.frame.y != d.frame.y - c.frame.y
    }

    /// 境目を合わせていく順番。主画面から近い順に進む。
    /// 配置を動かせない境目も、補正だけで合わせられるので入れる。
    public static func steps(_ arrangement: Arrangement) -> [Seam] {
        guard let main = arrangement.main else { return [] }
        var steps: [Seam] = [], seen: Set<DisplayID> = [main.id], queue = [main.id], next = 0
        // わずかに触れているだけの境目は案内しない。それが唯一のつながりのときだけ残す。
        let solid = arrangement.seams.filter { !arrangement.isSliver($0) }
        let reached = solid.reduce(into: Set<DisplayID>()) { $0.formUnion([$1.first, $1.second]) }
        var waiting = arrangement.seams.filter { solid.contains($0) || !reached.isSuperset(of: [$0.first, $0.second]) }
        while next < queue.count {
            let id = queue[next]
            next += 1
            for seam in waiting where seam.contains(id) {
                let other = seam.first == id ? seam.second : seam.first
                if seen.insert(other).inserted { queue.append(other) }
                steps.append(seam)
            }
            waiting.removeAll { $0.contains(id) }
        }
        return steps
    }

    /// `second` の側を境目に沿って `delta` だけ動かす。その先につながる画面も一緒に動かす。動かせなければ nil。
    static func move(_ arrangement: Arrangement, seam: Seam, delta: Int, keeping: [Seam] = []) -> Arrangement? {
        guard delta != 0 else { return arrangement.anchoredAtMain }
        let all = Set(arrangement.displays.map(\.id))
        let rigid: SeamDirection = seam.direction == .sideBySide ? .stacked : .sideBySide

        // 1. second の先につながる画面を全部。ほかの境目はどれも変わらない（枝分かれした並び）。
        // 2. 輪になっている並びでは 1 が使えない。境目の向きに積み重なった列だけを動かす。
        let candidates: [Set<DisplayID>] = [
            arrangement.reachable(from: seam.second, without: seam.first),
            all.subtracting(arrangement.reachable(from: seam.first, without: seam.second)),
            arrangement.reachable(from: seam.second, without: nil, using: rigid),
            all.subtracting(arrangement.reachable(from: seam.first, without: nil, using: rigid)),
            // 3. わずかに触れているだけの画面は、一緒に動かさずに残す。
            arrangement.reachable(from: seam.second, without: nil, using: rigid, solidOnly: true),
            all.subtracting(arrangement.reachable(from: seam.first, without: nil, using: rigid, solidOnly: true)),
        ]
        for ids in candidates where ids.contains(seam.second) && !ids.contains(seam.first) {
            let moved = arrangement.moving(ids, by: delta, along: seam.direction)
            // いまある境目が1つでも消えるなら、離れを作ったということ。わずかに触れていただけのものは数えない。
            let kept = Set(moved.seams)
            if !moved.hasOverlap, kept.contains(seam), moved.isConnected || !arrangement.isConnected,
               arrangement.seams.allSatisfy({ kept.contains($0) || arrangement.isSliver($0) }),
               !keeping.contains(where: { shifted($0, arrangement, moved) }) {
                return moved.anchoredAtMain
            }
        }
        return nil
    }
}
