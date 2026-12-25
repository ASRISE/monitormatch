import AppKit
import MonitorMatchCore

/// 触れる図。画面をつかんで動かすと並べ替え、ダブルクリックすると大きさを入れられる。
/// ふだんの絵は `DeskMap` が描く。画面を動かしている間だけ、置いた後の図に替える。
final class ArrangeMap: NSView {
    struct Actions {
        /// 離した。
        var drop: (Rearranger.Option) -> Void = { _ in }
        /// ダブルクリックした。
        var size: (DisplayID) -> Void = { _ in }
    }

    private let arrangement: Arrangement
    private let fits: [Seam: EdgeFit]
    private let texts: Texts
    private let actions: Actions
    private let resting: DeskMap
    private(set) var tiles: [ScreenTile] = []
    private(set) var stage: ArrangeStage?
    private(set) var drag: MapDrag?
    private var pressed: (id: DisplayID, at: NSPoint)?

    init(_ arrangement: Arrangement, fits: [Seam: EdgeFit], looks: [Seam: DeskMap.Look], label: String, texts: Texts, size: NSSize, actions: Actions) {
        self.arrangement = arrangement; self.fits = fits; self.texts = texts; self.actions = actions
        let gap = MapGeometry.gap(arrangement), rects = DeskLayout.rects(arrangement, fits: fits, gap: gap), map = MapGeometry(rects, gap: gap, in: size)
        resting = DeskMap(arrangement, looks: looks, rects: rects, map: map, hint: Rearranger.joining(arrangement, fits: fits, gap: gap), label: label, size: size)
        super.init(frame: NSRect(origin: .zero, size: size))
        translatesAutoresizingMaskIntoConstraints = false
        widthAnchor.constraint(equalToConstant: size.width).isActive = true
        heightAnchor.constraint(equalToConstant: size.height).isActive = true
        addSubview(resting)

        // 読み上げと Tab の順は、左から右・上から下。
        for d in arrangement.displays.sorted(by: { ($0.frame.x, $0.frame.y) < ($1.frame.x, $1.frame.y) }) {
            // 名前は、上下の境目の線と重ならない側に書く。
            let isBelow = arrangement.seams.contains { $0.direction == .stacked && $0.second == d.id } && !arrangement.seams.contains { $0.direction == .stacked && $0.first == d.id }
            let tile = ScreenTile(d.id, name: texts.name(d, in: arrangement), shows: arrangement.displays.count > 2 ? (isBelow ? .bottom : .top) : nil, texts: texts, map: self)
            tile.frame = map.view(rects[d.id]!)
            tiles.append(tile)
            addSubview(tile)
        }
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }

    // MARK: どの画面をつかむか

    /// すき間を押したときに、つかめる遠さ。
    static let reach: CGFloat = 12

    /// その場所でつかむ画面。画面の上ならその画面、すき間なら、いちばん近い画面。
    func tile(at point: NSPoint) -> ScreenTile? {
        func far(_ r: NSRect) -> CGFloat { hypot(max(r.minX - point.x, 0, point.x - r.maxX), max(r.minY - point.y, 0, point.y - r.maxY)) }
        return tiles.filter { far($0.frame) <= Self.reach }.min { far($0.frame) < far($1.frame) }
    }

    /// 名前や線の上でも、すき間でも、つかむ画面が受け取る。
    override func hitTest(_ point: NSPoint) -> NSView? { tile(at: convert(point, from: superview)) }

    /// カーソルが乗っている画面。つかめると分かるように、縁を青くする。
    private(set) var hovered: ScreenTile? {
        didSet {
            guard hovered !== oldValue else { return }
            oldValue?.needsDisplay = true
            hovered?.needsDisplay = true
        }
    }

    func hover(at point: NSPoint?) { hovered = drag == nil ? point.flatMap(tile) : nil }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }
    override func mouseEntered(with event: NSEvent) { hover(at: convert(event.locationInWindow, from: nil)) }
    override func mouseMoved(with event: NSEvent) { hover(at: convert(event.locationInWindow, from: nil)) }
    override func mouseExited(with event: NSEvent) { hover(at: nil) }
    override func resetCursorRects() {
        for tile in tiles { addCursorRect(tile.frame.insetBy(dx: -Self.reach, dy: -Self.reach).intersection(bounds), cursor: .openHand) }
    }

    // MARK: つかむ・動かす・離す

    var isDragging: Bool { drag != nil }

    func press(_ id: DisplayID, at point: NSPoint) { pressed = (id, point) }

    func pull(to point: NSPoint) {
        if drag == nil {
            // 押しただけのぶれでは、動かし始めない。図の上の7ポイントは、実物では100ポイントほどにもなる。
            guard let pressed, MapDrag.isPull(from: pressed.at, to: point) else { return }
            begin(MapDrag(arrangement, fits: fits, moving: pressed.id, at: pressed.at, in: bounds.size))
        }
        drag?.move(to: point)
        NSCursor.closedHand.set()
        show()
    }

    func letGo() {
        pressed = nil
        if drag != nil { finish() }
    }

    /// ダブルクリックと、読み上げの操作。
    func askSize(_ id: DisplayID) {
        pressed = nil
        actions.size(id)
    }

    private func begin(_ next: MapDrag?) {
        guard let next else { return }
        drag = next
        hovered = nil
        let stage = ArrangeStage(arrangement, moving: next.moving, open: next.rearranger.openEdges, names: Dictionary(uniqueKeysWithValues: tiles.map { ($0.id, ($0.name, $0.side ?? .top)) }))
        stage.frame = bounds
        stage.start(from: next.frames)
        self.stage = stage
        // つかんでいる間も操作を受け取り続けるので、消さずに見えなくする。
        resting.isHidden = true
        tiles.forEach { $0.alphaValue = 0 }
        addSubview(stage, positioned: .below, relativeTo: tiles.first)
    }

    private func show() {
        guard let drag else { return }
        stage?.show(drag.frames, ghost: drag.ghost, after: drag.option.arrangement)
    }

    private func finish() {
        guard let option = drag?.option else { return }
        _ = Unmanaged.passRetained(self).autorelease() // 離した結果、図が作り直される
        cancel()
        actions.drop(option)
    }

    /// 動かすのをやめて、ふだんの図に戻す。動かしていなければ false。
    @discardableResult func cancel() -> Bool {
        pressed = nil
        guard drag != nil else { return false }
        drag = nil
        window?.invalidateCursorRects(for: self)
        stage?.stop()
        stage?.removeFromSuperview()
        stage = nil
        resting.isHidden = false
        tiles.forEach { $0.alphaValue = 1 }
        return true
    }

    // MARK: キーと読み上げ

    /// 矢印キーで置き方を選び、Return で決め、Esc でやめる。受け取ったら true。
    func key(_ code: UInt16, on id: DisplayID) -> Bool {
        let arrows: [UInt16: Rearranger.Arrow] = [123: .left, 124: .right, 125: .down, 126: .up]
        if let arrow = arrows[code] {
            step(arrow, id)
            return true
        }
        switch code {
        case 36, 76, 49: // Return・Enter・スペース
            guard drag != nil else { return false }
            finish()
            return true
        case 53: return cancel()
        default: return false
        }
    }

    private func step(_ arrow: Rearranger.Arrow, _ id: DisplayID) {
        if drag == nil {
            begin(MapDrag(arrangement, fits: fits, moving: id, at: nil, in: bounds.size))
        }
        if drag?.press(arrow) != true { NSSound.beep() }
        show()
        if let drag { tell(describe(drag.option)) }
    }

    /// 読み上げの操作。1回で、その向きのとなりへ移す。
    func move(_ id: DisplayID, _ arrow: Rearranger.Arrow) -> Bool {
        guard drag == nil, let r = Rearranger(arrangement, moving: id, fits: fits, gap: MapGeometry.gap(arrangement)), let option = r.option(arrow, from: nil) else { return false }
        actions.drop(option)
        return true
    }

    /// いま選んでいる置き方を、となりの画面の名前で言う。
    func describe(_ option: Rearranger.Option) -> String {
        guard !option.isUnchanged, let id = drag?.moving else { return texts.arrangeUnchanged }
        let a = option.arrangement
        return a.seams.filter { $0.contains(id) }.map { seam in
            texts.beside(texts.name(a[seam.first == id ? seam.second : seam.first]!, in: arrangement), seam.direction, before: seam.first == id)
        }.joined(separator: texts.listComma)
    }

    private func tell(_ words: String) {
        guard let window else { return }
        NSAccessibility.post(element: window, notification: .announcementRequested, userInfo: [.announcement: words, .priority: NSAccessibilityPriorityLevel.high.rawValue])
    }
}

/// 図の画面1台分の、つかむ所。
final class ScreenTile: NSView {
    let id: DisplayID, name: String
    let side: MapScreen.Side?
    private weak var map: ArrangeMap?

    init(_ id: DisplayID, name: String, shows side: MapScreen.Side?, texts: Texts, map: ArrangeMap) {
        self.id = id; self.name = name; self.side = side; self.map = map
        super.init(frame: .zero)
        toolTip = texts.screenTip(name)
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel(name)
        setAccessibilityHelp(texts.arrangeHelp)
        setAccessibilityCustomActions([(texts.moveLeft, Rearranger.Arrow.left), (texts.moveRight, .right), (texts.moveUp, .up), (texts.moveDown, .down)].map { title, arrow in
            NSAccessibilityCustomAction(name: title) { [weak self] in self.flatMap { $0.map?.move($0.id, arrow) } ?? false }
        } + [NSAccessibilityCustomAction(name: texts.enterSize) { [weak self] in
            guard let self, let map = self.map else { return false }
            map.askSize(self.id)
            return true
        }])
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        if map?.hovered === self {
            let edge = MapScreen.shape(bounds.insetBy(dx: 0.5, dy: 0.5))
            edge.lineWidth = 2
            Ink.line.setStroke()
            edge.stroke()
        }
        if let side { MapScreen.write(name, in: bounds, side) }
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { map.map { $0.press(id, at: $0.convert(event.locationInWindow, from: nil)) } }
    override func mouseDragged(with event: NSEvent) { map.map { $0.pull(to: $0.convert(event.locationInWindow, from: nil)) } }
    override func mouseUp(with event: NSEvent) {
        // 2回目の押しで動かしていなければ、ダブルクリック。
        if event.clickCount == 2, map?.isDragging == false { map?.askSize(id) } else { map?.letGo() }
    }

    // 押しただけでは、キーの行き先を示す枠を出さない。
    override var acceptsFirstResponder: Bool { NSApp.currentEvent?.type != .leftMouseDown }
    override func keyDown(with event: NSEvent) {
        if map?.key(event.keyCode, on: id) != true { super.keyDown(with: event) }
    }
    override func resignFirstResponder() -> Bool {
        map?.cancel()
        return super.resignFirstResponder()
    }
    override var focusRingMaskBounds: NSRect { bounds }
    override func drawFocusRingMask() { NSBezierPath(roundedRect: bounds, xRadius: 6, yRadius: 6).fill() }
}

/// 動かしている間の図。置ける辺と、離すと収まる所を青で見せ、つかんだ画面をカーソルに付ける。
final class ArrangeStage: NSView {
    private let arrangement: Arrangement
    private let moving: DisplayID
    private let open: [Rearranger.Edge]
    private let names: [DisplayID: (String, MapScreen.Side)]
    /// いま描いている場所と、向かう先。
    private var shown: [DisplayID: NSRect] = [:]
    private var goal: [DisplayID: NSRect] = [:]
    private var ghost: NSRect?
    /// 離した後の並び。
    private var after: Arrangement
    private var timer: Timer?

    init(_ arrangement: Arrangement, moving: DisplayID, open: [Rearranger.Edge], names: [DisplayID: (String, MapScreen.Side)]) {
        self.arrangement = arrangement; self.moving = moving; self.open = open; self.names = names
        after = arrangement
        super.init(frame: .zero)
        setAccessibilityElement(false)
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func start(from frames: [DisplayID: NSRect]) { shown = frames; goal = frames }

    func show(_ frames: [DisplayID: NSRect], ghost: NSRect?, after: Arrangement) {
        goal = frames
        self.after = after
        self.ghost = ghost
        needsDisplay = true
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion { return settle() }
        guard timer == nil, shown != goal else { return }
        let timer = Timer(timeInterval: 1 / 60, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.advance() } }
        // つかんでいる間も動くように。
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    /// 動きを飛ばして、行き先の絵にする。
    func settle() {
        shown = goal
        stop()
        needsDisplay = true
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    private func advance() {
        var isDone = true
        for (id, to) in goal {
            guard let from = shown[id] else { shown[id] = to; continue }
            func near(_ a: CGFloat, _ b: CGFloat) -> CGFloat {
                if abs(b - a) < 0.4 { return b }
                isDone = false
                return a + (b - a) * 0.32
            }
            shown[id] = NSRect(x: near(from.minX, to.minX), y: near(from.minY, to.minY), width: near(from.width, to.width), height: near(from.height, to.height))
        }
        needsDisplay = true
        if isDone { stop() }
    }

    override func draw(_ dirtyRect: NSRect) {
        func outline(_ r: NSRect, _ width: CGFloat) {
            let line = MapScreen.shape(r)
            line.lineWidth = width
            Ink.line.setStroke()
            line.stroke()
        }
        let seams = MovePlanner.steps(after)
        func passage(_ seam: Seam) -> MapPassage? { MapPassage(seam, in: after, shown, isAligned: false) }
        for seam in seams where !seam.contains(moving) { passage(seam)?.draw() }
        for d in arrangement.displays where d.id != moving {
            guard let r = shown[d.id] else { continue }
            MapScreen.draw(r, isLaptop: d.isLaptop)
            names[d.id].map { MapScreen.write($0.0, in: r, $0.1) }
        }
        // 置ける辺。
        for edge in open {
            guard let r = shown[edge.display] else { continue }
            let along = edge.direction == .sideBySide, inset = min(10, (along ? r.height : r.width) * 0.2), t: CGFloat = 2
            Ink.line.setFill()
            (along ? NSRect(x: edge.isEnd ? r.maxX - t / 2 : r.minX - t / 2, y: r.minY + inset, width: t, height: r.height - inset * 2)
                   : NSRect(x: r.minX + inset, y: edge.isEnd ? r.maxY - t / 2 : r.minY - t / 2, width: r.width - inset * 2, height: t)).fill()
        }
        // 離すと収まる所。
        let isLaptop = arrangement[moving]?.isLaptop == true
        if let r = shown[moving] {
            Ink.line.withAlphaComponent(0.25).setFill()
            MapScreen.shape(r).fill()
            outline(r, 2)
            if isLaptop {
                Ink.line.setFill()
                MapScreen.deck(r).fill()
            }
            if ghost == nil { names[moving].map { MapScreen.write($0.0, in: r, $0.1) } }
        }
        if let inside = ghost {
            NSColor.windowBackgroundColor.withAlphaComponent(0.8).setFill()
            MapScreen.shape(inside).fill()
            MapScreen.draw(inside, isLaptop: isLaptop)
            names[moving].map { MapScreen.write($0.0, in: inside, $0.1) }
        }
        // 離すと通れるようになる所。
        for seam in seams where seam.contains(moving) { passage(seam)?.draw(isNew: true) }
    }
}
