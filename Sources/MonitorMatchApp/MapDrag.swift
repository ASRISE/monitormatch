import AppKit
import MonitorMatchCore

/// 机の上の mm と、図の中の場所の対応。図の座標は左上が原点。
struct MapGeometry: Equatable {
    var scale: CGFloat
    /// 机の (0, 0) が、図のどこに来るか。
    var origin: NSPoint

    /// 図の画面と画面の間に空ける幅（mm）。
    static func gap(_ a: Arrangement) -> Double { (a.displays.compactMap { $0.size?.width }.max() ?? 500) * 0.035 }

    init(scale: CGFloat, origin: NSPoint) { self.scale = scale; self.origin = origin }

    /// 並びの真ん中を、図の真ん中に置く。
    ///
    /// 大きさは、全部を横1列にしても、縦に3段重ねても入るように決める。並べ替えても収まるので、つかんだときも離した後も、
    /// 縮めたり広げたりしなくて済む。並びではなく、つないでいる画面だけで決まる（縦に4段以上の並びだけは、入るまで小さくする）。
    init(_ rects: [DisplayID: RectMM], gap: Double, in size: NSSize) {
        let all = Self.around(Array(rects.values))
        func total(_ lengths: some Collection<Double>) -> Double { lengths.reduce(-gap) { $0 + $1 + gap } }
        let wide = max(total(rects.values.map(\.width)), all.width), high = max(total(rects.values.map(\.height).sorted().suffix(3)), all.height)
        let m = MapDrag.margin * 2
        scale = min((size.width - m) / wide, (size.height - m) / high)
        origin = NSPoint(x: size.width / 2 - all.midX * scale, y: size.height / 2 - all.midY * scale)
    }

    func view(_ r: RectMM) -> NSRect {
        NSRect(x: origin.x + r.x * scale, y: origin.y + r.y * scale, width: r.width * scale, height: r.height * scale)
    }

    static func around(_ rects: [RectMM]) -> NSRect {
        rects.reduce(NSRect.null) { $0.union(NSRect(x: $1.x, y: $1.y, width: $1.width, height: $1.height)) }
    }
}

/// 図の画面を1台つかんでから離すまで。窓を使わないので、テストでも同じものを動かせる。
///
/// 図の大きさは変えない。行き先が図の外に出るときだけ、置いた後の図を、入るまで寄せて描く。
/// 置き方は、いつも、つかむ前の図の上の場所で選ぶ。カーソルを止めていれば、行き先は変わらない。
struct MapDrag {
    /// 図のまわりに空ける幅。いちばん下の MacBook の、キーボードの板も入る。
    static let margin: CGFloat = 6
    /// 押しただけのときの、手のぶれとみなす長さ。
    static let slip: CGFloat = 12
    /// 端や真ん中がこれより近ければ、そろえる（図の上のポイント）。
    static let snap: CGFloat = 10
    /// 図の端に当たってからは、この倍だけ動かしたことにする。端の画面のさらに外側へも、窓の中で動かすだけで届く。
    private static let push: CGFloat = 3
    static func isPull(from: NSPoint, to: NSPoint) -> Bool { hypot(to.x - from.x, to.y - from.y) >= slip }

    let rearranger: Rearranger
    let geometry: MapGeometry
    private(set) var option: Rearranger.Option
    /// 置いた後の図の、画面の場所。
    private(set) var frames: [DisplayID: NSRect]
    /// カーソルと一緒に動く画面。矢印キーで動かしているときは nil。
    private(set) var ghost: NSRect?
    /// つかんだ点（図の中）。
    private let held: NSPoint
    private let size: NSSize

    var moving: DisplayID { rearranger.moving }
    /// つかむ前の、つかんだ画面の場所。
    private var home: NSRect { geometry.view(rearranger.desk[moving]!) }

    /// `point` は、図（大きさ `size`）の中でつかんだ点。nil なら、矢印キーで動かす。
    init?(_ arrangement: Arrangement, fits: [Seam: EdgeFit], moving: DisplayID, at point: NSPoint?, in size: NSSize) {
        let gap = MapGeometry.gap(arrangement), geometry = MapGeometry(DeskLayout.rects(arrangement, fits: fits, gap: gap), gap: gap, in: size)
        guard let r = Rearranger(arrangement, moving: moving, fits: fits, gap: gap, snap: Self.snap / geometry.scale) else { return nil }
        rearranger = r
        self.geometry = geometry
        self.size = size
        held = point ?? .zero
        option = Rearranger.Option(unchanged: r)
        frames = r.desk.mapValues(geometry.view)
        ghost = point == nil ? nil : frames[moving]
    }

    mutating func move(to point: NSPoint) {
        let start = home, free = start.offsetBy(dx: point.x - held.x, dy: point.y - held.y)
        // 図の外までカーソルを動かしても、つかんでいる画面は図の中に残す。
        let inside = NSRect(x: Self.clamp(free.minX, free.width, size.width), y: Self.clamp(free.minY, free.height, size.height), width: free.width, height: free.height)
        ghost = inside
        // つかんだ所のそばまで戻せば、元の場所。
        guard Self.isPull(from: held, to: point) else { return choose(Rearranger.Option(unchanged: rearranger)) }
        let x = inside.minX + (free.minX - inside.minX) * Self.push, y = inside.minY + (free.minY - inside.minY) * Self.push
        let mm = rearranger.desk[moving]!
        choose(rearranger.option(at: RectMM(x: (x - geometry.origin.x) / geometry.scale, y: (y - geometry.origin.y) / geometry.scale, width: mm.width, height: mm.height)))
    }

    /// 長さ `length` のものを、`limit` の中に収める。
    private static func clamp(_ at: CGFloat, _ length: CGFloat, _ limit: CGFloat) -> CGFloat { max(min(at, limit - margin - length), margin) }

    /// つかんだ画面の真ん中を、机の上の (x, y) mm に持っていくときの、カーソルの場所。
    func point(centeringAt x: Double, _ y: Double) -> NSPoint {
        let start = home
        func back(_ to: CGFloat, _ length: CGFloat, _ limit: CGFloat) -> CGFloat {
            let inside = Self.clamp(to, length, limit)
            return inside + (to - inside) / Self.push
        }
        return NSPoint(x: held.x + back(geometry.origin.x + x * geometry.scale - start.width / 2, start.width, size.width) - start.minX,
                       y: held.y + back(geometry.origin.y + y * geometry.scale - start.height / 2, start.height, size.height) - start.minY)
    }

    /// 矢印キー。その向きに置ける所が無ければ false。
    mutating func press(_ arrow: Rearranger.Arrow) -> Bool {
        guard let next = rearranger.option(arrow, from: option) else { return false }
        choose(next)
        return true
    }

    private mutating func choose(_ next: Rearranger.Option) {
        guard next != option else { return }
        option = next
        frames = rearranger.picture(next).mapValues(geometry.view)
        // 全部を入れてから、つかんだ画面の行き先だけは必ず入れる。
        for isSlot in [false, true] {
            let r = isSlot ? frames[moving]! : frames.values.reduce(NSRect.null) { $0.union($1) }
            let dx = Self.clamp(r.minX, r.width, size.width) - r.minX, dy = Self.clamp(r.minY, r.height, size.height) - r.minY
            frames = frames.mapValues { $0.offsetBy(dx: dx, dy: dy) }
        }
    }
}
