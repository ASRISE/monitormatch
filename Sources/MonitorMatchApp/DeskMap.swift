import AppKit
import MonitorMatchCore

/// 机の上の並びの、小さな図。実寸の比率で描く。
/// 合っていれば、境目を1本の線がまっすぐ通る。合っていなければ、いまの段差の分だけ線がずれる。まだ測っていなければ、線は無い。
final class DeskMap: NSView {
    enum Look: Equatable { case aligned, off }

    private let arrangement: Arrangement
    private let looks: [Seam: Look]
    private let rects: [DisplayID: RectMM]
    private let map: MapGeometry

    init(_ arrangement: Arrangement, looks: [Seam: Look], rects: [DisplayID: RectMM], map: MapGeometry, label: String, size: NSSize) {
        self.arrangement = arrangement; self.looks = looks; self.rects = rects; self.map = map
        super.init(frame: NSRect(origin: .zero, size: size))
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
        setAccessibilityLabel(label)
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        for d in arrangement.displays { MapScreen.draw(map.view(rects[d.id]!)) }
        for seam in arrangement.seams { drawLine(seam, map.view(rects[seam.first]!), map.view(rects[seam.second]!)) }
    }

    private func drawLine(_ seam: Seam, _ a: NSRect, _ b: NSRect) {
        guard let look = looks[seam], let edges = arrangement.edges(of: seam) else { return }
        let c = edges.contact, sideways = seam.direction == .sideBySide, k = map.scale
        // 合っていないときは、段差のいちばん大きい端のそばで見せる。
        let t = look == .aligned ? (c.start + c.end) / 2 : c.start + (c.end - c.start) * 0.1
        let u = t * edges.firstScale * k
        var v = (t - Double(edges.offset)) * edges.secondScale * k
        if look == .aligned { v = sideways ? a.minY + u - b.minY : a.minX + u - b.minX }
        Ink.line.setFill()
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

    static func draw(_ r: NSRect) {
        NSColor.quaternaryLabelColor.setFill()
        shape(r).fill()
        NSColor.secondaryLabelColor.setStroke()
        shape(r).stroke()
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
