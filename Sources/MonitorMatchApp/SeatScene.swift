import AppKit
import CoreImage
import MonitorMatchCore

/// 座った所から見た机の絵。手前や奥にある画面、傾けた画面を、見える形に写して描く。画面の中身は、実物と同じ部品を同じ位置に置く。
@MainActor
final class SeatScene: NSView {
    enum Place: String {
        /// MacBook が、右の画面より 150mm 手前。どちらも正面を向く。
        case near
        /// 2台とも 25度 内側を向き、右の画面が 100mm 奥。
        case inward
        /// MacBook が 150mm 手前で、20度 後ろへ倒れている。
        case lean
        /// 上の画面の 120mm 手前に、25度 後ろへ倒した MacBook。
        case stacked

        var seat: Seat {
            switch self {
            case .near, .lean:
                return Seat(Sample.beside.arrangement, [Sample.below: .init(.init(-160, 170, 600), lean: self == .lean ? 20 : 0), Sample.right: .init(.init(318, 170, 750))])
            case .inward:
                return Seat(Sample.two.arrangement, [Sample.left: .init(.init(-285, 120, 600), turn: -25), Sample.right: .init(.init(225, 120, 740), turn: 25)])
            case .stacked:
                return Seat(Sample.stacked.arrangement, [Sample.below: .init(.init(0, 296, 580), lean: 25), Sample.left: .init(.init(0, 40, 700))])
            }
        }
    }

    /// 描いた画面。奥から順。
    private var layers: [(image: CGImage, frame: NSRect, edge: [NSPoint])] = []
    /// 見える大きさ。目から 1mm 先の 1mm を、何ポイントで描くか。
    private static let zoom = 900.0

    /// `step` が 0 なら合わせる前、1 なら1本目を合わせた後、2 からは、端の線を動かした後。
    init(_ place: Place, step: Int, texts: Texts) {
        let seat = place.seat, a = seat.arrangement, seam = a.seams[0], gaze = seat.middle(seam), start = AlignmentDraft(a, seam: seam)!
        let draft = step == 0 ? start : seat.align(start, ends: Array([.high, .low].prefix(step - 1)))
        let cardSide = Card.side(of: seam, in: a)
        func at(_ id: DisplayID, _ x: Double, _ y: Double) -> NSPoint {
            let p = seat.look(seat.point(id, x, y), toward: gaze)
            return NSPoint(x: p.x * Self.zoom, y: p.y * Self.zoom)
        }
        func corners(_ d: Display, _ out: Double) -> [NSPoint] {
            let s = d.size!
            return [at(d.id, -out, -out), at(d.id, s.width + out, -out), at(d.id, s.width + out, s.height + out), at(d.id, -out, s.height + out)]
        }
        let all = a.displays.flatMap { corners($0, 25) }, minX = all.map(\.x).min()!, minY = all.map(\.y).min()!
        let size = NSSize(width: (all.map(\.x).max()! - minX).rounded(.up), height: (all.map(\.y).max()! - minY).rounded(.up))
        super.init(frame: NSRect(origin: .zero, size: size))

        let context = CIContext()
        for d in a.displays.sorted(by: { seat.poses[$0.id]!.center.z > seat.poses[$1.id]!.center.z }) {
            let side: EdgeMap.Side = seam.first == d.id ? .first : .second, points = NSSize(width: d.frame.width, height: d.frame.height), scale = d.scale(seam.direction)!
            let container = NSView(frame: NSRect(origin: .zero, size: points))
            container.addSubview(DesktopPicture(points, mm: 1 / scale, isMain: d.isMain))
            let lines = LineView(side: side, direction: seam.direction, scale: scale, name: texts.name(d, in: a), position: draft.position(side), texts: texts, size: points)
            lines.show(draft, withEnds: step > 0)
            container.addSubview(lines)
            if side == cardSide {
                let plate = Card(texts, undo: {}, done: {})
                if step > 0 { _ = plate.offerEnds(true) }
                let panel = CardPanel(plate), s = panel.frame.size, p = Card.place(s, screen: points, line: CGFloat(draft.position(side)), direction: seam.direction, seamAtEnd: side == .first).origin
                container.addSubview(PlatePicture(Snapshot.framed(panel), at: NSPoint(x: p.x, y: points.height - p.y - s.height)))
            }
            // 2倍の細かさで、見える形に写す。絵の処理では、下が原点。
            let quad = corners(d, 0).map { CGPoint(x: ($0.x - minX) * 2, y: (size.height - ($0.y - minY)) * 2) }
            let flat = CIImage(cgImage: Snapshot.render(container, scale: 1).cgImage!)
            let seen = flat.applyingFilter("CIPerspectiveTransform", parameters: ["inputTopLeft": CIVector(cgPoint: quad[0]), "inputTopRight": CIVector(cgPoint: quad[1]),
                                                                                  "inputBottomRight": CIVector(cgPoint: quad[2]), "inputBottomLeft": CIVector(cgPoint: quad[3])])
            guard let image = context.createCGImage(seen, from: seen.extent.integral) else { continue }
            let r = seen.extent.integral
            layers.append((image, NSRect(x: r.minX / 2, y: r.minY / 2, width: r.width / 2, height: r.height / 2),
                           corners(d, 5).map { NSPoint(x: $0.x - minX, y: size.height - ($0.y - minY)) }))
        }
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        NSColor(white: 0.77, alpha: 1).setFill()
        bounds.fill()
        for l in layers {
            let frame = NSBezierPath()
            frame.move(to: l.edge[0])
            l.edge.dropFirst().forEach(frame.line(to:))
            frame.close()
            NSColor(white: 0.1, alpha: 1).setFill()
            frame.fill()
            NSGraphicsContext.current?.cgContext.draw(l.image, in: l.frame)
        }
    }
}

/// 1台の画面いっぱいの、作り物の壁紙と窓。
private final class DesktopPicture: NSView {
    private let desktop: Desktop, isMain: Bool
    init(_ size: NSSize, mm: CGFloat, isMain: Bool) {
        desktop = Desktop(k: mm)
        self.isMain = isMain
        super.init(frame: NSRect(origin: .zero, size: size))
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }
    override func draw(_ dirtyRect: NSRect) { desktop.draw(bounds, isMain: isMain) }
}
