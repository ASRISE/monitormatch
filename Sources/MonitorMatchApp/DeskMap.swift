import AppKit
import MonitorMatchCore

/// 机の上の並びの、小さな図。実寸の比率で描く。
/// カーソルが通れる所は、2台の間がつながっている。通れない所は、すき間が空いたまま。
/// 合っていれば、境目を1本の線がまっすぐ通る。合っていなければ、いまの段差の分だけ線がずれる。まだ測っていなければ、線は無い。
final class DeskMap: NSView {
    enum Look: Equatable { case aligned, off }

    private let arrangement: Arrangement
    private let looks: [Seam: Look]
    private let rects: [DisplayID: RectMM]
    private let map: MapGeometry
    /// つながっていない画面があるときだけ。どこへ動かせば、どこを通れるようになるか。
    private let hint: (moving: DisplayID, option: Rearranger.Option)?

    init(_ arrangement: Arrangement, looks: [Seam: Look], rects: [DisplayID: RectMM], map: MapGeometry, hint: (moving: DisplayID, option: Rearranger.Option)? = nil, label: String, size: NSSize) {
        self.arrangement = arrangement; self.looks = looks; self.rects = rects; self.map = map; self.hint = hint
        super.init(frame: NSRect(origin: .zero, size: size))
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
        setAccessibilityLabel(label)
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        let frames = rects.mapValues(map.view)
        for seam in MovePlanner.steps(arrangement) { MapPassage(seam, in: arrangement, frames, isAligned: looks[seam] == .aligned)?.draw() }
        for d in arrangement.displays { MapScreen.draw(frames[d.id]!, isLaptop: d.isLaptop) }
        for seam in arrangement.seams { drawLine(seam, frames[seam.first]!, frames[seam.second]!) }
        drawHint(frames)
    }

    private func drawHint(_ frames: [DisplayID: NSRect]) {
        guard let hint else { return }
        var after = frames
        after[hint.moving] = map.view(hint.option.target)
        let outline = MapScreen.shape(after[hint.moving]!)
        outline.lineWidth = 2
        outline.setLineDash([5, 4], count: 2, phase: 0)
        Ink.line.setStroke()
        outline.stroke()
        for seam in MovePlanner.steps(hint.option.arrangement) where seam.contains(hint.moving) {
            MapPassage(seam, in: hint.option.arrangement, after, isAligned: false)?.draw(isNew: true)
        }
    }

    private func drawLine(_ seam: Seam, _ a: NSRect, _ b: NSRect) {
        guard let look = looks[seam], let edges = arrangement.edges(of: seam) else { return }
        let passage = MapPassage(seam, in: arrangement, [seam.first: a, seam.second: b], isAligned: look == .aligned)
        let c = edges.contact, sideways = seam.direction == .sideBySide
        // 合っていないときは、段差のいちばん大きい端のそばで見せる。
        let t = c.start + (c.end - c.start) * 0.1
        var u = t * (sideways ? a.height : a.width) / Double(edges.firstLength), v = (t - Double(edges.offset)) * (sideways ? b.height : b.width) / Double(edges.secondLength)
        if look == .aligned, let passage {
            u = (passage.first.lowerBound + passage.first.upperBound) / 2 - (sideways ? a.minY : a.minX)
            v = (passage.second.lowerBound + passage.second.upperBound) / 2 - (sideways ? b.minY : b.minX)
        }
        Ink.line.setFill()
        // 合っている線は、すき間も通って1本につながる。
        if look == .aligned, let passage, passage.first == passage.second {
            (sideways ? NSRect(x: a.maxX, y: a.minY + u - 1.25, width: b.minX - a.maxX, height: 2.5) : NSRect(x: a.minX + u - 1.25, y: a.maxY, width: 2.5, height: b.minY - a.maxY)).fill()
        }
        // 3台以上でも線どうしが重ならないように、境目から決めた長さだけ描く。
        for (r, at, isFirst) in [(a, u, true), (b, v, false)] {
            let reach = (sideways ? r.width : r.height) * (arrangement.displays.count > 2 ? 0.3 : 1), thick: CGFloat = 2.5
            NSGraphicsContext.saveGraphicsState()
            MapScreen.shape(r).addClip()
            (sideways ? NSRect(x: isFirst ? r.maxX - reach : r.minX, y: r.minY + at - thick / 2, width: reach, height: thick)
                      : NSRect(x: r.minX + at - thick / 2, y: isFirst ? r.maxY - reach : r.minY, width: thick, height: reach)).fill()
            NSGraphicsContext.restoreGraphicsState()
        }
    }
}

/// 図の画面1台の描き方。
@MainActor
enum MapScreen {
    enum Side { case top, bottom }

    static func shape(_ r: NSRect) -> NSBezierPath { NSBezierPath(roundedRect: r.insetBy(dx: 0.5, dy: 0.5), xRadius: 5, yRadius: 5) }

    static func draw(_ r: NSRect, isLaptop: Bool) {
        NSColor.quaternaryLabelColor.setFill()
        shape(r).fill()
        NSColor.secondaryLabelColor.setStroke()
        shape(r).stroke()
        if isLaptop {
            NSColor.secondaryLabelColor.setFill()
            deck(r).fill()
        }
    }

    /// MacBook のキーボードの側。画面より少し広い、薄い板。
    static func deck(_ r: NSRect) -> NSBezierPath {
        NSBezierPath(roundedRect: NSRect(x: r.minX - 5, y: r.maxY + 0.5, width: r.width + 10, height: 4), xRadius: 2, yRadius: 2)
    }

    static func write(_ name: String, in rect: NSRect, _ side: Side) {
        guard rect.width > 26, rect.height > 22 else { return }
        let style = NSMutableParagraphStyle(), size = NSFont.smallSystemFontSize
        style.lineBreakMode = .byTruncatingMiddle // 同じ名前の画面を見分ける「（左）」などを残す
        style.alignment = .center
        NSAttributedString(string: name, attributes: [.font: NSFont.systemFont(ofSize: size), .foregroundColor: NSColor.labelColor, .paragraphStyle: style])
            .draw(with: NSRect(x: rect.minX + 4, y: side == .top ? rect.minY + 4 : rect.maxY - 5 - size * 1.4, width: rect.width - 8, height: size * 1.4), options: [.usesLineFragmentOrigin])
    }
}

/// 図の2台の間の、カーソルが通れる所。
@MainActor
struct MapPassage {
    private let a: NSRect, b: NSRect, direction: SeamDirection
    /// それぞれの画面の辺のうち、通れる範囲（図の中の場所）。
    let first: ClosedRange<CGFloat>, second: ClosedRange<CGFloat>

    /// `isAligned` なら、机の上で向かい合っている所。まだなら、Mac の並びで接している所。
    init?(_ seam: Seam, in arrangement: Arrangement, _ frames: [DisplayID: NSRect], isAligned: Bool) {
        guard let a = frames[seam.first], let b = frames[seam.second], let p = arrangement[seam.first]?.frame, let q = arrangement[seam.second]?.frame else { return nil }
        self.a = a; self.b = b
        direction = seam.direction
        let direction = seam.direction, sideways = direction == .sideBySide
        func range(_ r: NSRect) -> (from: CGFloat, to: CGFloat) { sideways ? (r.minY, r.maxY) : (r.minX, r.maxX) }
        let low = max(range(a).from, range(b).from), high = min(range(a).to, range(b).to)
        if isAligned, high - low > 1 {
            first = low...high
            second = low...high
            return
        }
        let from = max(p.start(direction), q.start(direction)), to = min(p.start(direction) + p.length(direction), q.start(direction) + q.length(direction))
        guard from < to else { return nil }
        func place(_ v: Int, _ f: GridRect, _ r: NSRect) -> CGFloat {
            range(r).from + CGFloat(v - f.start(direction)) * (range(r).to - range(r).from) / CGFloat(f.length(direction))
        }
        first = place(from, p, a)...place(to, p, a)
        second = place(from, q, b)...place(to, q, b)
    }

    /// `isNew` は、動かした後に通れるようになる所。
    func draw(isNew: Bool = false) {
        let sideways = direction == .sideBySide, near = sideways ? a.maxX : a.maxY, far = sideways ? b.minX : b.minY
        func at(_ across: CGFloat, _ along: CGFloat) -> NSPoint { sideways ? NSPoint(x: across, y: along) : NSPoint(x: along, y: across) }
        let path = NSBezierPath()
        path.move(to: at(near, first.lowerBound))
        for p in [at(far, second.lowerBound), at(far, second.upperBound), at(near, first.upperBound)] { path.line(to: p) }
        path.close()
        (isNew ? Ink.line.withAlphaComponent(0.45) : NSColor.secondaryLabelColor.withAlphaComponent(0.2)).setFill()
        path.fill()
    }
}
