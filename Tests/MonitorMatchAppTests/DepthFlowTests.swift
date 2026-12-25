import AppKit
import Testing
@testable import MonitorMatchApp
@testable import MonitorMatchCore

/// 手前や奥、斜めに置いた画面のために、端の短い線を動かす流れ。
@MainActor
@Suite struct DepthFlowTests {
    typealias End = AlignmentDraft.End
    let t = Texts(.ja)

    private func ends(_ c: AppController) -> [Int] { c.guide.lineViews.map(\.ends.count) }

    /// 絵の上の点を、押して、動かして、離す。
    private func drag(_ view: LineView, from: NSPoint, along: Int) {
        let window = NSWindow(contentRect: view.frame, styleMask: .borderless, backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView = view
        func event(_ type: NSEvent.EventType, _ p: NSPoint) -> NSEvent {
            NSEvent.mouseEvent(with: type, location: view.convert(p, to: nil), modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        }
        view.mouseDown(with: event(.leftMouseDown, from))
        for i in 1...4 { view.mouseDragged(with: event(.leftMouseDragged, NSPoint(x: from.x, y: from.y + CGFloat(along * i / 4)))) }
        view.mouseUp(with: event(.leftMouseUp, NSPoint(x: from.x, y: from.y + CGFloat(along))))
    }

    @Test func 端の丸は1本目を離してから出てさわらなければ前と同じ() throws {
        let port = Sample.beside.port(), c = makeController(port), seam = Sample.beside.arrangement.seams[0]
        c.align()
        #expect(ends(c) == [0, 0] && !words(c.guide.card).contains(t.connectEnds))
        c.guide.slide(.first, 30)
        #expect(ends(c) == [0, 0])
        c.guide.release()
        #expect(ends(c) == [2, 2] && words(c.guide.card).contains(t.connectEnds))
        c.guide.slide(.first, 5)
        #expect(ends(c) == [0, 0], "真ん中の線を動かしている間は出さない")
        c.guide.release()
        try press(t.done, c.guide.card)
        let fit = try #require(c.memory.fits[seam])
        #expect(fit.ratio == 1 && fit.bend == 0 && c.guide.state == .idle)
    }

    @Test func 端の丸をマウスで動かすとその場で反映し1本目は動かない() throws {
        let port = Sample.beside.port(), c = makeController(port), seam = Sample.beside.arrangement.seams[0]
        c.align()
        move(c, 10)
        let line = try #require(c.guide.draft).line, before = try #require(c.memory.fits[seam]), view = c.guide.lineViews[1]
        let grip = try #require(view.grip(of: .high))
        #expect(view.handle(at: NSPoint(x: grip.midX, y: grip.midY)) == .end(.high) && view.handle(at: NSPoint(x: 900, y: grip.midY)) == nil)
        drag(view, from: NSPoint(x: grip.midX, y: grip.midY), along: 80)
        let fit = try #require(c.memory.fits[seam]), draft = try #require(c.guide.draft)
        #expect(c.guide.state == .placed && draft.line == line && fit != before && fit.ratio > 1.05 && fit.bend == 0)
        #expect(ends(c) == [2, 2] && c.corrector.crossing?.maps[seam]?.fit == fit)
        // 反対の端を動かしても、初めに動かした端はそのまま。
        let still = draft.end(.high, .second)
        let low = try #require(c.guide.lineViews[1].grip(of: .low))
        drag(c.guide.lineViews[1], from: NSPoint(x: low.midX, y: low.midY), along: -20)
        #expect(abs(c.guide.draft!.end(.high, .second)! - still!) < 1e-9 && c.memory.fits[seam]!.bend != 0)
        // もう一度合わせるときは、端も合わせたまま出る。元に戻せば、始める前に戻る。
        try press(t.done, c.guide.card)
        let kept = c.memory.fits[seam]
        c.align()
        #expect(ends(c) == [2, 2] && c.guide.draft?.fit == kept)
        c.guide.confirm()
        #expect(c.memory.fits[seam] == kept)
        try press(t.undo, content(c))
        #expect(port.read().arrangement?.origins == Sample.beside.arrangement.origins && c.memory.fits.isEmpty)
    }

    @Test func 接している所が短ければ端の丸も1行も出ない() {
        let c = makeController(Sample.diagonal.port())
        c.align()
        c.guide.slide(.first, 0)
        c.guide.release()
        let hasEnds = c.guide.draft.map { d in End.allCases.contains { d.end($0, .first) != nil } } ?? false
        #expect(ends(c).allSatisfy { ($0 > 0) == hasEnds } && words(c.guide.card).contains(t.connectEnds) == hasEnds)
    }

    /// 端の丸は、画面の中にあり、真ん中の線をつかむ所と重ならず、板にも隠れない。
    @Test(arguments: [Sample.two, .beside, .stacked, .shifted, .under, .diagonal, .row, .side, .five])
    func 端の丸はつかめる所にある(_ sample: Sample) throws {
        let a = sample.arrangement
        for seam in MovePlanner.steps(a) {
            let draft = try #require(AlignmentDraft(a, seam: seam)), card = Card(t, undo: {}, done: {}), side = Card.side(of: seam, in: a)
            _ = card.offerEnds(true)
            for (which, id) in [(EdgeMap.Side.first, seam.first), (.second, seam.second)] {
                let d = a[id]!, size = NSSize(width: d.frame.width, height: d.frame.height)
                let view = LineView(side: which, direction: seam.direction, scale: d.scale(seam.direction) ?? 0.25, name: "", position: draft.position(which), texts: t, size: size)
                view.show(draft, withEnds: true)
                let at = Card.place(card.frame.size, screen: size, line: CGFloat(draft.position(which)), direction: seam.direction, seamAtEnd: which == .first).origin
                for grip in End.allCases.compactMap(view.grip(of:)) {
                    #expect(!grip.intersects(view.grip) && view.bounds.contains(NSPoint(x: grip.midX, y: grip.midY)), "\(sample) \(seam)")
                    let dot = grip.insetBy(dx: seam.direction == .sideBySide ? 12 : 8, dy: seam.direction == .sideBySide ? 8 : 12)
                    if which == side { #expect(!NSRect(origin: at, size: card.frame.size).intersects(dot), "\(sample) \(seam)") }
                }
            }
        }
    }

    /// 窓の図は、合わせた後の見た目の大きさで描き、枠からはみ出さない。
    @Test func 図は見た目の大きさになっても枠に収まる() throws {
        let port = Sample.beside.port(), c = makeController(port)
        func tile(_ id: DisplayID) throws -> NSRect {
            let map = try #require(content(c).first(ArrangeMap.self))
            return try #require(map.tiles.first { $0.id == id }).frame
        }
        c.align()
        move(c, 0)
        c.guide.slide(.first, 1)
        c.guide.release()
        let before = try tile(Sample.right).height / tile(Sample.below).height
        c.guide.slide(.high, on: .second, 90)
        c.guide.release()
        c.guide.confirm()
        let map = try #require(content(c).first(ArrangeMap.self))
        #expect(try tile(Sample.right).height / tile(Sample.below).height < before * 0.95, "奥の画面は小さく描く")
        #expect(map.tiles.allSatisfy { map.bounds.contains($0.frame) })
    }

    @Test(arguments: ["near", "inward", "lean", "stacked"])
    func 座った所から見た絵を描ける(_ name: String) throws {
        let place = try #require(SeatScene.Place(rawValue: name)), rep = Snapshot.render(SeatScene(place, step: 2, texts: t), scale: 1)
        #expect(rep.pixelsWide > 600 && rep.pixelsHigh > 300)
    }
}
