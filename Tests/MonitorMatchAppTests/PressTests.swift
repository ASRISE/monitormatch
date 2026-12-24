import AppKit
import Testing
@testable import MonitorMatchApp
@testable import MonitorMatchCore

/// 窓・板・線を、マウスの合図で押す。窓は完全に透明で、押したことは下へ通る。
@MainActor
@Suite(.serialized) struct PressTests {
    let t = Texts(.ja)

    private func opened(_ port: DemoDisplays = Sample.two.port(), _ defaults: MemoryDefaults = MemoryDefaults()) throws -> (c: AppController, window: NSWindow) {
        let c = makeController(port, defaults, windows: .invisible)
        c.open()
        return (c, try #require(c.window.window))
    }

    private func toggle(_ title: String, _ window: NSWindow) throws -> NSView {
        try #require(all(window.contentView!).first { $0 is ActionSwitch && $0.accessibilityLabel() == title })
    }

    private func button(_ title: String, _ view: NSView?) throws -> NSView {
        try #require(view.map(all)?.first { ($0 as? NSButton)?.title == title })
    }

    private func click(_ view: NSView, by move: NSSize = .zero, count: Int = 1, between: @escaping @MainActor () -> Void = {}) {
        #expect(PretendMouse.click(view, by: move, count: count, directly: true, between: between) != .lost, "合図が届いた")
    }

    // MARK: 押す

    @Test func ボタンと入切が1回で効く() throws {
        let (c, window) = try opened()
        defer { c.window.close() }
        click(try toggle(t.openAtLogin, window))
        #expect(c.loginItem.state == .on)
        click(try toggle(t.correction, window))
        #expect(c.preferences.correctionIsOff)
        click(try button(t.align, window.contentView))
        #expect(c.guide.state == .line && !c.window.isShown)
        click(try button(t.done, c.guide.card))
        #expect(c.guide.state == .idle && c.window.isShown && !c.preferences.correctionIsOff, "合わせたら、補正は入になる")
        click(try button(t.undo, c.window.window?.contentView))
        #expect(c.memory.fits.isEmpty)
    }

    /// 画面の知らせは、並びが変わらなくても届く（Dock が動いたときなど）。
    @Test func 押している途中で画面の知らせが来ても効く() throws {
        let port = Sample.two.port(), (c, window) = try opened(port)
        defer { c.window.close() }
        click(try toggle(t.openAtLogin, window)) { c.screensChanged() }
        #expect(c.loginItem.state == .on, "同じ並びのままの知らせ")
        // 並びが本当に変わったときも、押し終わるまで待ってから新しくする。
        click(try toggle(t.openAtLogin, window)) {
            port.replace(.ready(Sample.three.arrangement))
            c.screensChanged()
        }
        #expect(c.loginItem.state == .off)
        #expect(window.contentView?.first(ArrangeMap.self)?.tiles.count == 3)
    }

    @Test(arguments: [Sample.two, .stacked, .three, .side, .five])
    func 図を少しぶれて押しただけでは並びは変わらない(_ sample: Sample) throws {
        let port = sample.port(), (c, window) = try opened(port)
        defer { c.window.close() }
        for i in 0..<sample.arrangement.displays.count {
            for move in [NSSize(width: 7, height: 0), NSSize(width: 0, height: -7), NSSize(width: -5, height: 5)] {
                let tile = try #require(window.contentView?.first(ArrangeMap.self)).tiles[i]
                click(tile, by: move)
                #expect(port.writes.isEmpty && c.window.isShown && c.prompt == nil, "\(tile.name) \(move)")
            }
        }
    }

    @Test func 図の画面をダブルクリックすると大きさを聞く() throws {
        let (c, window) = try opened()
        defer { c.window.close() }
        let tile = try #require(window.contentView?.first(ArrangeMap.self)).tiles[1]
        click(tile, count: 2)
        #expect(c.prompt?.alert.messageText == t.askSize("Mobile 18"))
    }

    // MARK: 閉じる

    /// 赤いボタンと ⌘W の知らせ。本物の押しは `--check` で確かめる。
    private func close(_ c: AppController) { c.window.window.map { _ = c.window.windowShouldClose($0) } }

    @Test func 閉じても補正は続き初めてのときだけ伝える() throws {
        let port = Sample.two.port(), defaults = MemoryDefaults(), pointer = FakePointer()
        let c = makeController(port, defaults, pointer: pointer, windows: .invisible)
        c.open()
        // 補正が動いていなければ、何も言わずに閉じる。
        close(c)
        #expect(!c.window.isShown && c.prompt == nil && !c.preferences.knowsClosing)
        c.open()
        c.align()
        move(c, 30)
        c.guide.confirm()
        #expect(c.page().canUndo)
        close(c)
        #expect(c.window.isShown && c.prompt?.alert.messageText == t.closingTitle)
        c.prompt?.finish(true)
        #expect(!c.window.isShown && c.prompt == nil && pointer.isListening)
        // もう一度開くと必ず出る。次からは伝えない。「元に戻す」は直後だけ。
        c.open()
        #expect(c.window.isShown && !c.page().canUndo && aligned(c) == 1)
        close(c)
        #expect(!c.window.isShown && c.prompt == nil && pointer.isListening)
    }

    @Test func 窓は主画面の真ん中に出て中身が変わっても上の端は動かない() throws {
        let screen = NSRect(x: 100, y: -50, width: 1512, height: 982)
        #expect(MainWindow.middle(of: screen, NSSize(width: 440, height: 400)) == NSPoint(x: 636, y: 241))
        let port = Sample.two.port(), (c, window) = try opened(port)
        defer { c.window.close() }
        let top = window.frame.maxY
        c.loginItem.set(true)
        (c.loginItem as! PretendLoginItem).state = .needsApproval
        c.screensChanged()
        #expect(words(window.contentView).contains(t.notice(.loginApproval)) && window.frame.maxY == top)
    }

    @Test func ふつうの窓で標準のボタンが働く() throws {
        let (c, window) = try opened()
        defer { c.window.close() }
        #expect(window.styleMask.isSuperset(of: [.titled, .closable]) && window.level == .normal && window.title == "Monitor Match")
        let controls = all(window.contentView!).compactMap { $0 as? NSControl }.filter { $0 is NSButton || $0 is NSSwitch }
        #expect(controls.count == 3 && controls.allSatisfy { !$0.refusesFirstResponder })
        #expect(window.defaultButtonCell?.title == t.align)
    }

    // MARK: 画面をつないだとき

    private func connected(_ defaults: MemoryDefaults = MemoryDefaults()) -> (AppController, DemoDisplays) {
        let port = DemoDisplays(.blocked(.onlyOne)), c = makeController(port, defaults, windows: .invisible)
        port.replace(.ready(Sample.two.arrangement))
        c.screensChanged()
        #expect(!c.window.isShown, "落ち着くまでは出さない")
        c.settled()
        return (c, port)
    }

    @Test func つないだら窓を出し閉じるまで残す() throws {
        let (c, _) = connected()
        #expect(c.window.isShown && c.window.isUntouched && c.guide.state == .idle, "いきなり線の画面にはしない")
        c.window.pass(60, pointer: .zero)
        #expect(c.window.isShown, "時間がたっても残る")
        c.settled()
        #expect(c.openings == 1, "1回だけ")
        // 押したら、そこからはふつうの窓。
        let window = try #require(c.window.window)
        click(try toggle(t.openAtLogin, window))
        #expect(c.loginItem.state == .on && !c.window.isUntouched)
        c.window.close()
    }

    @Test func 前に合わせた組なら5秒で消えカーソルが上にある間は消えない() throws {
        let defaults = MemoryDefaults(), before = makeController(Sample.two.port(), defaults)
        before.align()
        move(before, 30)
        let (c, _) = connected(defaults), window = try #require(c.window.window)
        #expect(aligned(c) == 1)
        c.window.pass(4, pointer: .zero)
        #expect(c.window.isShown)
        c.window.pass(30, pointer: NSPoint(x: window.frame.midX, y: window.frame.midY))
        c.window.pass(1.5, pointer: .zero)
        #expect(c.window.isShown, "離れた後も少し残る")
        c.window.pass(1, pointer: .zero)
        #expect(!c.window.isShown && c.corrector.crossing != nil)
    }

    @Test func 出した窓はまた画面が抜けたら片付ける() {
        let (c, port) = connected()
        port.replace(.blocked(.onlyOne))
        c.screensChanged()
        c.settled()
        #expect(!c.window.isShown)
    }

    @Test func 自分で並べ替えたときと線の画面の途中では出さない() {
        let port = Sample.two.port(), c = makeController(port, windows: .invisible)
        port.replace(.ready(Sample.two.arrangement.moving([Sample.left], by: 40, along: .sideBySide)))
        c.screensChanged()
        c.settled()
        #expect(!c.window.isShown)
        let other = Sample.two.port(), busy = makeController(other)
        busy.align()
        other.replace(.ready(Sample.three.arrangement))
        busy.settled()
        #expect(busy.openings == 0 && busy.guide.state == .line)
    }
}
