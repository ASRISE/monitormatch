import AppKit
import MonitorMatchCore

/// アプリ全体。窓は1つだけで、開くと必ず出る。窓を閉じても、カーソルの補正は続く。
/// 画面の読み書きは `DisplayPort` を通すので、偽物に差し替えてテストできる。
@MainActor
public final class AppController: NSObject, NSApplicationDelegate {
    let port: DisplayPort
    let preferences: Preferences
    let mode: WindowMode
    let changer: ArrangementChanger
    let guide: GuideController
    let trail: TrailWatcher
    /// 線を合わせて分かった、机の上での位置関係。画面の組と解像度ごとに覚える。
    let memory: FitMemory
    let corrector: Corrector
    let loginItem: LoginItem
    let window: MainWindow
    /// 窓に重ねて出している確認。
    private(set) var prompt: Prompt?
    /// 窓を出そうとした回数。窓を作らないテストで、出たことを確かめる。
    private(set) var openings = 0

    private var known: Arrangement?
    private var correctionFailed = false
    /// うまくいかなかったこと。次に何かするまで窓に出す。
    private var notice: Texts.Notice?
    /// 並べ替えた・合わせたばかり。窓を閉じるまで「元に戻す」を出す。
    private var hasJustChanged = false
    private weak var map: ArrangeMap?
    /// いま窓に出している中身。
    private var shownPage: MainPage?
    /// ボタンを離すまで、作り直すのを待っている。
    private var needsRefresh = false
    private var arrivals: ArrivalTracker
    private var settling: Timer?

    /// `eyes` は、通った跡を描くために動きを読むだけのもの。カーソルは移さない。
    init(port: DisplayPort, preferences: Preferences, pointer: PointerPort, eyes: PointerPort? = nil, loginItem: LoginItem,
         recorder: CrossingRecorder? = nil, windows: WindowMode = .visible) {
        self.port = port
        self.preferences = preferences
        mode = windows
        window = MainWindow(mode: windows)
        changer = ArrangementChanger(port: port, store: preferences)
        memory = FitMemory(store: preferences)
        corrector = Corrector(pointer: pointer, recorder: recorder)
        trail = TrailWatcher(pointer: eyes ?? StillPointer())
        self.loginItem = loginItem
        guide = GuideController(port: port, changer: changer, memory: memory, preferences: preferences, trail: trail, mode: windows)
        arrivals = ArrivalTracker(port.read())
        super.init()
        known = port.read().arrangement
        memory.load(known)
        guide.onFit = { [weak self] in
            self?.preferences.correctionIsOff = false
            self?.correctionFailed = false
        }
        guide.onChange = { [weak self] in self?.updateCorrection() }
        guide.onEnd = { [weak self] in self?.guideEnded($0) }
        corrector.onFailure = { [weak self] in
            self?.correctionFailed = true
            self?.notice = .correctionFailed
            self?.updateCorrection()
            self?.refresh()
        }
        window.mayClose = { [weak self] in self?.mayClose() ?? true }
        window.onClose = { [weak self] in self?.windowClosed() }
        window.onRelease = { [weak self] in if self?.needsRefresh == true { self?.refresh() } }
    }

    var texts: Texts { Texts(preferences.language) }

    // MARK: 起動と終了

    public func applicationDidFinishLaunching(_ notification: Notification) {
        makeMenu()
        NotificationCenter.default.addObserver(self, selector: #selector(screensChanged),
                                               name: NSApplication.didChangeScreenParametersNotification, object: nil)
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification] { workspace.addObserver(self, selector: #selector(slept), name: name, object: nil) }
        for name in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification] { workspace.addObserver(self, selector: #selector(woke), name: name, object: nil) }
        updateCorrection()
        // Mac の起動と一緒に開いたときは、窓を出さず、前に合わせた結果で補正だけを始める。
        if mode == .visible, MacLoginItem.openedAtLogin { mode.leave() } else { open() }
    }

    /// 動いている間に、Dock や Finder からもう一度開いた。
    public func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        open()
        return false
    }

    public func applicationWillTerminate(_ notification: Notification) {
        guide.close()
        corrector.run(nil)
    }

    /// 人がアプリを開いた。何をしている途中でも、必ず窓を出す。
    func open() {
        if guide.state != .idle {
            guide.close()
            if guide.hasChanged { hasJustChanged = true }
        }
        show(.asked)
    }

    // MARK: 窓

    private func show(_ opening: MainWindow.Opening) {
        openings += 1
        guard mode != .none else { return }
        let page = page()
        shownPage = page
        window.show(view(page), title: texts.appName, opening: opening)
    }

    func page() -> MainPage {
        var page = MainPage(texts: texts, fits: memory.fits, corrects: !correctionIsStopped, opensAtLogin: loginItem.state != .off, canUndo: canUndo,
                            notice: notice ?? (loginItem.state == .needsApproval ? .loginApproval : nil))
        switch port.read() {
        case .blocked(let reason): page.blocked = reason
        case .ready(let a):
            page.arrangement = a
            for seam in a.seams {
                guard let fit = memory.fits[seam], let edges = a.edges(of: seam) else { continue }
                page.looks[seam] = fit.residual(edges, offset: edges.offset).isFlush || corrector.crossing?.corrects(seam) == true ? .aligned : .off
            }
        }
        return page
    }

    func view(_ page: MainPage) -> NSView {
        let before = page.arrangement
        let view = page.view(.init(
            align: { [weak self] in self?.align() },
            map: .init(drop: { [weak self] in if let before { self?.rearrange($0, from: before) } }, size: { [weak self] in self?.askSize($0) }),
            correct: { [weak self] in self?.setCorrection($0) },
            login: { [weak self] in self?.setLogin($0) },
            undo: { [weak self] in self?.undo() }))
        map = view.first(ArrangeMap.self)
        return view
    }

    /// 窓を、いまの状態に合わせる。変わっていなければ何もしない。
    /// 押している途中と、図の画面を動かしている途中では、離すまで待つ。先に作り直すと、押したことが消える。
    private func refresh() {
        guard window.isShown, map?.isDragging != true else { return }
        needsRefresh = window.isPressed
        guard !needsRefresh else { return }
        let page = page()
        window.setLeaves(isAligned(page))
        guard page != shownPage else { return }
        shownPage = page
        window.update(view(page))
    }

    private func isAligned(_ page: MainPage) -> Bool {
        page.arrangement.map { MovePlanner.steps($0) }.map { steps in !steps.isEmpty && steps.allSatisfy { page.looks[$0] == .aligned } } ?? false
    }

    private func windowClosed() {
        map?.cancel()
        prompt = nil
        shownPage = nil
        needsRefresh = false
        notice = nil
    }

    /// 人が窓を閉じようとした。補正が続くことを、初めてのときだけ伝えてから閉じる。
    private func mayClose() -> Bool {
        guard prompt == nil else { return false }
        guard corrector.crossing == nil || preferences.knowsClosing else {
            ask(Prompt(closing: texts) { [weak self] in
                self?.preferences.knowsClosing = true
                self?.hasJustChanged = false
                self?.window.close()
            })
            return false
        }
        hasJustChanged = false
        return true
    }

    private func ask(_ prompt: Prompt) {
        self.prompt = prompt
        prompt.onEnd = { [weak self] in self?.prompt = nil }
        if mode == .visible, let window = window.window { prompt.show(on: window) }
    }

    // MARK: またぐ時の補正

    /// 覚えた結果のうち、いまの配置で直すものがあれば、その計算。
    private var crossing: Crossing? {
        port.read().arrangement.map { Crossing($0, fits: memory.fits) }.flatMap { $0.isNeeded ? $0 : nil }
    }

    /// 補正を、いまの画面と設定に合わせて始める、または止める。線を動かしている間は、手元がずれないように止めておく。
    private func updateCorrection() {
        corrector.run(guide.pausesCorrection || correctionIsStopped ? nil : crossing)
    }

    private var correctionIsStopped: Bool { preferences.correctionIsOff || correctionFailed }

    func setCorrection(_ on: Bool) {
        preferences.correctionIsOff = !on
        correctionFailed = false
        notice = nil
        updateCorrection()
        refreshAfterSwitch()
    }

    private func setLogin(_ on: Bool) {
        loginItem.set(on)
        notice = (loginItem.state != .off) == on ? nil : .loginFailed
        refreshAfterSwitch()
    }

    /// スイッチの動きが終わってから作り直す。うまくいかなかったときは、スイッチが元の側に戻る。
    private func refreshAfterSwitch() {
        shownPage = nil
        guard mode == .visible else { return refresh() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in self?.refresh() }
    }

    // MARK: 線で合わせる

    /// 合っていない境目が残っていれば、そこだけを合わせる。全部合っていれば、初めから合わせ直す。
    func align() {
        guard let a = port.read().arrangement else { return refresh() }
        let page = page(), all = MovePlanner.steps(a), rest = all.filter { page.looks[$0] != .aligned }
        startGuide(rest.isEmpty ? all : rest, partial: !rest.isEmpty && rest.count < all.count)
    }

    private func startGuide(_ steps: [Seam], partial: Bool, continuing: Bool = false) {
        guard let a = port.read().arrangement, !steps.isEmpty else {
            notice = .noEdge
            return refresh()
        }
        // 大きさの分からない画面があれば、先に聞く。
        if let unknown = steps.lazy.flatMap({ [$0.first, $0.second] }).first(where: { id in a[id].map { $0.size == nil } ?? false }) {
            refresh()
            return ask(Prompt(sizeOf: texts.name(a[unknown]!, in: a), inches: nil, reported: nil, texts: texts) { [weak self] in
                self?.preferences.setInches($0, for: unknown)
                self?.startGuide(steps, partial: partial, continuing: continuing)
            })
        }
        notice = nil
        // 線を出してから窓をしまう。先にしまうと、前のアプリに戻ってしまう。
        guide.start(steps, partial: partial, continuing: continuing)
        if guide.state != .idle { window.close(quietly: true) }
    }

    /// 線を消した後は、いつも窓に戻る。
    private func guideEnded(_ how: GuideController.End) {
        if guide.hasChanged { hasJustChanged = true }
        switch how {
        case .finished: notice = nil
        case .undone: if guide.hasChanged { return undo() }
        case .failed(let reason): notice = reason
        }
        show(.asked)
    }

    // MARK: 元に戻す

    private var canUndo: Bool { hasJustChanged && (changer.canRestorePrevious || memory.canUndoAll) }

    /// 最後に並べ替えた・合わせたことを、まとめて1回で戻す。
    func undo() {
        do {
            // 配置は変えずに、補正だけが始まっていることもある。
            if changer.canRestorePrevious || !memory.canUndoAll { try changer.restorePrevious() }
            memory.undoAll()
            hasJustChanged = false
            notice = nil
        } catch ArrangementChanger.Failure.writeFailed {
            notice = .undoFailed
        } catch {
            hasJustChanged = false
            notice = .cannotRestore
        }
        updateCorrection()
        if window.isShown { refresh() } else { show(.asked) }
    }

    // MARK: 並べ替え

    /// 図で離した。すぐ反映し、新しくできた境目があれば、続けて線を出す。
    func rearrange(_ option: Rearranger.Option, from before: Arrangement) {
        guard !option.isUnchanged else { return refresh() }
        func give(_ reason: Texts.Notice) {
            notice = reason
            refresh()
        }
        do {
            changer.begin()
            try changer.apply(from: before, to: option.arrangement)
        } catch ArrangementChanger.Failure.changedMeanwhile {
            return give(.interrupted)
        } catch {
            return give(.refused)
        }
        // Mac が位置を直していることも、黙って受け付けないこともあるので、読み直した並びで決める。
        guard let now = port.read().arrangement, ArrangementRecord(before).fits(now) else { return give(.interrupted) }
        guard !ArrangementChanger.sameFrames(now, before) else { return give(.refused) }
        let change = Rearranger.change(from: before, to: now, fits: memory.fits)
        notice = nil
        hasJustChanged = true
        memory.rearranged(forgetting: change.outdated)
        updateCorrection()
        if change.toAlign.isEmpty { refresh() } else { startGuide(change.toAlign, partial: true, continuing: true) }
    }

    // MARK: 画面の大きさ

    /// 図の画面をダブルクリックした。
    func askSize(_ id: DisplayID) {
        guard prompt == nil, let a = port.read().arrangement, let d = a[id] else { return }
        ask(Prompt(sizeOf: texts.name(d, in: a), inches: preferences.inches(for: id), reported: port.reportedSize(of: id), texts: texts) { [weak self] in self?.setSize($0, for: id) })
    }

    func setSize(_ inches: Double?, for id: DisplayID) {
        guard preferences.inches(for: id) != inches else { return }
        preferences.setInches(inches, for: id)
        // 大きさが変わると、前に合わせた結果の mm も変わる。
        memory.forget(id)
        known = port.read().arrangement
        hasJustChanged = false
        updateCorrection()
        refresh()
    }

    // MARK: 画面のつながり方が変わった

    @objc func screensChanged() {
        let now = port.read().arrangement
        if known.map(ArrangementRecord.init) != now.map(ArrangementRecord.init) {
            // 画面の組か解像度が変わったら、その机で覚えた結果に切り替える。無ければ補正も止まる。
            memory.load(now)
            known = now
            updateCorrection()
            // つかんでいる途中で画面が抜けた・変わった。何も書かずにやめて、そう伝える。
            if map?.cancel() == true { notice = .interrupted }
        }
        guide.screensChanged()
        refresh()
        waitToSettle()
    }

    /// つないだ直後は知らせが何度も来るので、止まってから1回だけ確かめる。
    private func waitToSettle() {
        guard mode != .none else { return }
        settling?.invalidate()
        let timer = Timer(timeInterval: 1.5, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.settled() } }
        RunLoop.main.add(timer, forMode: .common)
        settling = timer
    }

    /// 画面の情報が落ち着いた。新しい画面があれば、使っているアプリの邪魔をしないように窓を出す。
    func settled(at time: Double = ProcessInfo.processInfo.systemUptime) {
        let reading = port.read(), isNew = arrivals.settled(reading, at: time)
        // 自分で出した窓は、使える画面が無くなったら片付ける。
        if window.isUntouched, reading.arrangement == nil { window.close() }
        // 線の画面か窓を使っているところなら、重ねて出さない。
        guard isNew, guide.state == .idle, !window.isShown else { return }
        show(.arrived(leaves: isAligned(page())))
    }

    @objc func slept() { arrivals.slept() }
    @objc func woke() {
        arrivals.woke(at: ProcessInfo.processInfo.systemUptime)
        waitToSettle()
    }

    // MARK: メニュー

    private func makeMenu() {
        let t = texts, main = NSMenu()
        func add(_ title: String, _ items: [(String, String, String)]) {
            let item = NSMenuItem(), menu = NSMenu(title: title)
            for (title, action, key) in items { menu.addItem(withTitle: title, action: Selector((action)), keyEquivalent: key) }
            item.submenu = menu
            main.addItem(item)
        }
        add(t.appName, [(t.menuQuit, "terminate:", "q")])
        add(t.menuEdit, [(t.menuCut, "cut:", "x"), (t.menuCopy, "copy:", "c"), (t.menuPaste, "paste:", "v"), (t.menuSelectAll, "selectAll:", "a")])
        add(t.menuWindow, [(t.menuClose, "performClose:", "w")])
        NSApp.mainMenu = main
    }
}
