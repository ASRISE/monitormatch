import Testing
@testable import MonitorMatchCore

/// 架空の画面の型。
enum Model {
    case qhd27, fhd24, fhd22, note14, portrait24, wide34

    var points: (Int, Int) {
        switch self {
        case .qhd27: return (2560, 1440)
        case .fhd24, .fhd22: return (1920, 1080)
        case .note14: return (1512, 982)
        case .portrait24: return (1080, 1920)
        case .wide34: return (3440, 1440)
        }
    }
    var mm: (Double, Double) {
        switch self {
        case .qhd27: return (597, 336)
        case .fhd24: return (527, 296)
        case .fhd22: return (476, 268)
        case .note14: return (302, 196)
        case .portrait24: return (296, 527)
        case .wide34: return (797, 334)
        }
    }
}

/// 机の上に実際に置いた画面（mm）と、Mac に並べた位置（ポイント）。
struct RealDesk: CustomTestStringConvertible, Sendable {
    struct Item: Sendable {
        var name: String
        var model: Model
        /// 机の上での左上（mm）。
        var real: (Double, Double)
        /// Mac の配置での左上（ポイント）。
        var mac: (Int, Int)
    }

    var name: String
    var items: [Item]
    var testDescription: String { name }

    /// 先頭が主画面。
    var arrangement: Arrangement {
        Arrangement(items.enumerated().map { i, item in
            display(DisplayID(item.name), item.mac.0, item.mac.1, item.model.points.0, item.model.points.1, mm: item.model.mm, main: i == 0)
        }).anchoredAtMain
    }

    func real(_ id: DisplayID) -> RectMM {
        let item = items.first { $0.name == id.key }!
        return RectMM(x: item.real.0, y: item.real.1, width: item.model.mm.0, height: item.model.mm.1)
    }

    /// 線を正しくつなげたときに分かる値。
    func fit(_ seam: Seam, in a: Arrangement) -> EdgeFit {
        let e = a.edges(of: seam)!, p = real(seam.first), q = real(seam.second)
        return EdgeFit(firstScale: e.firstScale, secondScale: e.secondScale, shift: seam.direction == .sideBySide ? q.y - p.y : q.x - p.x)
    }

    /// 確かめる並びの全部。
    static let all: [RealDesk] = [
        RealDesk(name: "横3台", items: [
            Item(name: "b", model: .fhd24, real: (0, 0), mac: (0, 0)),
            Item(name: "a", model: .fhd24, real: (-540, 25), mac: (-1920, 0)),
            Item(name: "c", model: .fhd24, real: (540, -40), mac: (1920, 0)),
        ]),
        RealDesk(name: "縦3台", items: [
            Item(name: "b", model: .fhd24, real: (0, 0), mac: (0, 0)),
            Item(name: "a", model: .fhd24, real: (30, -310), mac: (0, -1080)),
            Item(name: "c", model: .fhd24, real: (-45, 310), mac: (0, 1080)),
        ]),
        RealDesk(name: "L字", items: [
            Item(name: "a", model: .qhd27, real: (0, 0), mac: (0, 0)),
            Item(name: "b", model: .fhd24, real: (610, 60), mac: (2560, 0)),
            Item(name: "c", model: .note14, real: (120, 350), mac: (0, 1440)),
        ]),
        RealDesk(name: "T字", items: [
            Item(name: "c", model: .note14, real: (380, 310), mac: (1100, 1080)),
            Item(name: "a", model: .fhd24, real: (0, 0), mac: (0, 0)),
            Item(name: "b", model: .fhd24, real: (540, 12), mac: (1920, 0)),
        ]),
        RealDesk(name: "2×2", items: [
            Item(name: "a", model: .fhd24, real: (0, 0), mac: (0, 0)),
            Item(name: "b", model: .fhd24, real: (540, 15), mac: (1920, 0)),
            Item(name: "c", model: .fhd24, real: (20, 312), mac: (0, 1080)),
            Item(name: "d", model: .fhd24, real: (565, 325), mac: (1920, 1080)),
        ]),
        RealDesk(name: "大きさの違う2×2", items: [
            Item(name: "a", model: .qhd27, real: (0, 0), mac: (0, 0)),
            Item(name: "b", model: .fhd22, real: (610, 60), mac: (2560, 360)),
            Item(name: "c", model: .fhd24, real: (70, 350), mac: (640, 1440)),
            Item(name: "d", model: .note14, real: (612, 344), mac: (2560, 1440)),
        ]),
        RealDesk(name: "大きさの違う横3台", items: [
            Item(name: "b", model: .qhd27, real: (0, 0), mac: (0, 0)),
            Item(name: "a", model: .fhd22, real: (-490, 70), mac: (-1920, 200)),
            Item(name: "c", model: .note14, real: (610, 140), mac: (2560, 400)),
        ]),
        RealDesk(name: "縦向きの混ざる横3台", items: [
            Item(name: "b", model: .qhd27, real: (0, 0), mac: (0, 0)),
            Item(name: "a", model: .portrait24, real: (-310, -90), mac: (-1080, -200)),
            Item(name: "c", model: .fhd24, real: (610, 20), mac: (2560, 100)),
        ]),
        RealDesk(name: "ノートの上に2台", items: [
            Item(name: "n", model: .note14, real: (0, 0), mac: (0, 0)),
            Item(name: "a", model: .fhd24, real: (-390, -330), mac: (-1200, -1080)),
            Item(name: "b", model: .fhd24, real: (150, -318), mac: (720, -1080)),
        ]),
        RealDesk(name: "大きい画面の右に小さい2台", items: [
            Item(name: "big", model: .wide34, real: (0, 0), mac: (0, 0)),
            Item(name: "up", model: .note14, real: (812, -45), mac: (3440, -200)),
            Item(name: "low", model: .note14, real: (815, 162), mac: (3440, 782)),
        ]),
        RealDesk(name: "大きい画面の左右に2台ずつ", items: [
            Item(name: "big", model: .qhd27, real: (0, 0), mac: (0, 0)),
            Item(name: "ru", model: .note14, real: (612, -45), mac: (2560, -200)),
            Item(name: "rl", model: .note14, real: (615, 162), mac: (2560, 782)),
            Item(name: "lu", model: .note14, real: (-318, -60), mac: (-1512, -250)),
            Item(name: "ll", model: .note14, real: (-315, 150), mac: (-1512, 732)),
        ]),
        RealDesk(name: "4台（横3台の下にノート）", items: [
            Item(name: "b", model: .qhd27, real: (0, 0), mac: (0, 0)),
            Item(name: "a", model: .fhd24, real: (-540, 30), mac: (-1920, 100)),
            Item(name: "c", model: .portrait24, real: (612, -100), mac: (2560, -300)),
            Item(name: "n", model: .note14, real: (150, 352), mac: (500, 1440)),
        ]),
        RealDesk(name: "5台（上に3台、下に2台）", items: [
            Item(name: "d", model: .qhd27, real: (180, 312), mac: (700, 1080)),
            Item(name: "a", model: .fhd24, real: (0, 0), mac: (0, 0)),
            Item(name: "b", model: .fhd24, real: (540, 5), mac: (1920, 0)),
            Item(name: "c", model: .fhd24, real: (1080, -8), mac: (3840, 0)),
            Item(name: "e", model: .fhd24, real: (790, 316), mac: (3260, 1080)),
        ]),
    ]
}

/// 全部の境目を、案内の順に正しく合わせる。配置を動かせない境目は、補正だけに任せる。
struct Tuned {
    var arrangement: Arrangement
    var fits: [Seam: EdgeFit] = [:]
    var correctionOnly: [Seam] = []

    init(_ desk: RealDesk) {
        arrangement = desk.arrangement
        var done: [Seam] = []
        for seam in MovePlanner.steps(arrangement) where arrangement.seams.contains(seam) {
            let fit = desk.fit(seam, in: arrangement)
            fits[seam] = fit
            let plan = try! MovePlanner.plan(arrangement, seam: seam, fit: fit, keeping: done)
            arrangement = plan.after
            if plan.needsCorrectionOnly { correctionOnly.append(seam) }
            done.append(seam)
        }
    }
}

/// 全部の画面の全部の端から外へ動かし、机の上でいちばん近い画面の、同じ高さに出るかを数える。
struct CrossingReport {
    var tried = 0
    /// 出た画面が違う、または止まった。
    var wrong: [String] = []
    /// 出た所のずれ（mm）のいちばん大きいもの。
    var worst = 0.0

    /// Mac の配置で接していない2台と、斜めにわずかに触れているだけの2台の間は、合わせられないので数えない。
    /// `reach` は、机の上でとなりとみなす、すき間の広さ（mm）。
    init(_ desk: RealDesk, _ a: Arrangement, _ fits: [Seam: EdgeFit], reach: Double = 60) {
        let crossing = Crossing(a, fits: fits)
        let solid = a.seams.filter { !a.isSliver($0) }
        for d in a.displays {
            let f = d.frame, here = desk.real(d.id)
            for (dx, dy) in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
                let sideways = dx != 0, direction: SeamDirection = sideways ? .sideBySide : .stacked
                let length = f.length(direction), scale = d.scale(direction)!
                for at in stride(from: 24, to: length - 24, by: 53) {
                    let mm = (sideways ? here.y : here.x) + Double(at) * scale
                    // 机の上で、外へまっすぐ行くと最初に当たる画面。
                    let ahead = a.displays.filter { $0.id != d.id }.compactMap { o -> (DisplayID, Double)? in
                        let r = desk.real(o.id)
                        let from = sideways ? r.y : r.x, to = sideways ? r.maxY : r.maxX
                        guard mm > from + 2, mm < to - 2 else { return nil }
                        let gap = dx > 0 ? r.x - here.maxX : dx < 0 ? here.x - r.maxX : dy > 0 ? r.y - here.maxY : here.y - r.maxY
                        return gap > -5 && gap < reach ? (o.id, gap) : nil
                    }.min { $0.1 < $1.1 }
                    guard let ahead, solid.contains(where: { $0.contains(d.id) && $0.contains(ahead.0) }) else { continue }
                    tried += 1
                    let start = CursorPoint(x: sideways ? (dx > 0 ? Double(f.maxX) - 6 : Double(f.x) + 5) : Double(f.x + at),
                                            y: sideways ? Double(f.y + at) : (dy > 0 ? Double(f.maxY) - 6 : Double(f.y) + 5))
                    var mac = PretendMac(a, crossing: crossing, at: start)
                    for _ in 0..<6 { mac.move(Double(dx) * 4, Double(dy) * 4) }
                    let landed = crossing.display(at: mac.cursor)
                    guard let landed, landed.id == ahead.0 else {
                        wrong.append("\(d.id)\(sideways ? (dx > 0 ? "→" : "←") : (dy > 0 ? "↓" : "↑")) \(Int(mm.rounded()))mm: \(ahead.0) のはずが \(landed.map(\.id.key) ?? "外")")
                        continue
                    }
                    let r = desk.real(landed.id)
                    let out = (sideways ? r.y : r.x) + ((sideways ? mac.cursor.y : mac.cursor.x) - Double(landed.frame.start(direction))) * landed.scale(direction)!
                    worst = max(worst, abs(out - mm))
                }
            }
        }
    }
}
