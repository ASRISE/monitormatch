import AppKit
import MonitorMatchCore

/// 机の様子の絵。実寸の比率で並べた架空の画面に、実物と同じ部品を、実物と同じ位置に重ねる。
/// 壁紙と窓は、ここで描いた作り物。明るい所と暗い所の両方で、線が見えるかも確かめる。
@MainActor
final class DeskScene: NSView {
    /// 線の下にあるもの。どれの上でも線が見えるかを確かめる。
    enum Backdrop { case desk, white, dark, photo }

    private var layers: [(rect: NSRect, image: NSBitmapImageRep, isMain: Bool, notch: NSRect?)] = []
    private let backdrop: Backdrop
    /// 板と、それが載る画面と、その画面の線の位置（左上が原点）。テストで、線を隠していないかを調べる。
    private(set) var card: (frame: NSRect, screen: NSSize, line: CGFloat) = (.zero, .zero, 0)
    /// 1mm を何ポイントで描くか。
    private let k: CGFloat

    /// `step` 番目の境目で、左（上）の線を `off` だけ動かしたところ。0 なら、離して、カーソルが境目を越えたところ。
    /// `near` なら、境目のそばだけを大きく描く。
    init(_ sample: Sample, step: Int = 0, off: Int, texts: Texts, near: Bool = false, on backdrop: Backdrop = .desk) {
        self.backdrop = backdrop
        let a = sample.arrangement, seam = MovePlanner.steps(a)[step]
        k = near ? 4 : 2
        let k = k, rects = DeskLayout.rects(a, fits: [:], gap: 14)
        let cardSide = Card.side(of: seam, in: a)
        var draft = AlignmentDraft(a, seam: seam)!
        draft.slide(.first, by: off)
        let trail = off == 0 ? Self.trail(a, seam, at: near ? 0.38 : 0.12) : nil

        let minX = rects.values.map(\.x).min()!, minY = rects.values.map(\.y).min()!
        let maxX = rects.values.map(\.maxX).max()!, maxY = rects.values.map(\.maxY).max()!
        var area = NSRect(x: minX - 20, y: minY - 20, width: maxX - minX + 40, height: maxY - minY + 40)
        if near {
            // 左の画面の、境目と線の交わる所を真ん中より少し右に置く。
            let r = rects[seam.first]!, along = Double(draft.line.first) * a[seam.first]!.scale(seam.direction)!
            area = NSRect(x: r.maxX - 140, y: r.y + along - 74, width: 260, height: 150)
        }
        super.init(frame: NSRect(x: 0, y: 0, width: (area.width * k).rounded(), height: (area.height * k).rounded()))

        for d in a.displays {
            let r = rects[d.id]!, size = NSSize(width: d.frame.width, height: d.frame.height)
            let container = NSView(frame: NSRect(origin: .zero, size: size))
            if seam.contains(d.id) {
                let side: EdgeMap.Side = seam.first == d.id ? .first : .second
                let lines = LineView(side: side, direction: seam.direction, scale: d.scale(seam.direction)!, name: texts.name(d, in: a), position: draft.position(side), texts: texts, size: size)
                lines.show(draft, withEnds: off == 0)
                let part = trail?.parts.first { $0.display == d.id }
                if let part { lines.trail.show(part.points) }
                container.addSubview(lines)
                if side == .first, let end = part?.points.last { container.addSubview(PointerPicture(at: NSPoint(x: end.x, y: size.height - end.y))) }
                if side == cardSide {
                    let plate = Card(texts, undo: {}, done: {})
                    if off == 0 { _ = plate.offerEnds(AlignmentDraft.End.allCases.contains { draft.end($0, .first) != nil }) }
                    if a.displays.count > 2 { plate.tell(texts.between(texts.name(a[seam.first]!, in: a), texts.name(a[seam.second]!, in: a))) }
                    let panel = CardPanel(plate), s = panel.frame.size, line = CGFloat(draft.position(side))
                    let p = Card.place(s, screen: size, line: line, direction: seam.direction, seamAtEnd: side == .first).origin
                    container.addSubview(PlatePicture(Snapshot.framed(panel), at: NSPoint(x: p.x, y: size.height - p.y - s.height)))
                    card = (NSRect(origin: p, size: s), size, line)
                }
            }
            // カメラの切り欠き。ここに出したものは、実物の画面でも見えない。
            let notch = d.notch.map { n in
                NSRect(x: (r.x - area.minX + Double(n.lowerBound) * r.width / size.width) * k, y: (r.y - area.minY) * k,
                       width: Double(n.count) * r.width / size.width * k, height: 32 * r.height / size.height * k)
            }
            layers.append((NSRect(x: (r.x - area.minX) * k, y: (r.y - area.minY) * k, width: r.width * k, height: r.height * k),
                           Snapshot.render(container, scale: near ? 2 : 1), d.isMain, notch))
        }
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }

    /// 補正の計算に作り物の動きを流した、本物と同じ跡。`share` は、境目のどのあたりか（0〜1）。主画面の側から越える。
    private static func trail(_ a: Arrangement, _ seam: Seam, at share: Double) -> CrossingTrail? {
        guard let edges = a.edges(of: seam), var trail = CrossingTrail(a, seam: seam) else { return nil }
        let to = a[seam.first]!.frame, from = a[seam.second]!.frame, sideways = seam.direction == .sideBySide
        let along = Double(from.start(seam.direction)) + Double(edges.secondLength) * share
        let start = sideways ? CursorPoint(x: Double(from.x) + 700, y: along) : CursorPoint(x: along, y: Double(from.y) + 700)
        var mac = PretendMac(a, crossing: Crossing(a, fits: [seam: edges.assumedFit]), at: start)
        for i in 0..<92 {
            if sideways { mac.move(-12, -0.1) } else { mac.move(-0.1, -12) }
            _ = trail.add(mac.cursor, at: Double(i) * 0.008)
        }
        return to.width > 0 ? trail : nil
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor(white: 0.77, alpha: 1).setFill()
        bounds.fill()
        for l in layers {
            let frame = NSBezierPath(roundedRect: l.rect.insetBy(dx: -5 * k / 2, dy: -5 * k / 2), xRadius: 4 * k / 2, yRadius: 4 * k / 2)
            NSColor(white: 0.1, alpha: 1).setFill()
            frame.fill()
            NSGraphicsContext.saveGraphicsState()
            NSBezierPath(rect: l.rect).addClip()
            Desktop(k: k, backdrop: backdrop).draw(l.rect, isMain: l.isMain)
            NSGraphicsContext.restoreGraphicsState()
            l.image.draw(in: l.rect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: [.interpolation: NSImageInterpolation.high.rawValue])
            if let notch = l.notch {
                NSColor(white: 0.1, alpha: 1).setFill()
                NSBezierPath(roundedRect: notch.insetBy(dx: 0, dy: -2 * k).offsetBy(dx: 0, dy: -2 * k), xRadius: 2 * k, yRadius: 2 * k).fill()
            }
        }
    }
}

/// 作り物の壁紙と窓。
struct Desktop {
    /// 1mm を何ポイントで描くか。
    let k: CGFloat
    var backdrop = DeskScene.Backdrop.desk

    func draw(_ r: NSRect, isMain: Bool) {
        NSGradient(colors: [rgb(0x7FB3DC), rgb(0xD7DFE0), rgb(0xF2D9B8)])!.draw(in: r, angle: 60)
        for (y, color) in [(0.62, 0x6D93A8), (0.73, 0x40697C), (0.86, 0x234756)] as [(CGFloat, Int)] {
            let hill = NSBezierPath()
            hill.move(to: NSPoint(x: r.minX, y: r.minY + r.height * y))
            hill.curve(to: NSPoint(x: r.maxX, y: r.minY + r.height * (y - 0.03)),
                       controlPoint1: NSPoint(x: r.minX + r.width * 0.35, y: r.minY + r.height * (y - 0.16)),
                       controlPoint2: NSPoint(x: r.minX + r.width * 0.6, y: r.minY + r.height * (y + 0.1)))
            hill.line(to: NSPoint(x: r.maxX, y: r.maxY))
            hill.line(to: NSPoint(x: r.minX, y: r.maxY))
            hill.close()
            rgb(color).setFill()
            hill.fill()
        }
        let mm = k
        // メニューバー。
        if isMain {
            for (x, w) in [(36, 14), (20, 15)] as [(CGFloat, CGFloat)] { bar(NSRect(x: r.maxX - x * mm, y: r.minY + 2.5 * mm, width: w * mm, height: 1.4 * mm), .white) }
        }
        for (x, w) in [(4, 9), (17, 12), (33, 8), (45, 8)] as [(CGFloat, CGFloat)] { bar(NSRect(x: r.minX + x * mm, y: r.minY + 2.5 * mm, width: w * mm, height: 1.4 * mm), .white) }

        func at(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> NSRect {
            NSRect(x: r.minX + r.width * x, y: r.minY + r.height * y, width: r.width * w, height: r.height * h)
        }
        switch (backdrop, isMain) {
        case (.photo, _): break
        case (.white, _): window(at(0.02, 0.06, 0.96, 0.9), dark: false)
        case (.dark, _): window(at(0.02, 0.06, 0.96, 0.9), dark: true)
        case (.desk, true): window(at(0.08, 0.12, 0.6, 0.72), dark: false)
        case (.desk, false):
            window(at(0.12, 0.13, 0.46, 0.6), dark: false)
            window(at(0.63, 0.19, 0.3, 0.6), dark: true)
        }
    }

    private func window(_ r: NSRect, dark: Bool) {
        let mm = k
        let shape = NSBezierPath(roundedRect: r, xRadius: 3 * mm, yRadius: 3 * mm)
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = NSColor(white: 0, alpha: 0.35)
        shadow.shadowBlurRadius = 8 * mm
        shadow.shadowOffset = NSSize(width: 0, height: -2 * mm)
        shadow.set()
        (dark ? rgb(0x1F2023) : .white).setFill()
        shape.fill()
        NSGraphicsContext.restoreGraphicsState()
        for (i, c) in [0xFF5F57, 0xFEBC2E, 0x28C840].enumerated() {
            rgb(c).setFill()
            NSBezierPath(ovalIn: NSRect(x: r.minX + (4 + CGFloat(i) * 5) * mm, y: r.minY + 4 * mm, width: 2.8 * mm, height: 2.8 * mm)).fill()
        }
        let ink = dark ? rgb(0x3D3F45) : rgb(0xDCDEE2)
        var y = r.minY + 14 * mm, i = 0
        let widths: [CGFloat] = [0.52, 0.8, 0.74, 0.86, 0.4, 0, 0.78, 0.7, 0.83, 0.6, 0, 0.72, 0.8, 0.35]
        while y < r.maxY - 8 * mm {
            let w = widths[i % widths.count]
            if w > 0 { bar(NSRect(x: r.minX + 8 * mm, y: y, width: (r.width - 16 * mm) * w, height: 2.1 * mm), ink) }
            y += 5.4 * mm
            i += 1
        }
    }

    private func bar(_ r: NSRect, _ color: NSColor) {
        color.setFill()
        NSBezierPath(roundedRect: r, xRadius: r.height / 2, yRadius: r.height / 2).fill()
    }

    private func rgb(_ v: Int) -> NSColor {
        NSColor(srgbRed: CGFloat(v >> 16 & 255) / 255, green: CGFloat(v >> 8 & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: 1)
    }
}

/// 板の絵。影も付ける。
final class PlatePicture: NSView {
    private let image: NSBitmapImageRep
    private static let margin: CGFloat = 40

    init(_ image: NSBitmapImageRep, at origin: NSPoint) {
        self.image = image
        super.init(frame: NSRect(origin: origin, size: image.size).insetBy(dx: -Self.margin, dy: -Self.margin))
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        let shadow = NSShadow()
        shadow.shadowColor = NSColor(white: 0, alpha: 0.4)
        shadow.shadowBlurRadius = 24
        shadow.shadowOffset = NSSize(width: 0, height: -8)
        shadow.set()
        image.draw(in: bounds.insetBy(dx: Self.margin, dy: Self.margin))
    }
}

/// カーソルの絵。先は左上。
private final class PointerPicture: NSView {
    init(at tip: NSPoint) { super.init(frame: NSRect(x: tip.x - 3, y: tip.y - 31, width: 26, height: 34)) }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        let p = NSBezierPath()
        p.move(to: NSPoint(x: 3, y: 3))
        for (x, y) in [(0, 23), (5.5, 18.5), (9.4, 26.5), (13, 24.8), (9.4, 17), (16.4, 16.4)] as [(CGFloat, CGFloat)] { p.line(to: NSPoint(x: 3 + x, y: 3 + y)) }
        p.close()
        p.lineJoinStyle = .round
        p.lineWidth = 3.5
        NSColor.white.setStroke()
        p.stroke()
        NSColor.black.setFill()
        p.fill()
    }
}
