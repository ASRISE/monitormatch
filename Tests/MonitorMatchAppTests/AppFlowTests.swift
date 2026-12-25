import AppKit
import Testing
@testable import MonitorMatchApp
@testable import MonitorMatchCore

@MainActor
func makeController(_ port: DisplayPort, _ defaults: MemoryDefaults = MemoryDefaults(), language: Language = .ja, pointer: PointerPort? = nil, eyes: PointerPort? = nil,
                    loginItem: LoginItem? = nil, windows: WindowMode = .none) -> AppController {
    _ = NSApplication.shared // 無いと、ボタンを押しても動作が届かない
    let c = AppController(port: port, preferences: Preferences(defaults, language: language), pointer: pointer ?? StillPointer(), eyes: eyes,
                          loginItem: loginItem ?? PretendLoginItem(), windows: windows)
    c.guide.pointer = { nil } // この Mac のカーソルの場所に左右されないように
    return c
}

/// 線を動かして離す。
@MainActor
func move(_ c: AppController, _ delta: Int, _ side: EdgeMap.Side = .first) {
    c.guide.slide(side, delta)
    c.guide.release()
}

/// 窓の中身。
@MainActor
func content(_ c: AppController) -> NSView { c.view(c.page()) }

/// 合わせる境目のうち、合っている数。
@MainActor
func aligned(_ c: AppController) -> Int { c.page().looks.values.filter { $0 == .aligned }.count }

/// 出ている文とボタンの名前。
@MainActor
func words(_ view: NSView?) -> [String] {
    view.map(all)?.filter { !$0.isHiddenOrHasHiddenAncestor }.compactMap { ($0 as? NSButton)?.title ?? ($0 as? NSTextField)?.stringValue } ?? []
}

@MainActor
func all(_ v: NSView) -> [NSView] { [v] + v.subviews.flatMap(all) }

/// 出ているボタンを、名前で押す。
@MainActor
func press(_ title: String, _ view: NSView?) throws {
    let view = try #require(view)
    let button = all(view).compactMap { $0 as? NSButton }.first { $0.title == title }
    let found = try #require(button, "\(title) が無い")
    #expect(found.isEnabled)
    // performClick は押した見た目のために少し待つ。その間に並行のほかのテストが割り込むので、動作だけを送る。
    found.sendAction(found.action, to: found.target)
}

/// 窓は1つも出さずに、流れを初めから終わりまで動かす。書き込みは偽物に届く。
@MainActor
@Suite struct AppFlowTests {
    let port = Sample.two.port()
    let before = Sample.two.arrangement
    let t = Texts(.ja)

    @Test func 開くと必ず窓が出て線で合わせると窓に戻る() throws {
        let c = makeController(port)
        c.open()
        #expect(c.guide.state == .idle && c.openings == 1, "いきなり線は出さない")
        try press(t.align, content(c))
        #expect(c.guide.state == .line && words(c.guide.card) == [t.connect, t.undo, t.done])
        c.guide.slide(.first, 30)
        #expect(port.writes.isEmpty, "動かしている間は書かない")
        c.guide.release()
        #expect(c.guide.state == .placed && port.writes.count == 1)
        #expect(port.read().arrangement!.origins != before.origins)
        #expect(words(c.guide.card) == [t.connect, t.connectEnds, t.undo, t.done], "離しても、ボタンは変わらない。端の線の1行だけが増える")
        try press(t.done, c.guide.card)
        #expect(c.guide.state == .idle && c.guide.card == nil && c.guide.lineViews.isEmpty)
        #expect(c.openings == 2 && aligned(c) == 1)
    }

    /// 2台の人に見せるのは、これだけ。
    @Test func 窓にあるのは図と状態の1行とボタン1つと入切2つだけ() throws {
        let c = makeController(port)
        func shown() -> [String] { words(content(c)).filter { !$0.isEmpty } }
        #expect(shown() == [t.status(0, of: 1), t.align, t.correction, t.openAtLogin])
        #expect(all(content(c)).filter { $0 is NSSwitch }.count == 2 && content(c).first(ArrangeMap.self) != nil)
        c.align()
        move(c, 30)
        try press(t.done, c.guide.card)
        #expect(shown() == [t.status(1, of: 1), t.undo, t.align, t.correction, t.openAtLogin], "合わせた直後だけ、元に戻すが増える")
        try press(t.undo, content(c))
        #expect(shown() == [t.status(0, of: 1), t.align, t.correction, t.openAtLogin])
    }

    @Test func 状態の1行が進み具合に合わせて変わる() throws {
        let c = makeController(Sample.row.port())
        func line() -> String? { words(content(c)).first { !$0.isEmpty } }
        #expect(line() == "まだ合わせていません")
        c.align()
        move(c, 30)
        #expect(c.guide.handleKey(code: 53, shift: false))
        #expect(line() == "あと1か所です")
        c.align()
        move(c, 30)
        c.guide.confirm()
        #expect(c.guide.state == .idle && line() == "合わせ済みです")
        c.setCorrection(false)
        #expect(line() == t.correctionStopped, "補正で直していた境目があるので、切ると合わせ済みとは言わない")
    }

    @Test func 三台以上では板にどの2台の線かを書く() throws {
        let c = makeController(Sample.row.port())
        c.align()
        #expect(words(c.guide.card).first == t.between("Desk 27", "Mobile 18"))
        c.guide.confirm()
        #expect(c.guide.state == .line)
        c.guide.confirm()
        #expect(c.guide.index == 1 || c.guide.state == .idle)
    }

    /// 合わせ直すときは、前に同じ高さだった所から始まる。動かさずに終えても、前の結果は変わらない。
    @Test func 合わせ直しても動かさなければ前の結果のまま() throws {
        let c = makeController(port)
        c.align()
        move(c, 200)
        c.guide.confirm()
        let fits = c.memory.fits, now = port.read().arrangement, writes = port.writes.count
        c.align()
        let fit = try #require(fits.values.first), line = try #require(c.guide.draft?.line)
        #expect(abs(fit.secondPosition(forFirst: Double(line.first)) - Double(line.second)) <= 0.5)
        c.guide.confirm()
        #expect(c.guide.state == .idle && c.memory.fits == fits && port.read().arrangement == now && port.writes.count == writes)
    }

    @Test func 画面が1台のときは窓でそう伝える() {
        port.replace(.blocked(.onlyOne))
        let c = makeController(port)
        c.open()
        #expect(c.guide.state == .idle && c.openings == 1)
        #expect(words(content(c)).contains(t.blockedTitle(.onlyOne)))
        #expect(all(content(c)).compactMap { $0 as? ActionButton }.map(\.isEnabled) == [false])
    }

    // MARK: 両方の線

    @Test func どちらの線も動きもう片方は動かない() {
        let c = makeController(port)
        c.align()
        #expect(c.guide.lineViews.map(\.position) == [644, 540])
        c.guide.slide(.second, -40)
        #expect(c.guide.lineViews.map(\.position) == [644, 500])
        c.guide.slide(.first, 16)
        #expect(c.guide.lineViews.map(\.position) == [660, 500])
        c.guide.release()
        // 離したときの2本の位置が、同じ高さになる。
        let fit = c.memory.fits[before.seams[0]]!
        #expect(abs(660 * fit.firstScale - 500 * fit.secondScale - fit.shift) < 0.001)
        #expect(c.guide.lineViews.map(\.position) == [660, 500], "反映しても、線は手を離した所のまま")
        #expect(port.writes.count == 1)
    }

    @Test func どちらの線もどこをつかんでも動く() throws {
        let c = makeController(port)
        c.align()
        for (i, view) in c.guide.lineViews.enumerated() {
            let window = NSWindow(contentRect: view.frame, styleMask: .borderless, backing: .buffered, defer: true)
            window.isReleasedWhenClosed = false
            window.contentView = view
            func event(_ type: NSEvent.EventType, _ x: CGFloat, _ y: CGFloat) -> NSEvent {
                NSEvent.mouseEvent(with: type, location: NSPoint(x: x, y: view.bounds.height - y), modifierFlags: [], timestamp: 0,
                                   windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
            }
            let other = c.guide.lineViews[1 - i].position
            for x in [3, view.bounds.midX, view.bounds.maxX - 3] {
                for off in [-20, 0, 20] as [CGFloat] {
                    let from = view.position, y = CGFloat(from) + off
                    view.mouseDown(with: event(.leftMouseDown, x, y))
                    #expect(c.guide.isSliding, "\(x) \(off)")
                    view.mouseDragged(with: event(.leftMouseDragged, x, y + 40))
                    view.mouseDragged(with: event(.leftMouseDragged, x + 9, y + 7))
                    view.mouseUp(with: event(.leftMouseUp, x + 9, y + 7))
                    view.mouseDragged(with: event(.leftMouseDragged, x, y + 300))
                    #expect(view.position == from + 7 && c.guide.lineViews[1 - i].position == other && c.guide.state == .placed)
                }
            }
            // 線から離れた所では、何も起きない。
            let from = view.position
            view.mouseDown(with: event(.leftMouseDown, 200, CGFloat(from) + 60))
            view.mouseDragged(with: event(.leftMouseDragged, 200, CGFloat(from) + 90))
            view.mouseUp(with: event(.leftMouseUp, 200, CGFloat(from) + 90))
            #expect(view.position == from && !c.guide.isSliding)
        }
    }

    @Test func 矢印キーはカーソルのある画面の線を動かす() {
        let c = makeController(port)
        c.align()
        c.guide.pointer = { CursorPoint(x: 500, y: 500) } // 右の画面
        #expect(c.guide.handleKey(code: 125, shift: true))  // ↓ を Shift と一緒に
        #expect(c.guide.handleKey(code: 126, shift: false)) // ↑
        #expect(c.guide.lineViews.map(\.position) == [644, 549])
        c.guide.pointer = { CursorPoint(x: -500, y: 500) } // 左の画面
        #expect(c.guide.handleKey(code: 126, shift: false))
        #expect(c.guide.lineViews.map(\.position) == [643, 549])
        #expect(!c.guide.handleKey(code: 123, shift: false), "左右のキーは使わない")
        #expect(port.writes.isEmpty && c.guide.isSliding)
        // 待たずに Return を押しても、動かした所で決まる。
        #expect(c.guide.handleKey(code: 36, shift: false))
        #expect(c.guide.state == .idle && port.writes.count == 1)
    }

    /// 1ポイントの大きさが違う2台でも、線は机の上で同じ太さ。
    @Test func 線の太さは机の上でそろう() throws {
        let c = makeController(port)
        c.align()
        let scales = [before[Sample.left]!, before[Sample.right]!].map { CGFloat($0.scale(.sideBySide)!) }
        let mm = zip(c.guide.lineViews, scales).map { $0.mark.core.frame.height * $1 }
        #expect(abs(scales[0] - scales[1]) > 0.01)
        #expect(mm.allSatisfy { abs($0 - LineSize.core) < 0.001 })
    }

    // MARK: 終わる・戻す

    @Test func 動かし直した分はまとめて1回で戻る() throws {
        let c = makeController(port)
        c.align()
        for (delta, side) in [(30, .first), (-12, .second), (5, .first)] as [(Int, EdgeMap.Side)] { move(c, delta, side) }
        #expect(c.guide.state == .placed && port.writes.count == 3)
        #expect(c.guide.draft?.line == LinePair(first: 679, second: 528))
        try press(t.undo, c.guide.card)
        #expect(port.read().arrangement == before && c.memory.fits.isEmpty)
        #expect(c.guide.state == .idle && c.openings == 1 && !c.page().canUndo, "戻したら、窓に戻る")
    }

    @Test func 何も変えていなければ板の元に戻すとEscは線を消すだけ() throws {
        let c = makeController(port)
        c.align()
        try press(t.undo, c.guide.card)
        #expect(c.guide.state == .idle && port.writes.isEmpty && c.openings == 1)
        c.align()
        #expect(c.guide.handleKey(code: 53, shift: false))
        #expect(c.guide.state == .idle && port.writes.isEmpty && c.openings == 2 && !c.page().canUndo)
        // 離した後の Esc は「完了」と同じ。合わせた配置のまま閉じる。
        c.align()
        move(c, 30)
        #expect(c.guide.handleKey(code: 53, shift: false))
        #expect(c.guide.state == .idle && port.writes.count == 1 && c.openings == 3 && c.page().canUndo)
    }

    @Test func 同じ位置で離しても書き直さない() {
        let c = makeController(port)
        c.align()
        move(c, 30)
        c.guide.grab()
        c.guide.release()
        #expect(c.guide.state == .placed && port.writes.count == 1)
    }

    @Test func 時間がたっても勝手には戻らない() {
        let c = makeController(port)
        c.align()
        move(c, 30)
        // 画面の並びが変わったという知らせは、自分が書いたことでも届く。
        c.screensChanged()
        #expect(c.guide.state == .placed && port.writes.count == 1)
    }

    @Test func 線を動かさなくてもReturnで終われる() throws {
        let c = makeController(port)
        c.align()
        #expect(c.guide.handleKey(code: 36, shift: false))
        #expect(c.guide.state == .idle && c.openings == 1)
        // 配置はもう合っていたので書かない。補正は始まるので、それは元に戻せる。
        #expect(port.writes.isEmpty && c.corrector.crossing != nil)
        try press(t.undo, content(c))
        #expect(c.corrector.crossing == nil)
    }

    @Test func 線を出している途中でアプリをもう一度開いても窓が出る() {
        let c = makeController(port)
        c.align()
        move(c, 30)
        #expect(!c.applicationShouldHandleReopen(NSApp, hasVisibleWindows: false))
        #expect(c.guide.state == .idle && c.openings == 1 && aligned(c) == 1 && c.page().canUndo)
    }

    // MARK: 境目が2つ以上

    @Test func 境目が2つあれば完了で順に進み元に戻すは全部戻す() throws {
        let port = Sample.three.port(), c = makeController(port)
        c.align()
        #expect(c.guide.steps.count == 2 && c.guide.index == 0)
        move(c, 30)
        try press(t.done, c.guide.card)
        #expect(c.guide.state == .line && c.guide.index == 1)
        move(c, 50, .second)
        #expect(port.writes.count == 2)
        try press(t.undo, c.guide.card)
        #expect(c.guide.state == .idle && port.read().arrangement == Sample.three.arrangement && c.memory.fits.isEmpty)
    }

    @Test func 途中でやめたら残りだけを合わせる() throws {
        let port = Sample.side.port(), c = makeController(port)
        c.align()
        #expect(c.guide.steps.count == 3)
        move(c, 5)
        c.guide.confirm()
        #expect(c.guide.handleKey(code: 53, shift: false))
        #expect(aligned(c) == 1)
        let done = c.memory.fits
        c.align()
        #expect(c.guide.steps.count == 2)
        for _ in 0..<2 { move(c, 5); c.guide.confirm() }
        #expect(c.guide.state == .idle && aligned(c) == 3 && done.allSatisfy { c.memory.fits[$0.key] == $0.value })
        // 全部合っていれば、初めから合わせ直す。
        c.align()
        #expect(c.guide.steps.count == 3)
    }

    // MARK: うまくいかないとき

    @Test func 途中で画面が変わったら止まり線を残さない() throws {
        let c = makeController(port)
        c.align()
        port.replace(.blocked(.onlyOne))
        c.screensChanged()
        #expect(c.guide.state == .idle && c.guide.lineViews.isEmpty && c.openings == 1)
        #expect(words(content(c)).contains(t.notice(.interrupted)) && words(content(c)).contains(t.blockedTitle(.onlyOne)))
        port.replace(.ready(before))
        c.screensChanged()
        c.align()
        #expect(c.guide.state == .line && c.page().notice == nil)
        // 知らせが届く前に離しても、書かない。
        var other = before
        other.displays[1].frame.y = 0
        port.replace(.ready(other))
        move(c, 30)
        #expect(c.guide.state == .idle && c.page().notice == .interrupted && port.writes.isEmpty)
    }

    @Test func 線を動かしている途中で画面が抜けても落ちない() {
        let port = Sample.three.port(), c = makeController(port)
        c.align()
        c.guide.slide(.second, 20)
        var fewer = Sample.three.arrangement
        fewer.displays.removeAll { $0.id == Sample.left }
        port.replace(.ready(fewer))
        c.screensChanged()
        c.guide.slide(.second, 20)
        c.guide.release()
        #expect(c.guide.state == .idle && port.writes.isEmpty && c.page().notice == .interrupted)
    }

    // MARK: 大きさ

    /// 大きさの答えが読み取りに反映される偽物。
    private final class Asking: DisplayPort {
        let preferences: Preferences
        init(_ p: Preferences) { preferences = p }
        func read() -> DisplayReading {
            var a = Sample.unknown.arrangement
            for i in a.displays.indices {
                let d = a.displays[i]
                if let v = preferences.inches(for: d.id) { a.displays[i].size = PhysicalSize.fromInches(v, width: d.frame.width, height: d.frame.height) }
            }
            return .ready(a)
        }
        func reportedSize(of id: DisplayID) -> SizeMM? { nil }
        func write(_ origins: [DisplayID: GridPoint]) throws {}
    }

    @Test func 大きさが読めないときだけ先に聞く() throws {
        let defaults = MemoryDefaults(), c = makeController(Asking(Preferences(defaults)), defaults)
        c.align()
        let prompt = try #require(c.prompt)
        #expect(c.guide.state == .idle && !prompt.canAccept, "空欄では進まない")
        prompt.enter("2")
        #expect(!prompt.canAccept)
        prompt.enter("２７")
        #expect(prompt.canAccept)
        prompt.finish(true)
        #expect(c.guide.state == .line && c.prompt == nil && c.preferences.inches(for: Sample.left) == 27)
    }

    @Test func 大きさを聞かれてやめたら線は出ない() throws {
        let defaults = MemoryDefaults(), c = makeController(Asking(Preferences(defaults)), defaults)
        c.align()
        try #require(c.prompt).finish(false)
        #expect(c.guide.state == .idle && c.prompt == nil && c.preferences.inches(for: Sample.left) == nil)
    }

    @Test func 図からも画面ごとに大きさを入れられる() throws {
        let c = makeController(port), view = content(c), map = try #require(view.first(ArrangeMap.self))
        func answer(_ text: String, _ ok: Bool = true) throws {
            map.askSize(Sample.left)
            let prompt = try #require(c.prompt)
            prompt.enter(text)
            #expect(prompt.canAccept)
            prompt.finish(ok)
        }
        try answer("27")
        #expect(c.preferences.inches(for: Sample.left) == 27 && c.preferences.inches(for: Sample.right) == nil)
        try answer("32", false)
        #expect(c.preferences.inches(for: Sample.left) == 27, "やめたら変えない")
        try answer("")
        #expect(c.preferences.inches(for: Sample.left) == nil, "空欄なら、画面から読んだ値に戻す")
        _ = view
    }

    @Test func インチの入力() {
        #expect(PhysicalSize.parseInches("27") == .some(27))
        #expect(PhysicalSize.parseInches(" ２３．８ ") == .some(23.8))
        #expect(PhysicalSize.parseInches("23,8") == .some(23.8))
        #expect(PhysicalSize.parseInches("") == .some(nil))
        #expect(PhysicalSize.parseInches("abc") == nil)
        #expect(PhysicalSize.parseInches("3") == nil)
    }

    @Test func 言語はMacに従う() {
        #expect(Language.preferred(["fr-FR", "ja-JP", "en-US"]) == .ja)
        #expect(Language.preferred(["en-JP", "ja-JP"]) == .en)
        #expect(Language.preferred(["fr-FR"]) == .en)
        #expect(words(content(makeController(port, language: .en))).contains("Line Up"))
    }

    /// 保存に使う名前を変えると、アプリを新しくしたときに、合わせた結果が消える。
    @Test func 開き直しても合わせた結果が残る() throws {
        let defaults = MemoryDefaults(), c = makeController(port, defaults)
        c.align()
        move(c, 30)
        c.guide.confirm()
        for key in ["desks", "previousArrangement"] { #expect(defaults.object(forKey: key) is Data, "\(key)") }
        c.setCorrection(false)
        #expect((defaults.object(forKey: "correctionIsOff") as? NSNumber)?.boolValue == true)
        // 使っていない設定が混ざっていても、困らない。
        defaults.set("en", forKey: "language")
        let next = makeController(port, defaults)
        #expect(next.memory.fits == c.memory.fits && !next.page().corrects && next.texts.language == .ja)
    }

    // MARK: 跡

    @Test func 境目をまたぐと跡が両方の画面に出る() throws {
        let eyes = FakePointer()
        let c = makeController(port, eyes: eyes)
        c.align()
        #expect(!eyes.isListening, "離すまでは読まない")
        move(c, 0)
        #expect(eyes.isListening)
        for (i, x) in [60, 20, 3, -3, -30, -60].enumerated() { eyes.put(CursorPoint(x: Double(x), y: 60), time: 1 + Double(i) * 0.03); c.trail.read() }
        #expect(c.guide.lineViews.allSatisfy { !$0.trail.isHidden })
        #expect(eyes.moves.isEmpty, "跡のためにカーソルを動かさない")
        // つかんだら消えて、読むのもやめる。
        c.guide.grab()
        #expect(!eyes.isListening)
        c.guide.release()
        try press(t.done, c.guide.card)
        #expect(!eyes.isListening)
    }
}
