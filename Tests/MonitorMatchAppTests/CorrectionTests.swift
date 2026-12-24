import AppKit
import Testing
@testable import MonitorMatchApp
@testable import MonitorMatchCore

/// 本物のカーソルの代わり。動きを渡すと、移した先を記録する。
@MainActor
final class FakePointer: PointerPort {
    private(set) var isListening = false
    private(set) var moves: [CursorPoint] = []
    var isHidden = false
    var refuses = false
    /// 移す命令は通るのに、カーソルは動かない。
    var ignores = false
    private var handler: ((PointerMove) -> Void)?
    private(set) var time = 0.0
    private var at = CursorPoint(x: 900, y: 500)
    var location: CursorPoint? { at }
    var handCount: Int { 0 }

    func start(_ handler: @escaping (PointerMove) -> Void) { isListening = true; self.handler = handler }
    func stop() { isListening = false; handler = nil }
    func move(to point: CursorPoint) -> Double? {
        if refuses { return nil }
        moves.append(point)
        if !ignores { at = point }
        return time
    }

    /// 動きは知らせずに、置くだけ。
    func put(_ point: CursorPoint, time: Double) { at = point; self.time = time }

    /// `from` に置いてから `to` へ動かす。
    func drag(from: CursorPoint, to: CursorPoint) {
        for (p, start) in [(CursorPoint(x: 900, y: 500), CursorPoint(x: 900, y: 500)), (from, from), (to, from)] {
            time += 1
            let moved = CursorPoint(x: p.x - start.x, y: p.y - start.y)
            at = p
            handler?(PointerMove(time: time, location: p, moved: moved))
        }
        // 移した後の、次の動き。
        time += 1
        handler?(PointerMove(time: time, location: at, moved: CursorPoint(x: 0, y: 0)))
    }

    /// 右の画面の上のほうから、左の画面へ越える。
    func cross() { drag(from: CursorPoint(x: 3, y: 60), to: CursorPoint(x: -3, y: 60)) }
}

@MainActor
@Suite struct CorrectionTests {
    let port = Sample.two.port()
    let pointer = FakePointer()
    let seam = Sample.two.arrangement.seams[0]

    private func fitted(_ defaults: MemoryDefaults = MemoryDefaults(), slide: Int = 30) throws -> AppController {
        let c = makeController(port, defaults, pointer: pointer)
        c.align()
        move(c, slide)
        return c
    }

    /// 窓の「カーソルの補正」や「自動で始める」。
    private func toggle(_ title: String, _ c: AppController) throws -> ActionSwitch {
        try #require(all(content(c)).compactMap { $0 as? ActionSwitch }.first { $0.accessibilityLabel() == title })
    }

    private func flip(_ title: String, _ c: AppController) throws {
        let part = try toggle(title, c)
        #expect(part.isEnabled)
        part.state = part.state == .on ? .off : .on
        part.sendAction(part.action, to: part.target)
    }

    private let correction = Texts(.ja).correction

    @Test func 離すと補正も始まる() throws {
        let c = makeController(port, pointer: pointer)
        #expect(!pointer.isListening)
        c.align()
        #expect(!pointer.isListening)
        move(c, 0)
        #expect(pointer.isListening)
        pointer.cross()
        #expect(pointer.moves.count == 1 && pointer.moves[0].x == -3)
        try press("完了", c.guide.card)
        #expect(pointer.isListening, "完了を押しても、アプリが動いている間は効く")
        #expect(c.page().corrects)
        c.applicationWillTerminate(Notification(name: NSApplication.willTerminateNotification))
        #expect(!pointer.isListening)
        _ = c
    }

    @Test func 線を動かしている間は止まる() throws {
        let c = try fitted()
        c.guide.grab()
        #expect(!pointer.isListening, "動かし直すとき")
        c.guide.release()
        #expect(pointer.isListening)
        c.align()
        #expect(c.guide.state == .line && !pointer.isListening)
        #expect(c.guide.handleKey(code: 53, shift: false))
        #expect(pointer.isListening)
    }

    @Test func 元に戻すと補正も戻る() throws {
        let c = try fitted()
        try press("元に戻す", c.guide.card)
        #expect(!pointer.isListening && c.memory.fits.isEmpty)
        // 2回目に合わせたものを取り消すと、1回目の結果に戻る。
        let again = try fitted()
        let first = again.memory.fits
        again.align()
        move(again, 60)
        move(again, 5)
        #expect(again.memory.fits != first)
        try press("元に戻す", again.guide.card)
        #expect(again.memory.fits == first && pointer.isListening)
    }

    @Test func 配置が変わらなかったときも窓から元に戻せる() throws {
        let c = try fitted(slide: 0)
        #expect(port.writes.isEmpty && pointer.isListening)
        try press("完了", c.guide.card)
        try press("元に戻す", content(c))
        #expect(aligned(c) == 0 && !pointer.isListening)
    }

    @Test func 動かさずにもう一度離しても戻る先は変わらない() throws {
        let c = try fitted()
        let first = c.memory.fits
        try press("完了", c.guide.card)
        c.align()
        move(c, 0)
        #expect(c.memory.fits == first && port.writes.count == 1)
        // 何も変えていないので、板の「元に戻す」は線を消すだけ。
        try press("元に戻す", c.guide.card)
        #expect(c.memory.fits == first && port.writes.count == 1 && c.page().canUndo)
        c.undo()
        #expect(port.read().arrangement == Sample.two.arrangement)
    }

    @Test func 窓で入切でき次に開いたときも覚えている() throws {
        let defaults = MemoryDefaults()
        let c = try fitted(defaults)
        try flip(correction, c)
        #expect(!pointer.isListening)
        #expect(!c.page().corrects && c.page().looks == [seam: .off], "切ったら、図の線もずれた所に描く")
        let next = makeController(port, defaults, pointer: pointer)
        next.screensChanged()
        #expect(!pointer.isListening)
        try flip(correction, next)
        #expect(pointer.isListening && aligned(next) == 1)
        // 切っていても、線を合わせ直せば始まる。
        try flip(correction, next)
        next.align()
        move(next, 0)
        #expect(pointer.isListening)
    }

    @Test func 次に開いたときも効き画面が変わったら止まり戻ったらまた始まる() throws {
        let defaults = MemoryDefaults()
        try press("完了", fitted(defaults).guide.card)
        let desk = try #require(port.read().arrangement)

        let c = makeController(port, defaults, pointer: pointer)
        c.guide.onChange()
        #expect(pointer.isListening)
        // 1台だけになった。
        port.replace(.blocked(.onlyOne))
        c.screensChanged()
        #expect(!pointer.isListening && c.page().blocked == .onlyOne)
        port.replace(.ready(desk))
        c.screensChanged()
        #expect(pointer.isListening)
        // 解像度が変わった。
        var other = desk
        other.displays[1].frame.width = 1920
        other.displays[1].frame.height = 1080
        other.displays[1].frame.x = -1920
        port.replace(.ready(other))
        c.screensChanged()
        #expect(!pointer.isListening && c.memory.fits.isEmpty)
        port.replace(.ready(desk))
        c.screensChanged()
        #expect(pointer.isListening)
        // 大きさを入れ直したら、測った値は使えない。
        c.setSize(32, for: Sample.left)
        #expect(!pointer.isListening && c.preferences.desks.isEmpty)
    }

    @Test func カーソルが隠れているときは移さない() throws {
        let c = try fitted()
        pointer.isHidden = true
        pointer.cross()
        #expect(pointer.moves.isEmpty)
        pointer.isHidden = false
        pointer.cross()
        #expect(pointer.moves.count == 1)
        _ = c
    }

    @Test(arguments: [true, false])
    func 移せないときは止めて合っていると言わない(refuses: Bool) throws {
        let c = try fitted()
        pointer.refuses = refuses
        pointer.ignores = !refuses
        for _ in 0..<3 { pointer.cross() }
        #expect(!pointer.isListening)
        #expect(!c.page().corrects && c.page().notice == .correctionFailed && aligned(c) == 0)
        pointer.refuses = false
        pointer.ignores = false
        try flip(correction, c)
        for _ in 0..<5 { pointer.cross() }
        #expect(pointer.isListening && pointer.moves.count >= 5 && c.page().notice == nil)
    }

    @Test func 自動で始めるは押したときだけ登録する() throws {
        let item = PretendLoginItem()
        let c = makeController(port, pointer: pointer, loginItem: item)
        c.align()
        move(c, 0)
        try press("完了", c.guide.card)
        #expect(item.state == .off)
        for expected in [LoginItemState.on, .off] {
            try flip(c.texts.openAtLogin, c)
            #expect(item.state == expected)
        }
    }

    @Test func 自動で始められなかったら文で伝える() throws {
        final class Refusing: LoginItem {
            let state = LoginItemState.off
            func set(_ on: Bool) {}
        }
        let c = makeController(port, loginItem: Refusing())
        try flip(c.texts.openAtLogin, c)
        #expect(!c.page().opensAtLogin && c.page().notice == .loginFailed)
        let waiting = makeController(port, loginItem: PretendLoginItem(.needsApproval))
        #expect(waiting.page().opensAtLogin && waiting.page().notice == .loginApproval)
    }

    @Test func 差が無い境目では始まらない() throws {
        let port = Sample.four.port(), c = makeController(port, pointer: pointer)
        c.align()
        move(c, 0)
        #expect(!pointer.isListening && c.guide.state == .placed)
        #expect(aligned(c) == 1)
    }

    @Test func 覚えた結果はほかの机と混ざらない() {
        let p = Preferences(MemoryDefaults()), m = FitMemory(store: p)
        let fit = EdgeFit(firstScale: 0.2, secondScale: 0.3, shift: 4)
        m.record(fit, for: seam)
        #expect(p.desks.isEmpty, "画面が無い間は覚えない")
        m.load(Sample.two.arrangement)
        m.record(fit, for: seam)
        m.load(Sample.three.arrangement)
        #expect(m.fits.isEmpty)
        m.record(EdgeFit(firstScale: 1, secondScale: 1, shift: 0), for: seam)
        m.load(Sample.two.arrangement)
        #expect(m.fits == [seam: fit] && p.desks.count == 2)
    }
}
