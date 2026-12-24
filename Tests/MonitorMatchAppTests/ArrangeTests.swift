import AppKit
import Testing
@testable import MonitorMatchApp
@testable import MonitorMatchCore

/// 書き込みを断る・直す Mac の偽物。
private final class StubbornMac: DisplayPort {
    struct Refusal: Error {}
    var now: DisplayReading
    var writes = 0
    /// 書かれた位置を受け取り、実際に置く並びを返す。nil なら断る。
    var accept: ((Arrangement) -> Arrangement?)
    init(_ a: Arrangement, accept: @escaping (Arrangement) -> Arrangement?) { now = .ready(a); self.accept = accept }
    func read() -> DisplayReading { now }
    func reportedSize(of id: DisplayID) -> SizeMM? { now.arrangement?[id]?.size }
    func write(_ origins: [DisplayID: GridPoint]) throws {
        writes += 1
        var a = now.arrangement!
        for i in a.displays.indices { a.displays[i].frame.x = origins[a.displays[i].id]!.x; a.displays[i].frame.y = origins[a.displays[i].id]!.y }
        guard let put = accept(a) else { throw Refusal() }
        now = .ready(put)
    }
}

/// 図で画面をつかんで並べ替えるところから、続けて線を合わせ、元に戻すまで。
@MainActor
@Suite struct ArrangeTests {
    let t = Texts(.ja)
    let left = Sample.left, right = Sample.right, below = Sample.below

    /// 図を取り出す。図は、中身を持っておかないと消えるので、一緒に返す。
    private func open(_ c: AppController) throws -> (view: NSView, map: ArrangeMap) {
        let view = content(c)
        return (view, try #require(view.first(ArrangeMap.self)))
    }

    /// `id` をつかんで、`near` の真ん中から (dx, dy) mm の所へ持っていく。
    private func pull(_ map: ArrangeMap, _ id: DisplayID, to near: DisplayID, _ dx: Double, _ dy: Double) throws {
        let tile = try #require(map.tiles.first { $0.id == id }), from = NSPoint(x: tile.frame.midX, y: tile.frame.midY)
        map.press(id, at: from)
        map.pull(to: NSPoint(x: from.x + MapDrag.slip, y: from.y))
        let drag = try #require(map.drag), r = drag.rearranger.desk[near]!
        map.pull(to: drag.point(centeringAt: r.midX + dx, r.midY + dy))
    }

    /// 案内を最後まで進める。
    private func finishGuide(_ c: AppController) {
        for _ in 0..<12 where c.guide.state != .idle { move(c, 5); c.guide.confirm() }
    }

    // MARK: 並べ替え

    @Test func つかんで離すと並べ替わり新しい境目の線が出て1回で戻る() throws {
        let port = Sample.two.port(), before = Sample.two.arrangement, c = makeController(port)
        c.align()
        move(c, 12)
        c.guide.confirm()
        let first = try #require(port.read().arrangement), fits = c.memory.fits, writes = port.writes.count

        let (view, map) = try open(c)
        try pull(map, left, to: right, 500, 0)
        #expect(port.writes.count == writes, "動かしている間は書かない")
        map.letGo()
        _ = view
        let after = try #require(port.read().arrangement), new = Seam(first: right, second: left, direction: .sideBySide)
        #expect(after.seams == [new] && after.main?.id == right && port.writes.count == writes + 1)
        #expect(c.guide.state == .line && c.guide.steps == [new])
        move(c, 20)
        c.guide.confirm()
        #expect(c.guide.state == .idle && c.page().looks == [new: .aligned])

        // 線を合わせた後でも、1回で並べ替える前に戻る。前に合わせた値も戻る。
        try press(t.undo, content(c))
        #expect(port.read().arrangement == first && first != before)
        #expect(c.memory.fits == fits && aligned(c) == 1 && !c.page().canUndo)
    }

    @Test func 並べ替えた後の線の板からも並べ替える前に戻る() throws {
        let port = Sample.two.port(), c = makeController(port), (view, map) = try open(c)
        try pull(map, left, to: right, 500, 0)
        map.letGo()
        _ = view
        #expect(c.guide.state == .line)
        try press(t.undo, c.guide.card)
        #expect(c.guide.state == .idle && port.read().arrangement == Sample.two.arrangement && !c.page().canUndo)
    }

    @Test func 前に合わせたことのある並びに戻せば線は出ない() throws {
        let port = Sample.two.port(), c = makeController(port)
        c.align()
        move(c, 12)
        c.guide.confirm()
        let first = port.read().arrangement
        var (view, map) = try open(c)
        try pull(map, left, to: right, 500, 0)
        map.letGo()
        c.guide.close()
        #expect(aligned(c) == 0)
        (view, map) = try open(c)
        try pull(map, left, to: right, -500, -30)
        map.letGo()
        _ = view
        #expect(c.guide.state == .idle && aligned(c) == 1)
        #expect(port.read().arrangement == first, "覚えた段差に戻る")
    }

    @Test func 元の場所で離したら何も書かない() throws {
        let port = Sample.two.port(), c = makeController(port), (view, map) = try open(c), tile = map.tiles[0]
        map.press(tile.id, at: NSPoint(x: 50, y: 50))
        #expect(!map.isDragging, "押しただけでは動かし始めない")
        map.letGo()
        try pull(map, left, to: left, 10, 8)
        map.letGo()
        _ = view
        #expect(port.writes.isEmpty && c.guide.state == .idle && !map.isDragging)
    }

    @Test func 動かしていない境目の補正は残る() throws {
        let port = Sample.three.port(), c = makeController(port)
        c.align()
        finishGuide(c)
        let kept = Seam(first: left, second: right, direction: .sideBySide), fit = c.memory.fits[kept], offset = port.read().arrangement!.offset(of: kept)
        let (view, map) = try open(c)
        // 下のノートを、右の画面の右へ。
        try pull(map, below, to: right, 370, 0)
        map.letGo()
        _ = view
        #expect(c.guide.steps == [Seam(first: right, second: below, direction: .sideBySide)])
        #expect(c.memory.fits[kept] == fit && port.read().arrangement!.offset(of: kept) == offset)
        c.guide.close()
        #expect(c.corrector.crossing?.maps.keys.contains(kept) == true, "線を合わせずに閉じても、補正は続く")
        #expect(aligned(c) == 1)
    }

    // MARK: うまくいかないとき

    @Test func Macが断ったら並びはそのままで文で知らせる() throws {
        let before = Sample.two.arrangement
        // 断る Mac と、黙って何もしない Mac。
        for accept in [{ _ in nil }, { _ in before }] as [(Arrangement) -> Arrangement?] {
            let port = StubbornMac(before, accept: accept), c = makeController(port), (view, map) = try open(c)
            try pull(map, left, to: right, 500, 0)
            map.letGo()
            _ = view
            #expect(port.writes == 1 && port.read().arrangement == before && c.guide.state == .idle)
            #expect(words(content(c)).contains(t.notice(.refused)) && !c.page().canUndo)
        }
    }

    @Test func Macが直した位置を読み直して続ける() throws {
        let port = StubbornMac(Sample.two.arrangement) { a in
            var a = a
            for i in a.displays.indices where a.displays[i].id == Sample.left { a.displays[i].frame.y += 7 }
            return a
        }
        let c = makeController(port), (view, map) = try open(c)
        try pull(map, left, to: right, 500, 0)
        map.letGo()
        _ = view
        #expect(c.guide.state == .line && c.guide.draft?.edges.offset == port.read().arrangement!.offset(of: c.guide.steps[0]))
    }

    @Test func 並べ替えた後にMacが位置を直しても線は続く() throws {
        let port = Sample.two.port(), c = makeController(port), (view, map) = try open(c)
        try pull(map, left, to: right, 500, 0)
        map.letGo()
        _ = view
        var fixed = try #require(port.read().arrangement)
        for i in fixed.displays.indices where fixed.displays[i].id == left { fixed.displays[i].frame.y -= 9 }
        port.replace(.ready(fixed))
        c.screensChanged()
        #expect(c.guide.state == .line && c.guide.draft?.edges.offset == fixed.offset(of: c.guide.steps[0]))
        // 動かし始めた後に変わったときは、今までどおり止まって知らせる。
        c.guide.grab()
        port.replace(.ready(Sample.two.arrangement))
        c.screensChanged()
        #expect(c.guide.state == .idle && c.page().notice == .interrupted)
    }

    @Test func つかんでいる途中で画面が抜けたらやめて知らせる() throws {
        let port = Sample.three.port(), c = makeController(port), (view, map) = try open(c)
        try pull(map, below, to: right, 370, 0)
        var fewer = Sample.three.arrangement
        fewer.displays.removeAll { $0.id == below }
        port.replace(.ready(fewer))
        c.screensChanged()
        #expect(!map.isDragging)
        map.letGo()
        _ = view
        #expect(port.writes.isEmpty && c.page().notice == .interrupted)
        // 知らせより先に離したときも、書かない。
        let late = Sample.three.port(), d = makeController(late), (other, second) = try open(d)
        try pull(second, below, to: right, 370, 0)
        late.replace(.ready(fewer))
        second.letGo()
        _ = other
        #expect(late.writes.isEmpty && d.page().notice == .interrupted)
    }

    // MARK: キーと読み上げ

    @Test func 矢印キーで選びReturnで決める() throws {
        let port = Sample.two.port(), c = makeController(port), (view, map) = try open(c)
        #expect(map.key(124, on: left) && map.isDragging && port.writes.isEmpty)
        #expect(map.describe(try #require(map.drag).option) == "Mobile 18 の右")
        #expect(map.key(53, on: left) && !map.isDragging, "Esc でやめる")
        #expect(!map.key(53, on: left), "動かしていなければ、Esc は受け取らない")
        #expect(!map.key(36, on: left), "選んでいなければ、Return は受け取らない")
        _ = map.key(126, on: left)
        #expect(map.describe(try #require(map.drag).option) == "Mobile 18 の上")
        #expect(map.key(36, on: left))
        #expect(port.writes.count == 1 && c.guide.steps == [Seam(first: left, second: right, direction: .stacked)])
        _ = view
    }

    @Test func 読み上げの操作でも動く() throws {
        let port = Sample.three.port(), c = makeController(port), (view, map) = try open(c)
        #expect(map.tiles.map(\.id) == [left, right, below], "左から右、上から下の順に読む")
        let tile = map.tiles[2], actions = try #require(tile.accessibilityCustomActions())
        #expect(tile.accessibilityLabel() == "MacBook Pro" && actions.map(\.name) == [t.moveLeft, t.moveRight, t.moveUp, t.moveDown, t.enterSize])
        #expect(actions[1].handler?() == true)
        #expect(port.writes.count == 1 && port.read().arrangement!.seams.contains { $0.contains(below) && $0.direction == .sideBySide })
        #expect(actions[4].handler?() == true && c.prompt?.alert.messageText == t.askSize("MacBook Pro"))
        _ = view
    }

    // MARK: 図

    /// どの並びのどの画面をつかんでも、カーソルはつかんだ画面の上に残り、行き先は図の中に見える。
    @Test(arguments: [Sample.two, .stacked, .three, .row, .four, .side, .five])
    func つかんだ画面はカーソルの下にあり行き先は図に収まる(_ sample: Sample) throws {
        let c = makeController(sample.port()), a = sample.arrangement
        for d in a.displays {
            let (view, map) = try open(c)
            let tile = try #require(map.tiles.first { $0.id == d.id }), from = NSPoint(x: tile.frame.midX, y: tile.frame.midY)
            map.press(d.id, at: from)
            map.pull(to: NSPoint(x: from.x + MapDrag.slip, y: from.y))
            let ghost = try #require(map.drag?.ghost)
            #expect(ghost.insetBy(dx: -MapDrag.slip - 1, dy: -1).contains(from), "\(d.id) \(ghost) \(from)")
            let size = map.bounds.size
            for x in stride(from: 0, through: size.width, by: size.width / 8) {
                for y in stride(from: 0, through: size.height, by: size.height / 8) {
                    map.pull(to: NSPoint(x: x, y: y))
                    let drag = try #require(map.drag), slot = try #require(drag.frames[d.id])
                    #expect(slot.minX >= 0 && slot.minY >= 0 && slot.maxX <= size.width && slot.maxY <= size.height, "\(sample) \(d.id) (\(x), \(y)) \(slot) \(size)")
                }
            }
            map.cancel()
            _ = view
        }
    }

    /// つかんでも離しても、図の画面の大きさは変わらない。つかんだだけなら、場所も変わらない。
    @Test(arguments: [Sample.two, .stacked, .three, .row, .four, .side, .five])
    func つかんでも離しても図の大きさは変わらない(_ sample: Sample) throws {
        for d in sample.arrangement.displays {
            let port = sample.port(), c = makeController(port), (view, map) = try open(c)
            let before = Dictionary(uniqueKeysWithValues: map.tiles.map { ($0.id, $0.frame) }), from = NSPoint(x: before[d.id]!.midX, y: before[d.id]!.midY)
            func isSame(_ a: [DisplayID: NSRect], placed: Bool) -> Bool {
                a.count == before.count && a.allSatisfy { id, r in
                    let b = before[id]!
                    return abs(r.width - b.width) < 0.01 && abs(r.height - b.height) < 0.01 && (!placed || hypot(r.minX - b.minX, r.minY - b.minY) < 0.01)
                }
            }
            map.press(d.id, at: from)
            map.pull(to: NSPoint(x: from.x + MapDrag.slip, y: from.y))
            #expect(isSame(try #require(map.drag).frames.filter { $0.key != d.id }.merging([d.id: before[d.id]!]) { a, _ in a }, placed: true), "\(sample) \(d.id)")
            for to in [NSPoint(x: 0, y: 0), NSPoint(x: map.bounds.maxX, y: map.bounds.midY), NSPoint(x: map.bounds.midX, y: map.bounds.maxY)] {
                map.pull(to: to)
                #expect(isSame(try #require(map.drag).frames, placed: false))
            }
            map.letGo()
            c.guide.close()
            let (after, next) = try open(c)
            #expect(isSame(Dictionary(uniqueKeysWithValues: next.tiles.map { ($0.id, $0.frame) }), placed: false), "\(sample) \(d.id) 離した後")
            #expect(after.frame.size == view.frame.size || c.page().canUndo)
        }
    }

    /// 小さい画面でもつかみやすい大きさ。いちばん小さいのは、11インチのタブレット。
    @Test func 二台と三台では小さい画面も大きく出る() throws {
        for sample in [Sample.two, .three, .row] {
            let (view, map) = try open(makeController(sample.port()))
            for tile in map.tiles { #expect(tile.frame.width >= 90 && tile.frame.height >= 64, "\(sample) \(tile.name) \(tile.frame.size)") }
            #expect(view.frame.width <= 640)
        }
    }

    /// 画面のどこを押しても、すき間を押しても、つかめる。離れた所ではつかまない。
    @Test func 画面のどこでもすき間でもつかめる() throws {
        let (view, map) = try open(makeController(Sample.row.port()))
        func hit(_ x: CGFloat, _ y: CGFloat) -> DisplayID? { (map.hitTest(map.convert(NSPoint(x: x, y: y), to: map.superview)) as? ScreenTile)?.id }
        for tile in map.tiles {
            let r = tile.frame
            for x in stride(from: r.minX + 1, to: r.maxX, by: 9) { for y in stride(from: r.minY + 1, to: r.maxY, by: 9) { #expect(hit(x, y) == tile.id) } }
        }
        let (a, b, last) = (map.tiles[0].frame, map.tiles[1].frame, map.tiles[2].frame)
        #expect(b.minX - a.maxX > 4)
        #expect(hit(a.maxX + 1, b.midY) == map.tiles[0].id && hit(b.minX - 1, b.midY) == map.tiles[1].id)
        #expect(hit(last.midX, last.maxY + 11) == map.tiles[2].id && hit(last.midX, last.maxY + 14) == nil)
        map.hover(at: NSPoint(x: last.midX, y: last.midY))
        #expect(map.hovered === map.tiles[2])
        map.hover(at: nil)
        #expect(map.hovered == nil)
        _ = view
    }

    /// いちばん端の画面のさらに外側へも、カーソルを窓の外まで出さずに置ける。
    @Test func 端の外側へも窓の中で動かして置ける() throws {
        let port = Sample.row.port(), (view, map) = try open(makeController(port))
        let from = map.tiles[0].frame
        map.press(left, at: NSPoint(x: from.midX, y: from.midY))
        map.pull(to: NSPoint(x: map.bounds.maxX - 40, y: from.midY))
        #expect(map.describe(try #require(map.drag).option) == "Tablet 11 の右")
        _ = view
    }

    /// 本物と同じ、マウスの知らせでも動く。
    @Test func マウスでつかんで離す() throws {
        let port = Sample.two.port(), c = makeController(port), (view, map) = try open(c)
        let window = NSWindow(contentRect: view.frame, styleMask: .borderless, backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView = view
        let tile = try #require(map.tiles.first { $0.id == left })
        func send(_ type: NSEvent.EventType, _ p: NSPoint) -> NSEvent {
            NSEvent.mouseEvent(with: type, location: map.convert(p, to: nil), modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        }
        let from = NSPoint(x: tile.frame.midX, y: tile.frame.midY)
        #expect(map.hitTest(map.convert(from, to: map.superview)) === tile)
        tile.mouseDown(with: send(.leftMouseDown, from))
        for i in 1...30 { tile.mouseDragged(with: send(.leftMouseDragged, NSPoint(x: from.x + CGFloat(i) * 12, y: from.y))) }
        #expect(map.isDragging)
        tile.mouseUp(with: send(.leftMouseUp, NSPoint(x: from.x + 360, y: from.y)))
        #expect(port.read().arrangement!.seams == [Seam(first: right, second: left, direction: .sideBySide)])
    }
}
