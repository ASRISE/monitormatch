import AppKit
import MonitorMatchCore

/// 線を合わせる所。どちらかの線を動かして離すと、その場で配置と補正に反映する。気に入らなければ、そのまま動かし直せる。
@MainActor
final class GuideController {
    enum State: Equatable {
        case idle
        /// 線を出しただけで、まだ何も変えていない。
        case line
        /// 離した位置に反映した。線は出したまま。
        case placed
    }

    /// 終わり方。
    enum End: Equatable {
        case finished
        /// 始める前に戻す。
        case undone
        case failed(Texts.Notice)
    }

    private let port: DisplayPort
    private let changer: ArrangementChanger
    private let preferences: Preferences
    private let mode: WindowMode
    private let memory: FitMemory
    private let trail: TrailWatcher
    /// 反映したとき。
    var onFit: () -> Void = {}
    /// 状態が変わったとき。
    var onChange: () -> Void = {}
    /// 線を消した後。
    var onEnd: (End) -> Void = { _ in }
    /// いまのカーソルの場所。矢印キーで、どちらの線を動かすかを決めるために読む。
    var pointer: () -> CursorPoint? = { CGEvent(source: nil).map { CursorPoint(x: $0.location.x, y: $0.location.y) } }

    private(set) var state: State = .idle
    /// 線をつかんでいる、または矢印キーで動かしている途中。
    private(set) var isSliding = false
    /// 動かしているのは、端の短い線。
    private var isSlidingEnd = false
    private(set) var steps: [Seam] = []
    private(set) var index = 0
    private(set) var draft: AlignmentDraft?
    private(set) var lineViews: [LineView] = []
    private(set) var lineWindows: [NSWindow] = []
    private(set) var card: Card?
    private(set) var panel: CardPanel?
    /// 始めてから、配置か補正を変えたか。並べ替えの続きなら、初めから変わっている。
    private(set) var hasChanged = false

    /// 全部の境目を合わせるのではなく、選んだ所だけを合わせている。
    private var isPartial = false
    /// 並べ替えたばかりで、Mac が画面の位置を直すかもしれない。線を動かし始めるまで。
    private var isSettling = false
    private var base: Arrangement?
    private var aligned: [Seam] = []
    /// この境目で、配置か補正を変えたか。
    private var hasMoved = false
    private var cardIsAfterLine: Bool?
    private var monitor: Any?
    private var keyTimer: Timer?
    private var watch: Timer?
    /// 続けて置き直した回数。
    private var mends = 0
    private var ticks = 0
    /// 線を出してから、置き直した回数。`--check` で見る。
    private(set) var allMends = 0

    init(port: DisplayPort, changer: ArrangementChanger, memory: FitMemory, preferences: Preferences, trail: TrailWatcher, mode: WindowMode) {
        self.port = port; self.changer = changer; self.memory = memory; self.preferences = preferences
        self.trail = trail; self.mode = mode
    }

    private var texts: Texts { Texts(preferences.language) }
    private var seam: Seam? { steps.indices.contains(index) ? steps[index] : nil }
    /// 補正を休む間。線を動かす手元がずれないようにする。
    var pausesCorrection: Bool { state == .line || isSliding }

    // MARK: 始める・進む・終わる

    /// `partial` は、選んだ境目だけを合わせるとき。ほかの合っている境目は崩さない。
    /// `continuing` は、並べ替えの続き。「元に戻す」は、並べ替える前まで戻る。
    func start(_ steps: [Seam], partial: Bool = false, continuing: Bool = false) {
        close()
        self.steps = steps
        index = 0
        isPartial = partial
        isSettling = continuing
        hasChanged = continuing
        aligned = []
        cardIsAfterLine = nil
        if !continuing {
            changer.begin()
            memory.begin()
        }
        beginStep()
    }

    private func beginStep() {
        guard let seam, let a = port.read().arrangement, a.seams.contains(seam), let next = AlignmentDraft(a, seam: seam, known: memory.fits[seam]) else { return end(.failed(.interrupted)) }
        base = a
        hasMoved = false
        draft = next
        trail.stop()
        showLines()
        state = .line
        onChange()
        showCard()
    }

    /// 動かさない境目。もう合わせた所と、一部だけを合わせるときは、前に合わせてある残りの所。
    private var kept: [Seam] {
        guard isPartial, let base else { return aligned }
        return aligned + base.seams.filter { memory.fits[$0] != nil && !steps.contains($0) }
    }

    /// いまの2本の線の位置を同じ高さとみなして、配置と補正に反映する。
    private func place() {
        guard let seam, let base, let draft else { return }
        let fit = draft.fit
        do {
            let plan = try MovePlanner.plan(base, seam: seam, fit: fit, keeping: kept.filter { $0 != seam })
            try changer.apply(from: base, to: plan.after)
            // 前と同じなら、覚えていることも、「元に戻す」で戻る先も変えない。
            if plan.changesAnything || hasMoved || memory.fits[seam]?.isNearly(fit, firstLength: draft.edges.firstLength) != true {
                // 配置は変えずに測り直しただけのとき。戻る先は配置ではなく、前に測った値になる。
                if !changer.hasWritten, !hasChanged { preferences.previous = nil }
                memory.record(fit, for: seam)
                hasMoved = true
                hasChanged = true
            }
            if plan.changesAnything {
                self.base = port.read().arrangement ?? plan.after
                fitWindows()
            }
        } catch ArrangementChanger.Failure.writeFailed {
            return end(.failed(.refused))
        } catch {
            return end(.failed(.interrupted))
        }
        if !aligned.contains(seam) { aligned.append(seam) }
        onFit()
        state = .placed
        onChange()
        startTrail()
        showMarks()
        placeCard()
    }

    /// 「完了」と Return。動かしていなくても、いまの位置で決める。
    func confirm() {
        if pausesCorrection { settle() }
        guard state == .placed else { return }
        guard index + 1 < steps.count else { return end(.finished) }
        index += 1
        cardIsAfterLine = nil
        beginStep()
    }

    func close() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        keyTimer?.invalidate()
        keyTimer = nil
        watch?.invalidate()
        watch = nil
        isSliding = false
        isSlidingEnd = false
        trail.stop()
        closeLines()
        panel?.orderOut(nil)
        panel = nil
        card = nil
        guard state != .idle else { return }
        state = .idle
        onChange()
    }

    private func end(_ how: End) {
        close()
        onEnd(how)
    }

    private func closeLines() {
        lineWindows.forEach { $0.orderOut(nil) }
        lineWindows = []
        lineViews = []
    }

    // MARK: 線を動かす

    func grab(_ handle: LineView.Handle = .line) {
        guard state != .idle, !isSliding else { return }
        isSlidingEnd = handle != .line
        isSliding = true
        isSettling = false
        trail.stop()
        onChange()
    }

    func slide(_ side: EdgeMap.Side, _ delta: Int) {
        guard state != .idle else { return }
        grab()
        draft?.slide(side, by: delta)
        guard let draft else { return }
        for view in lineViews { view.position = draft.position(view.side) }
        showMarks()
        placeCard()
    }

    /// 端の短い線を動かす。手前や奥にある画面、傾けた画面で、離れた所もつながるようにする。
    func slide(_ end: AlignmentDraft.End, on side: EdgeMap.Side, _ delta: Int) {
        guard state != .idle, offersEnds || isSlidingEnd else { return }
        grab(.end(end))
        draft?.slide(end, on: side, by: delta)
        showMarks()
    }

    /// 端の線を動かせるか。1本目を合わせた後か、前に端も合わせてあるとき。真ん中の線を動かしている間は出さない。
    private var offersEnds: Bool {
        guard let draft, !isSliding, state == .placed || draft.isStretched else { return false }
        return AlignmentDraft.End.allCases.contains { draft.end($0, .first) != nil }
    }

    private func showMarks() {
        guard let draft else { return }
        let withEnds = offersEnds || isSlidingEnd
        lineViews.forEach { $0.show(draft, withEnds: withEnds) }
        // 動かしている間は、板の大きさを変えない。
        guard let card, !isSliding, card.offerEnds(withEnds) else { return }
        panel?.setContentSize(card.frame.size)
    }

    /// 離した。動かさずに離しても、いまの位置で合っているという返事とみなす。
    func release() {
        guard isSliding else { return }
        settle()
    }

    private func settle() {
        keyTimer?.invalidate()
        keyTimer = nil
        isSliding = false
        isSlidingEnd = false
        draft?.chooseEnds()
        place()
    }

    /// 矢印キーと読み上げの操作。離す合図が無いので、少し止まったら離したとみなす。
    private func nudge(_ side: EdgeMap.Side, _ delta: Int) {
        slide(side, delta)
        keyTimer?.invalidate()
        let timer = Timer(timeInterval: 0.6, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.release() } }
        RunLoop.main.add(timer, forMode: .common)
        keyTimer = timer
    }

    /// カーソルのある画面。2台のどちらにも無ければ、板のある画面。
    private var pointedSide: EdgeMap.Side {
        guard let seam, let base, let p = pointer() else { return cardSide }
        func contains(_ id: DisplayID) -> Bool {
            guard let f = base[id]?.frame else { return false }
            return p.x >= Double(f.x) && p.x < Double(f.maxX) && p.y >= Double(f.y) && p.y < Double(f.maxY)
        }
        return contains(seam.first) ? .first : contains(seam.second) ? .second : cardSide
    }

    /// 受け取ったら true。使わないキーは、ほかへ通す。
    func handleKey(code: UInt16, shift: Bool) -> Bool {
        guard state != .idle, let direction = draft?.seam.direction else { return false }
        let delta = shift ? 10 : 1
        switch (code, direction) {
        case (53, _): // Esc。もう反映した後は「完了」と同じ。まだ何も変えていなければ、そのままやめる。
            if keyTimer != nil, state == .placed { settle() }
            if state != .idle { end(.finished) }
        case (36, _), (76, _): confirm() // Return と Enter
        case (126, .sideBySide), (123, .stacked): nudge(pointedSide, -delta) // ↑ ←
        case (125, .sideBySide), (124, .stacked): nudge(pointedSide, delta)  // ↓ →
        default: return false
        }
        return true
    }

    // MARK: 画面のつながり方が変わった

    func screensChanged() {
        guard state != .idle, let base else { return }
        guard let now = port.read().arrangement else { return end(.failed(.interrupted)) }
        let isSame = ArrangementChanger.sameFrames(base, now)
        if state == .line, isSettling, !isSame, ArrangementRecord(base).fits(now) {
            // 並べ替えたことの知らせ。Mac が位置を直していたら、直した位置で線を出し直す。
            return beginStep()
        }
        guard isSame || (state == .placed && ArrangementRecord(base).fits(now)) else { return end(.failed(.interrupted)) }
        // 自分が書いたことによる知らせ。Mac が位置を直していることもあるので、読み直す。
        self.base = now
        fitWindows()
        onChange()
        if !isSame, !isSliding { startTrail() }
    }

    // MARK: 線と板を出す

    private func display(_ side: EdgeMap.Side) -> DisplayID? { side == .first ? seam?.first : seam?.second }

    private func showLines() {
        guard let base, let draft else { return }
        closeLines()
        let direction = draft.seam.direction
        lineViews = [EdgeMap.Side.first, .second].map { side in
            let d = base[display(side)!]!
            let view = LineView(side: side, direction: direction, scale: d.scale(direction)!, name: texts.name(d, in: base), position: draft.position(side), texts: texts,
                                size: NSSize(width: d.frame.width, height: d.frame.height))
            view.onGrab = { [weak self] in self?.grab($0) }
            view.onDrag = { [weak self] handle, delta in
                switch handle {
                case .line: self?.slide(side, delta)
                case .end(let end): self?.slide(end, on: side, delta)
                }
            }
            view.onRelease = { [weak self] in self?.release() }
            view.onNudge = { [weak self] in self?.nudge(side, $0) }
            return view
        }
        showMarks()
        guard mode != .none else { return }
        lineWindows = lineViews.compactMap { view in
            display(view.side).flatMap(MacDisplays.windowFrame(of:)).map { OverlayWindow(frame: $0, view: view) }
        }
        lineWindows.forEach { mode.present($0, asKey: false) }
        mends = 0
        startWatch()
    }

    /// 配置を変えると、画面と一緒に窓の場所も変わる。線の窓は出し直さず、画面に重ね直すだけにして、ちらつかせない。
    private func fitWindows() {
        mends = 0
        for window in lineWindows {
            guard let view = window.contentView as? LineView, let frame = display(view.side).flatMap(MacDisplays.windowFrame(of:)), window.frame != frame else { continue }
            window.setFrame(frame, display: true)
        }
        placeCard()
    }

    /// 線を出している間、線の窓と板が、決めた場所に見えているかを確かめ続ける。
    /// 配置を書いた後や、画面がつながった直後は、Mac が窓を動かすのがいつになるか分からない。ほかのアプリが全画面になることもある。
    private func startWatch() {
        guard watch == nil else { return }
        let timer = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.mendWindows() } }
        RunLoop.main.add(timer, forMode: .common)
        watch = timer
    }

    func mendWindows() {
        ticks += 1
        // 何度直しても Mac が受け付けないときは、線を揺らし続けないように、約2秒に1回だけにする。
        guard !isSliding, mends < 8 || ticks % 8 == 0 else { return }
        var isFine = true
        for window in lineWindows {
            guard let view = window.contentView as? LineView, let frame = display(view.side).flatMap(MacDisplays.windowFrame(of:)) else { continue }
            isFine = Placed.mend(window, to: frame) && isFine
        }
        placeCard()
        if let panel { isFine = Placed.mend(panel, to: panel.frame) && isFine }
        mends = isFine ? 0 : mends + 1
        if !isFine { allMends += 1 }
    }

    private func startTrail() {
        guard let seam, let base else { return }
        trail.start(base, seam: seam, show: { [weak self] parts in
            for view in self?.lineViews ?? [] {
                guard let part = parts.first(where: { $0.display == self?.display(view.side) }) else { view.trail.fade(after: 0); continue }
                view.trail.show(part.points)
            }
        }, hide: { [weak self] in self?.lineViews.forEach { $0.trail.fade(after: 0.4) } })
    }

    private var cardSide: EdgeMap.Side { seam.flatMap { seam in base.map { Card.side(of: seam, in: $0) } } ?? .first }

    private func showCard() {
        let card = self.card ?? Card(texts, undo: { [weak self] in self?.end(.undone) }, done: { [weak self] in self?.confirm() })
        self.card = card
        // 3台以上では、どの2台の線かを書く。残りの画面に線が出ないのは、まちがいではない。
        if let seam, let base, base.displays.count > 2 { card.tell(texts.between(texts.name(base[seam.first]!, in: base), texts.name(base[seam.second]!, in: base))) }
        showMarks()
        panel?.setContentSize(card.frame.size)
        guard mode != .none else { return }
        let panel = self.panel ?? CardPanel(card)
        if self.panel == nil {
            self.panel = panel
            // 自分のアプリに届いたキーだけを見る。許可は要らない。
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self, event.window === self.panel else { return event }
                return self.handleKey(code: event.keyCode, shift: event.modifierFlags.contains(.shift)) ? nil : event
            }
        }
        placeCard()
        mode.present(panel, asKey: true)
        if mode == .visible {
            NSAccessibility.post(element: panel, notification: .announcementRequested, userInfo: [
                .announcement: texts.connect, .priority: NSAccessibilityPriorityLevel.high.rawValue,
            ])
        }
    }

    private func placeCard() {
        guard let panel, let card, let draft, let screen = display(cardSide).flatMap(MacDisplays.windowFrame(of:)) else { return }
        let size = card.frame.size
        let place = Card.place(size, screen: screen.size, line: CGFloat(draft.position(cardSide)), direction: draft.seam.direction,
                               seamAtEnd: cardSide == .first, wasAfter: cardIsAfterLine)
        cardIsAfterLine = place.after
        let origin = NSPoint(x: screen.minX + place.origin.x, y: screen.maxY - place.origin.y - size.height)
        if panel.frame.origin != origin { panel.setFrameOrigin(origin) }
    }
}
