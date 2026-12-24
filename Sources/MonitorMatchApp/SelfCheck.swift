import AppKit
import MonitorMatchCore

/// `--check`。実際の画面を読み、窓・線・板を完全に透明な窓で出して、位置と、押したことの効きを確かめる。
/// 書き込みは偽物に届くので、この Mac の配置は変わらない。カーソルも動かさない。
@MainActor
enum SelfCheck {
    private static var failures = 0
    /// 本物のマウスの操作が混ざり続けて、数えられなかったもの。
    private static var uncounted = 0
    /// 終わるまで持っておく。
    private static var controllers: [AppController] = []

    static func run() -> Int32 {
        setvbuf(stdout, nil, _IOLBF, 0)
        NSApplication.shared.setActivationPolicy(.accessory)
        NSApp.finishLaunching()
        let real = MacDisplays(overrides: Preferences(MemoryDefaults())), before = real.read()
        checkWindow()
        guard case .ready(let a) = before, let seam = MovePlanner.steps(a).first else {
            print("  線の画面は、2台以上の画面を並べて使っているときだけ確かめます: \(before)")
            return result()
        }
        for d in a.displays {
            let size = d.size.map { "\(Int($0.width.rounded()))×\(Int($0.height.rounded()))mm" } ?? "実寸不明"
            print("\(d.name): \(d.frame.width)×\(d.frame.height) (\(d.frame.x), \(d.frame.y)) \(size)")
        }
        print("合わせる境目 \(MovePlanner.steps(a).count)か所")
        checkPresses(a)
        checkLines(a, seam)
        checkSight(a, seam)
        expect(real.read().arrangement == a, "この Mac の配置は変わっていない")
        return result()
    }

    /// 0 は全部よい、1 は悪い所がある、3 は本物の操作が混ざって数えられない所がある。
    private static func result() -> Int32 {
        expect(NSWorkspace.shared.frontmostApplication?.processIdentifier != ProcessInfo.processInfo.processIdentifier && !NSApp.isActive, "使っているアプリを前に残したまま")
        return failures > 0 ? 1 : uncounted > 0 ? 3 : 0
    }

    private static func expect(_ ok: Bool, _ what: String) {
        print("  \(ok ? "OK" : "NG") \(what)")
        if !ok { failures += 1 }
    }

    /// いまの画面を写し取った、新しいアプリ。大きさの分からない画面は、27インチとみなす。
    private static func open() -> AppController {
        let preferences = Preferences(MemoryDefaults())
        let real = MacDisplays(overrides: preferences)
        for d in real.read().arrangement?.displays ?? [] where d.size == nil { preferences.setInches(27, for: d.id) }
        let c = AppController(port: DemoDisplays(copying: real), preferences: preferences, pointer: StillPointer(), loginItem: PretendLoginItem(), windows: .invisible)
        controllers.append(c)
        c.open()
        return c
    }

    private static func close(_ c: AppController) {
        c.guide.close()
        c.window.close()
    }

    // MARK: 窓

    private static func checkWindow() {
        let c = open()
        defer { close(c) }
        guard let window = c.window.window else { return expect(false, "開くと窓が出る") }
        let screen = CGDisplayBounds(CGMainDisplayID())
        PretendMouse.pump(upTo: 3) { bounds(window) != nil }
        guard let place = bounds(window) else { return expect(false, "開くと窓が出る") }
        expect(screen.contains(place) && abs(place.midX - screen.midX) <= 1 && abs(place.midY - screen.midY) <= 1, "開くと、窓が画面の中央に出る")
        // 中身を作り直した後でも、Return が主なボタンに届く。
        guard c.port.read().arrangement != nil else { return }
        c.loginItem.set(true)
        c.screensChanged()
        window.sendEvent(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                          context: nil, characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36)!)
        expect(c.guide.state == .line, "Return で、主なボタンが押せる")
    }

    // MARK: 押す

    /// 押して、`worked` になるかを見る。毎回新しく開いた窓で押す。本物の操作が混ざった回は数えずにやり直す。
    private static func press(_ what: String, by move: @escaping (NSView) -> NSSize = { _ in .zero }, count: Int = 1, disturb: Bool = false,
                              in prepare: (AppController) -> Void = { _ in }, _ find: (AppController) -> (view: NSView, at: NSPoint)?, worked: (AppController) -> Bool) {
        for _ in 0..<8 {
            let c = open()
            defer { close(c) }
            prepare(c)
            guard let target = find(c), let window = target.view.window else { return expect(false, "\(what)（押す所が無い）") }
            let point = target.view.convert(target.at, to: nil)
            // 押している途中に、画面が変わった知らせを、わざと届ける。
            let outcome = PretendMouse.click(window, at: point, by: move(target.view), count: count) { if disturb { c.screensChanged() } }
            switch outcome {
            case .delivered: return expect(worked(c), "\(what)が1回で効く")
            case .lost: return expect(false, "\(what)（合図が届かない）")
            case .mixed: PretendMouse.pump(upTo: 0.3)
            }
        }
        uncounted += 1
        print("  -- \(what)（本物のマウスの操作が混ざるので、数えられない）")
    }

    private static func middle(_ view: NSView?) -> (view: NSView, at: NSPoint)? { view.map { ($0, NSPoint(x: $0.bounds.midX, y: $0.bounds.midY)) } }
    private static func all(_ view: NSView?) -> [NSView] { view.map { [$0] + $0.subviews.flatMap(all) } ?? [] }
    private static func button(_ title: String, _ view: NSView?) -> (view: NSView, at: NSPoint)? { middle(all(view).first { ($0 as? NSButton)?.title == title }) }
    private static func toggle(_ label: String, _ view: NSView?) -> (view: NSView, at: NSPoint)? { middle(all(view).first { $0 is NSSwitch && $0.accessibilityLabel() == label }) }

    private static func checkPresses(_ a: Arrangement) {
        let t = Texts(Preferences(MemoryDefaults()).language)
        func content(_ c: AppController) -> NSView? { c.window.window?.contentView }
        func tile(_ c: AppController) -> NSView? { content(c)?.first(ArrangeMap.self)?.tiles.first }
        press("窓の「\(t.align)」", disturb: true, { button(t.align, content($0)) }) { $0.guide.state == .line && !$0.window.isShown }
        press("「\(t.correction)」", disturb: true, { toggle(t.correction, content($0)) }) { $0.preferences.correctionIsOff }
        press("「\(t.openAtLogin)」", disturb: true, { toggle(t.openAtLogin, content($0)) }) { $0.loginItem.state == .on }
        press("図の画面のダブルクリック", count: 2, { middle(tile($0)) }) { $0.prompt?.field != nil }
        let id = MovePlanner.steps(a)[0]
        press("図の画面の並べ替え", by: { view in
            // 相手をはさんだ反対側まで持っていく。窓の座標は上向き。
            let map = view.superview as! ArrangeMap, other = map.tiles.first { $0.id == id.first }!.frame
            return id.direction == .sideBySide ? NSSize(width: other.minX - view.frame.maxX, height: 0) : NSSize(width: 0, height: view.frame.maxY - other.minY)
        }, disturb: true, { c in middle(content(c)?.first(ArrangeMap.self)?.tiles.first { $0.id == id.second }) }) { $0.port.read().arrangement != a }
        press("窓の「\(t.undo)」", disturb: true, in: { c in
            c.align()
            c.guide.slide(.first, 40)
            c.guide.release()
            while c.guide.state != .idle { c.guide.confirm() }
        }, { button(t.undo, content($0)) }) { $0.port.read().arrangement == a && $0.memory.fits.isEmpty }

        press("窓の閉じるボタン", disturb: true, { c in middle(c.window.window?.standardWindowButton(.closeButton)) }) { !$0.window.isShown }

        // 板。
        func line(_ c: AppController) { c.align() }
        func moved(_ c: AppController) {
            c.align()
            c.guide.slide(.second, 40)
            c.guide.release()
        }
        press("板の「\(t.done)」", in: line, { button(t.done, $0.guide.card) }) { c in !c.memory.fits.isEmpty && (c.guide.state == .idle ? c.window.isShown : c.guide.index == 1) }
        press("板の「\(t.undo)」", in: moved, { button(t.undo, $0.guide.card) }) { $0.guide.state == .idle && $0.window.isShown && $0.port.read().arrangement == a && $0.memory.fits.isEmpty }

        // 両方の画面の線。取っ手から遠い方の端に近い所を、線から20ポイント離れてつかむ。
        for side in [EdgeMap.Side.first, .second] {
            func view(_ c: AppController) -> LineView? { c.guide.lineViews.first { $0.side == side } }
            for off in [-20, 0, 20] as [CGFloat] {
                var from: [Int] = [], by = 0
                press("\(side == .first ? "左（上）" : "右（下）")の線を、\(Int(off))ポイントずれた所でつかんで動かすこと", by: { v in
                    let v = v as! LineView, isSide = id.direction == .sideBySide, length = isSide ? v.bounds.height : v.bounds.width
                    by = CGFloat(v.position) < length / 2 ? 60 : -60
                    return isSide ? NSSize(width: 0, height: -by) : NSSize(width: by, height: 0)
                }, in: line, { c in
                    from = c.guide.lineViews.map(\.position)
                    guard let v = view(c) else { return nil }
                    let near = side == .first ? 0.1 : 0.9, at = CGFloat(v.position) + off
                    return (v, id.direction == .sideBySide ? NSPoint(x: v.bounds.width * near, y: at) : NSPoint(x: at, y: v.bounds.height * near))
                }) { c in
                    let now = c.guide.lineViews.map(\.position), i = side == .first ? 0 : 1
                    return c.guide.state == .placed && now[i] == from[i] + by && now[1 - i] == from[1 - i]
                }
            }
        }
    }

    // MARK: 線の画面

    private static func checkLines(_ a: Arrangement, _ seam: Seam) {
        let c = open()
        defer { close(c) }
        c.align()
        guard c.guide.state == .line, c.guide.lineWindows.count == 2, let panel = c.guide.panel else { return expect(false, "線の画面が出る") }
        let screens = [seam.first, seam.second].map { id -> CGRect in
            let f = a[id]!.frame
            return CGRect(x: f.x, y: f.y, width: f.width, height: f.height)
        }
        PretendMouse.pump(upTo: 3) { c.guide.lineWindows.allSatisfy { bounds($0) != nil } && bounds(panel) != nil }
        for (window, screen) in zip(c.guide.lineWindows, screens) { expect(bounds(window) == screen, "線の窓が画面をちょうど覆う") }

        // 線を端から端まで動かしても、板は画面に収まり、どちらの線も隠さない。
        var inside = true, clear = true
        for (side, delta) in [(.first, 0), (.first, -9999), (.second, -9999), (.first, 400), (.second, 400), (.first, 400), (.second, 400), (.first, 9999), (.second, 9999)] as [(EdgeMap.Side, Int)] {
            c.guide.slide(side, delta)
            // 窓の場所は、少し遅れて伝わる。
            let goal = CGRect(x: panel.frame.minX, y: CGDisplayBounds(CGMainDisplayID()).height - panel.frame.maxY, width: panel.frame.width, height: panel.frame.height)
            PretendMouse.pump(upTo: 3) { bounds(panel) == goal }
            guard let place = bounds(panel) else { inside = false; continue }
            inside = inside && screens.contains { $0.contains(place) }
            for (view, screen) in zip(c.guide.lineViews, screens) { clear = clear && !view.grip.offsetBy(dx: screen.minX, dy: screen.minY).intersects(place) }
        }
        expect(inside, "板が画面に収まる")
        expect(clear, "板が線を隠さない")

        // 動かすのにかかる時間。画面の書き換えの間隔（60Hz なら約17ミリ秒）より短ければ、手に付いてくる。
        let began = Date()
        for i in 0..<200 {
            c.guide.slide(i % 80 < 40 ? .first : .second, i % 40 < 20 ? -3 : 3)
            c.guide.lineWindows.forEach { $0.displayIfNeeded() }
        }
        let each = Date().timeIntervalSince(began) / 200 * 1000
        print("  線を1回動かすのに \(String(format: "%.2f", each))ミリ秒")
        expect(each < 8, "線が手の動きに遅れない")

        let windows = c.guide.lineWindows
        c.guide.release()
        expect(c.guide.state == .placed && !c.memory.fits.isEmpty, "離すと、その場で反映する")
        expect(windows == c.guide.lineWindows && windows.allSatisfy(\.isVisible), "線の窓は出し直さない")
        _ = c.guide.handleKey(code: 53, shift: false)
        expect(c.guide.lineWindows.isEmpty && c.guide.panel == nil && !windows.contains(where: \.isVisible) && !panel.isVisible && c.window.isShown, "Esc で線が残らず消え、窓に戻る")
    }

    /// 実際に置かれた位置（左上が原点）。
    private static func bounds(_ window: NSWindow) -> CGRect? { Placed.now(window)?.frame }

    // MARK: 本当に見えているか

    /// 使うときと同じ、ふつうのアプリの状態で線を出し、窓が覚えている値ではなく、Mac が答える値で確かめる。聞くのは自分の窓のことだけ。
    private static func checkSight(_ a: Arrangement, _ seam: Seam) {
        // メニューバーの分が空いていない画面には、ほかのアプリが全画面で出ている。
        let full = NSScreen.screens.filter { $0.visibleFrame.maxY == $0.frame.maxY }.map(\.localizedName)
        print("  ほかのアプリが全画面で出ている画面: \(full.isEmpty ? "なし（全画面の上に出るかは、今回は確かめていない）" : full.joined(separator: "、"))")
        NSApp.setActivationPolicy(.regular)
        defer { NSApp.setActivationPolicy(.accessory) }
        let c = open()
        defer { close(c) }
        c.align()
        guard c.guide.lineWindows.count == 2, let panel = c.guide.panel else { return expect(false, "線の画面が出る") }
        let screens = [seam.first, seam.second].map { id -> CGRect in
            let f = a[id]!.frame
            return CGRect(x: f.x, y: f.y, width: f.width, height: f.height)
        }
        func isInPlace() -> Bool { zip(c.guide.lineWindows, screens).allSatisfy { Placed.now($0)?.frame == $1 && Placed.now($0)?.isShown == true } }
        let began = Date()
        expect(PretendMouse.pump(upTo: 3, until: isInPlace), "両方の線の窓が、画面にちょうど重なって、見えている")
        print("  線が見えるまで \(Int(Date().timeIntervalSince(began) * 1000))ミリ秒、置き直し \(c.guide.allMends)回")
        expect(PretendMouse.pump(upTo: 3) { Placed.now(panel)?.isShown == true }, "板が見えている")
        // 前から順の番号のうち、自分のものだけを見る。
        let order = NSWindow.windowNumbers(options: [.allSpaces]) ?? [], lines = c.guide.lineWindows.compactMap { order.firstIndex(of: NSNumber(value: $0.windowNumber)) }
        let front = order.firstIndex(of: NSNumber(value: panel.windowNumber))
        expect(lines.count == 2 && front != nil && lines.allSatisfy { front! < $0 }, "板が線より前にある")
        // 線の絵が、窓の中の決めた高さにある。
        expect(c.guide.lineViews.allSatisfy { view in
            let p = view.mark.convert(CGPoint.zero, to: view.layer), at = CGFloat(view.position), isSide = seam.direction == .sideBySide
            let fromTop = view.layer!.isGeometryFlipped || view.layer!.contentsAreFlipped() ? p.y : view.bounds.height - p.y
            return abs((isSide ? fromTop : p.x) - at) < 0.5
        }, "線が、窓の中の決めた高さにある")

        // Mac が窓を前の場所に残したり、隠したりしたことにして、直るかを見る。
        c.guide.lineWindows[0].setFrame(c.guide.lineWindows[0].frame.offsetBy(dx: 90, dy: -60), display: false)
        c.guide.lineWindows[1].orderOut(nil)
        PretendMouse.pump(upTo: 1) { !isInPlace() }
        expect(!isInPlace() && PretendMouse.pump(upTo: 3, until: isInPlace), "窓がずれても隠れても、元の場所に出し直す")
    }
}
