import AppKit
import Testing
@testable import MonitorMatchApp
@testable import MonitorMatchCore

/// MacBook と外の画面、斜めの並び。図・線・覚えた値がどうなるか。
@MainActor
@Suite struct LaptopDiagonalTests {
    let t = Texts(.ja)
    /// 辺が接している5つの並び。角だけの並び（`corner`）は別に見る。
    nonisolated static let joined: [Sample] = [.beside, .stacked, .shifted, .under, .diagonal]

    private func frames(_ a: Arrangement) -> [DisplayID: NSRect] {
        DeskLayout.rects(a, fits: [:], gap: 20).mapValues { NSRect(x: $0.x, y: $0.y, width: $0.width, height: $0.height) }
    }

    // MARK: MacBook

    @Test func MacBookだけをMacBookと呼ぶ() throws {
        let laptop = try #require(Sample.stacked.arrangement[Sample.below]), a = Sample.stacked.arrangement
        #expect(Language.allCases.map { Texts($0).name(laptop, in: a) } == ["MacBook", "MacBook"])
        // iMac の画面は内蔵でも、Mac の付けた名前のまま。
        var desktop = laptop
        desktop.isLaptop = false
        #expect(t.name(desktop, in: a) == desktop.name)
    }

    @Test func キーボードの板はMacBookにだけ付き図に収まる() throws {
        for sample in Self.joined + [.three, .side, .five] {
            let view = Snapshot.page(sample, t).view(), map = try #require(view.first(ArrangeMap.self))
            for d in sample.arrangement.displays where d.isLaptop {
                let deck = MapScreen.deck(try #require(map.tiles.first { $0.id == d.id }).frame).bounds
                #expect(map.bounds.contains(deck), "\(sample)")
            }
        }
        #expect(Sample.diagonal.arrangement.displays.allSatisfy { !$0.isLaptop })
    }

    /// ふたを閉じる・外の画面を外すと補正は止まり、戻すと前に合わせた値で続く。
    @Test(arguments: [Sample.beside, .stacked, .shifted, .under])
    func ふたを閉じて開くと前に合わせた値に戻る(_ sample: Sample) throws {
        let port = sample.port(), c = makeController(port)
        c.align()
        for _ in 0..<6 where c.guide.state != .idle { move(c, 12); c.guide.confirm() }
        let fits = c.memory.fits, now = port.read(), crossing = c.corrector.crossing
        #expect(!fits.isEmpty)
        var closed = try #require(now.arrangement)
        closed.displays.removeAll(where: \.isLaptop)
        port.replace(closed.displays.count > 1 ? .ready(closed) : .blocked(.onlyOne))
        c.screensChanged()
        #expect(c.guide.state == .idle && c.memory.fits.isEmpty)
        #expect(c.corrector.crossing?.maps.keys.contains { $0.contains(Sample.below) } != true)
        port.replace(now)
        c.screensChanged()
        #expect(c.memory.fits == fits && c.corrector.crossing == crossing)
    }

    @Test func 線を動かしている途中でふたを閉じたらやめて知らせる() {
        let port = Sample.stacked.port(), c = makeController(port)
        c.align()
        c.guide.slide(.second, 20)
        port.replace(.blocked(.onlyOne))
        c.screensChanged()
        #expect(c.guide.state == .idle && port.writes.isEmpty && c.page().blocked == .onlyOne)
    }

    /// 線とその取っ手と板は、メニューバーと Dock より手前に出る。
    @Test func 線はメニューバーとDockより手前() {
        let line = OverlayWindow(frame: .zero, view: NSView()), card = CardPanel(Card(t, undo: {}, done: {}))
        for window in [line, card] as [NSWindow] { #expect(window.level > .mainMenu && window.level.rawValue > Int(CGWindowLevelForKey(.dockWindow))) }
    }

    // MARK: 線

    /// どの境目でも、線はカーソルの通れる範囲から始まり、切り欠きに隠れず、動かさなければいまの配置のまま。
    @Test(arguments: Self.joined)
    func 線は両方の画面が接している所から始まる(_ sample: Sample) throws {
        let a = sample.arrangement
        for seam in MovePlanner.steps(a) {
            let edges = try #require(a.edges(of: seam)), draft = try #require(AlignmentDraft(a, seam: seam)), c = edges.contact
            #expect(Double(draft.line.first) > c.start && Double(draft.line.first) < c.end)
            #expect(draft.line.second > 0 && draft.line.second < edges.secondLength)
            #expect(draft.fit.isNearly(edges.assumedFit, firstLength: edges.firstLength))
            if seam.direction == .stacked, let notch = a[seam.second]?.notch { #expect(!notch.contains(draft.line.second), "\(sample)") }
            // 取っ手（半径24まで）も、両方の画面に収まる。
            for side in [EdgeMap.Side.first, .second] {
                let at = draft.position(side), length = side == .first ? edges.firstLength : edges.secondLength
                #expect(at >= 24 && at <= length - 24, "\(sample) \(side) \(at)")
            }
        }
    }

    @Test func 切り欠きをよけた線も合わせ直しで結果を変えない() throws {
        let port = Sample.stacked.port(), c = makeController(port)
        c.align()
        #expect(c.guide.draft?.line.second != 756, "真上に置くと、真ん中は切り欠きの下になる")
        c.guide.confirm()
        #expect(port.read().arrangement?.origins == Sample.stacked.arrangement.origins)
        let fits = c.memory.fits
        c.align()
        c.guide.confirm()
        #expect(c.memory.fits == fits && !fits.isEmpty)
    }

    /// 短い線は、両方の画面で同じ数だけ出て、どれもとなりとつながる。短い範囲でも1本は出る。
    @Test(arguments: Self.joined)
    func 短い線はどれも相手がある(_ sample: Sample) throws {
        let c = makeController(sample.port()), a = sample.arrangement
        c.align()
        let seam = c.guide.steps[0]
        for delta in [0, 40, -25] {
            c.guide.slide(.first, delta)
            let draft = try #require(c.guide.draft)
            let ticks = zip(c.guide.lineViews, [seam.first, seam.second]).map { view, id in
                view.mark.tickOffsets.map { ($0 * a[id]!.scale(seam.direction)!).rounded() }.sorted()
            }
            #expect(ticks[0] == ticks[1] && !ticks[0].isEmpty, "\(sample) \(ticks)")
            for (side, length) in [(EdgeMap.Side.first, draft.edges.firstLength), (.second, draft.edges.secondLength)] {
                let view = c.guide.lineViews[side == .first ? 0 : 1]
                #expect(view.mark.tickOffsets.allSatisfy { (0...CGFloat(length)).contains(CGFloat(draft.position(side)) + $0) })
            }
        }
    }

    // MARK: 通れる所

    /// 通れる所は、まだ合わせていなければ Mac の並びで接している長さ、合わせてあれば机の上で向かい合う長さ。
    @Test(arguments: Self.joined)
    func 通れる所は接している範囲と同じ(_ sample: Sample) throws {
        let a = sample.arrangement, frames = frames(a)
        for seam in MovePlanner.steps(a) {
            let edges = try #require(a.edges(of: seam)), p = try #require(MapPassage(seam, in: a, frames, isAligned: false)), c = edges.contact
            #expect(abs(p.first.upperBound - p.first.lowerBound - (c.end - c.start) * edges.firstScale) < 0.01)
            #expect(abs(p.second.upperBound - p.second.lowerBound - (c.end - c.start) * edges.secondScale) < 0.01)
            let q = try #require(MapPassage(seam, in: a, frames, isAligned: true)), f = frames[seam.first]!, g = frames[seam.second]!
            #expect(q.first == q.second)
            let both = seam.direction == .sideBySide ? (max(f.minY, g.minY), min(f.maxY, g.maxY)) : (max(f.minX, g.minX), min(f.maxX, g.maxX))
            #expect(q.first == both.0...both.1)
        }
    }

    // MARK: 角だけで触れている

    @Test func 角だけなら通れないと1行で伝え動かし方を示す() throws {
        let a = Sample.corner.arrangement, c = makeController(Sample.corner.port()), view = content(c)
        #expect(words(view).filter { !$0.isEmpty } == [t.noWay, t.align, t.correction, t.openAtLogin])
        #expect(all(view).compactMap { $0 as? ActionButton }.map(\.isEnabled) == [false], "合わせる境目が無い")
        #expect(MapPassage(Seam(first: Sample.left, second: Sample.right, direction: .sideBySide), in: a, frames(a), isAligned: false) == nil)
        // 図でも離れている。
        let f = frames(a)
        #expect(f[Sample.right]!.minX > f[Sample.left]!.maxX && f[Sample.right]!.minY > f[Sample.left]!.maxY)
        // 示した所へ動かすと、半分ほど接して、線を合わせられる。
        let hint = try #require(Rearranger.joining(a, fits: [:], gap: 20)), after = hint.option.arrangement, seam = try #require(after.seams.first)
        #expect(hint.moving == Sample.right && after.isConnected && !after.hasOverlap && MovePlanner.steps(after) == [seam])
        let contact = try #require(after.edges(of: seam)).contact
        #expect(contact.end - contact.start > 400)
        for sample in Self.joined { #expect(Rearranger.joining(sample.arrangement, fits: [:], gap: 20) == nil) }
    }

    @Test func 角だけの並びも図で動かせば線が出る() throws {
        let port = Sample.corner.port(), c = makeController(port), view = content(c), map = try #require(view.first(ArrangeMap.self))
        drag(map, Sample.right, to: Sample.left, 540, 150)
        map.letGo()
        #expect(port.read().arrangement?.isConnected == true && c.guide.state == .line)
        _ = view
    }

    // MARK: 斜めに置く

    /// 右下・左下・右上・左上のどこへでも、少しだけ接する段違いに置ける。
    @Test(arguments: [(1.0, 1.0), (-1, 1), (1, -1), (-1, -1)])
    func 図で斜めに置ける(_ to: (x: Double, y: Double)) throws {
        let port = Sample.two.port(), c = makeController(port), view = content(c), map = try #require(view.first(ArrangeMap.self))
        drag(map, Sample.right, to: Sample.left, 520 * to.x, 225 * to.y)
        let option = try #require(map.drag).option, a = option.arrangement, seam = try #require(a.seams.first), edges = try #require(a.edges(of: seam)), contact = edges.contact
        #expect(seam.direction == .sideBySide && (seam.second == Sample.right) == (to.x > 0))
        #expect(contact.end - contact.start > 100 && contact.end - contact.start < 540, "\(contact)")
        // 離す前から、収まる所と通れる所が図の中に見える。
        let frames = try #require(map.drag).frames
        #expect(frames.values.allSatisfy(map.bounds.contains) && MapPassage(seam, in: a, frames, isAligned: false) != nil)
        map.letGo()
        #expect(port.read().arrangement == a && c.guide.state == .line)
        _ = view
    }

    private func drag(_ map: ArrangeMap, _ id: DisplayID, to near: DisplayID, _ dx: Double, _ dy: Double) {
        let tile = map.tiles.first { $0.id == id }!, from = NSPoint(x: tile.frame.midX, y: tile.frame.midY)
        map.press(id, at: from)
        map.pull(to: NSPoint(x: from.x + MapDrag.slip, y: from.y))
        let drag = map.drag!, r = drag.rearranger.desk[near]!
        map.pull(to: drag.point(centeringAt: r.midX + dx, r.midY + dy))
    }
}
