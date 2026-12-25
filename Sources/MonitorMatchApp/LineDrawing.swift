import AppKit
import MonitorMatchCore

/// 線の太さ。机の上での太さ（mm）で決めるので、1ポイントの大きさが違う2台でも同じ太さに見え、つながると1本になる。
enum LineSize {
    static let core = 1.4
    /// 両側に付ける細い縁。
    static let rim = 0.4
    /// 線と一緒に動く、短い線。どちらの画面でも、線から同じ長さごとに、両方の画面がある所にだけ出す。合っていれば、全部がとなりとつながる。
    static let tick = 0.5
    static let tickRim = 0.25
    static let tickEvery = 40.0
    /// 接している所が短いと、40mm ごとでは1本も入らないことがあるので、半分にする。それより細かくすると、1本ずれてつながっても気付けない。
    static func tickEvery(_ edges: EdgePair) -> Double {
        let c = edges.contact
        return (c.end - c.start) * min(edges.firstScale, edges.secondScale) < 160 ? tickEvery / 2 : tickEvery
    }
    /// 境目からの長さ。
    static let tickLength = 15.0
    static let knob = 10.0
    /// 境目から取っ手まで。つながったかを見る所は空けておく。
    static let knobInset = 45.0
    /// 線からこの長さ（ポイント）までなら、どこでもつかめる。取っ手（半径24まで）も入る。
    static let grip: CGFloat = 28
}

/// 線と取っ手。色だけの層を重ねて作り、動かすときは入れ物の場所を変えるだけなので、手の動きに遅れない。
final class LineMark: CALayer {
    let core = CALayer()
    private let rim = CALayer()
    /// 短い線の、縁と芯。
    private let ticks = [CAShapeLayer(), CAShapeLayer()]
    private let knob = CALayer()
    private let arrows = CAShapeLayer()
    private let direction: SeamDirection, side: EdgeMap.Side
    /// 1ポイントの mm。
    private let scale: CGFloat
    /// 短い線の間隔（mm）。
    private let every: Double
    /// 短い線を出す範囲。線からの mm。
    var shared: ClosedRange<Double>? { didSet { if indexes != drawn { drawTicks() } } }
    private var size = CGSize.zero
    private var drawn: [Int] = []

    init(side: EdgeMap.Side, direction: SeamDirection, scale: Double, every: Double = LineSize.tickEvery) {
        self.side = side; self.direction = direction; self.scale = scale; self.every = every
        super.init()
        rim.backgroundColor = Ink.rim.cgColor
        core.backgroundColor = Ink.line.cgColor
        let d = min(max(LineSize.knob / scale, 36), 48), r = d / 2
        knob.bounds = CGRect(x: 0, y: 0, width: d, height: d)
        knob.cornerRadius = r
        knob.backgroundColor = Ink.line.cgColor
        knob.borderColor = Ink.rim.cgColor
        knob.borderWidth = LineSize.rim / scale
        // 両向きの矢印。左右の並びなら上下、上下の並びなら左右。
        let long = r * 0.5, wing = r * 0.27, path = CGMutablePath()
        for sign in [-1, 1] as [CGFloat] {
            path.addLines(between: [(-wing, sign * (long - wing)), (0, sign * long), (wing, sign * (long - wing))].map { x, y in
                direction == .sideBySide ? CGPoint(x: r + x, y: r + y) : CGPoint(x: r + y, y: r + x)
            })
        }
        arrows.frame = knob.bounds
        arrows.path = path
        arrows.fillColor = nil
        arrows.strokeColor = Ink.rim.cgColor
        arrows.lineWidth = r * 0.125
        arrows.lineCap = .round
        arrows.lineJoin = .round
        arrows.contentsScale = 2
        knob.addSublayer(arrows)
        for (layer, color) in zip(ticks, [Ink.rim, Ink.line]) { layer.fillColor = color.cgColor }
        (ticks + [rim, core, knob]).forEach(addSublayer)
    }
    override init(layer: Any) {
        let other = layer as! LineMark
        side = other.side; direction = other.direction; scale = other.scale; every = other.every
        super.init(layer: layer)
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// 画面の大きさに合わせる。
    func fit(_ size: CGSize) {
        let sideways = direction == .sideBySide, length = sideways ? size.width : size.height
        func band(_ mm: Double) -> CGRect {
            let t = mm / scale
            return sideways ? CGRect(x: 0, y: -t / 2, width: length, height: t) : CGRect(x: -t / 2, y: 0, width: t, height: length)
        }
        rim.frame = band(LineSize.core + LineSize.rim * 2)
        core.frame = band(LineSize.core)
        let inset = LineSize.knobInset / scale, at = side == .first ? length - inset : inset
        knob.position = sideways ? CGPoint(x: at, y: 0) : CGPoint(x: 0, y: at)
        self.size = size
        drawTicks()
    }

    /// 出す短い線の番号。範囲が決まっていなければ、線が画面の端にあっても反対の端まで届くように、両側へ画面の長さの分だけ並べる。
    private var indexes: [Int] {
        let count = Int((direction == .sideBySide ? size.height : size.width) * scale / every) + 1
        // 画面の端ぎりぎりの線は、端に隠れて片方だけに見えることがあるので出さない。
        return (-count...count).filter { i in i != 0 && shared.map { $0.lowerBound + 1 <= Double(i) * every && Double(i) * every <= $0.upperBound - 1 } ?? true }
    }

    private func drawTicks() {
        drawn = indexes
        let sideways = direction == .sideBySide, reach = LineSize.tickLength / scale, from = side == .first ? (sideways ? size.width : size.height) - reach : 0
        for (layer, mm) in zip(ticks, [LineSize.tick + LineSize.tickRim * 2, LineSize.tick]) {
            let t = mm / scale, path = CGMutablePath()
            for i in drawn {
                let y = CGFloat(i) * every / scale - t / 2
                path.addRect(sideways ? CGRect(x: from, y: y, width: reach, height: t) : CGRect(x: y, y: from, width: t, height: reach))
            }
            layer.path = path
        }
    }

    /// 短い線の場所。境目に沿った向きの、線からの長さ（ポイント）。
    var tickOffsets: [CGFloat] {
        guard let path = ticks[1].path else { return [] }
        var found: [CGFloat] = []
        path.applyWithBlock { e in
            if e.pointee.type == .moveToPoint { found.append(direction == .sideBySide ? e.pointee.points[0].y : e.pointee.points[0].x) }
        }
        return found.map { $0 + LineSize.tick / scale / 2 }
    }

    func move(to along: Int) { position = direction == .sideBySide ? CGPoint(x: 0, y: along) : CGPoint(x: along, y: 0) }
}

/// カーソルが通った跡の、1台の画面に描く分。境目から離れるほど薄くなる。
final class TrailView: NSView {
    private var points: [NSPoint] = []
    private let core: CGFloat, rim: CGFloat, reach: CGFloat

    init(scale: CGFloat) {
        core = 0.8 / scale
        rim = 0.35 / scale
        reach = CrossingTrail.reach / scale
        super.init(frame: .zero)
        wantsLayer = true
        isHidden = true
        setAccessibilityElement(false)
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }

    /// 点は、画面の左上から。境目に近い順。
    func show(_ next: [CursorPoint]) {
        let global = next.map { NSPoint(x: $0.x, y: $0.y) }
        guard let first = global.first else { return fade(after: 0) }
        let pad = core / 2 + rim + 1
        let box = global.reduce(NSRect(origin: first, size: .zero)) { $0.union(NSRect(origin: $1, size: .zero)) }.insetBy(dx: -pad, dy: -pad)
        frame = box
        points = global.map { NSPoint(x: $0.x - box.minX, y: $0.y - box.minY) }
        layer?.removeAllAnimations()
        alphaValue = 1
        isHidden = false
        needsDisplay = true
    }

    func fade(after: TimeInterval) {
        guard !isHidden else { return }
        guard after > 0 else { return isHidden = true }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = after
            animator().alphaValue = 0
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard points.count > 1, let context = NSGraphicsContext.current?.cgContext else { return }
        let path = CGMutablePath()
        path.addLines(between: points)
        let start = points[0], end = points.last!
        // 向きに関わらず、境目からの遠さで薄くする。
        let length = max(hypot(end.x - start.x, end.y - start.y), 1), k = reach / length
        let far = CGPoint(x: start.x + (end.x - start.x) * k, y: start.y + (end.y - start.y) * k)
        for (width, color) in [(core + rim * 2, Ink.rim), (core, Ink.line)] {
            guard let color = color.usingColorSpace(.sRGB), let fade = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                                        colors: [color.cgColor, color.withAlphaComponent(0).cgColor] as CFArray, locations: [0.25, 1]) else { continue }
            context.saveGState()
            context.addPath(path.copy(strokingWithWidth: width, lineCap: .butt, lineJoin: .round, miterLimit: 4))
            context.clip()
            context.drawLinearGradient(fade, start: start, end: far, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
            context.restoreGState()
        }
    }
}

/// 線を合わせている間、1台の画面を覆う絵。どちらの画面でも、線のどこをつかんでも動かせる。
final class LineView: NSView {
    let side: EdgeMap.Side
    private let direction: SeamDirection
    private let texts: Texts
    let mark: LineMark
    let trail: TrailView
    var position: Int {
        didSet {
            guard position != oldValue else { return }
            still { mark.move(to: position) }
            tellPosition()
            if last == nil { updateTrackingAreas() }
        }
    }

    /// 2本の線の、いまの関係。短い線は、両方の画面がある所にだけ出す。
    func share(_ draft: AlignmentDraft) { still { mark.shared = draft.shared } }

    var onGrab: () -> Void = {}
    /// つかんで動かしている間。
    var onDrag: (Int) -> Void = { _ in }
    var onRelease: () -> Void = {}
    /// 読み上げの操作で、少しずつ動かしたとき。
    var onNudge: (Int) -> Void = { _ in }
    private var last: Int?

    /// `scale` は、1ポイントの mm。
    init(side: EdgeMap.Side, direction: SeamDirection, scale: Double, name: String, position: Int, texts: Texts, size: NSSize, every: Double = LineSize.tickEvery) {
        self.side = side; self.direction = direction; self.position = position; self.texts = texts
        mark = LineMark(side: side, direction: direction, scale: scale, every: every)
        trail = TrailView(scale: scale)
        super.init(frame: NSRect(origin: .zero, size: size))
        let canvas = Canvas(frame: bounds)
        canvas.autoresizingMask = [.width, .height]
        canvas.layer!.addSublayer(mark)
        addSubview(canvas)
        addSubview(trail)
        still {
            mark.fit(size)
            mark.move(to: position)
        }
        setAccessibilityElement(true)
        setAccessibilityRole(.slider)
        setAccessibilityLabel(texts.line(name))
        tellPosition()
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// 線の層を載せる所。層の上下の向きは、Mac が `isFlipped` に合わせるので、ここで左上を原点にする。
    private final class Canvas: NSView {
        override init(frame: NSRect) {
            super.init(frame: frame)
            layer = CALayer()
            wantsLayer = true
            setAccessibilityElement(false)
        }
        @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }
        override var isFlipped: Bool { true }
    }

    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    /// 線も取っ手も、この絵の一部として受け取る。
    override func hitTest(_ point: NSPoint) -> NSView? { super.hitTest(point) == nil ? nil : self }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        still { mark.fit(newSize) }
    }

    /// 層の値を、勝手な動きを付けずに変える。
    private func still(_ change: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        change()
        CATransaction.commit()
    }

    // MARK: 読み上げ

    private func tellPosition() {
        setAccessibilityValue(texts.lineValue(position, of: Int(direction == .sideBySide ? bounds.height : bounds.width)))
    }

    override func accessibilityPerformIncrement() -> Bool { onNudge(1); return true }
    override func accessibilityPerformDecrement() -> Bool { onNudge(-1); return true }

    // MARK: マウス

    /// 押すとつかめる所。
    var grip: NSRect {
        let at = CGFloat(position), reach = LineSize.grip
        return direction == .sideBySide ? NSRect(x: 0, y: at - reach, width: bounds.width, height: reach * 2) : NSRect(x: at - reach, y: 0, width: reach * 2, height: bounds.height)
    }

    private func along(_ event: NSEvent) -> Int {
        let p = convert(event.locationInWindow, from: nil)
        return Int((direction == .sideBySide ? p.y : p.x).rounded())
    }

    override func mouseDown(with event: NSEvent) {
        guard grip.contains(convert(event.locationInWindow, from: nil)) else { return }
        last = along(event)
        onGrab()
    }

    override func mouseDragged(with event: NSEvent) {
        guard let last else { return }
        let now = along(event)
        self.last = now
        if now != last { onDrag(now - last) }
    }

    override func mouseUp(with event: NSEvent) {
        guard last != nil else { return }
        last = nil
        updateTrackingAreas()
        onRelease()
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: grip.intersection(bounds), options: [.cursorUpdate, .mouseEnteredAndExited, .activeAlways], owner: self))
    }

    override func cursorUpdate(with event: NSEvent) { (direction == .sideBySide ? NSCursor.resizeUpDown : .resizeLeftRight).set() }
    override func mouseExited(with event: NSEvent) { if last == nil { NSCursor.arrow.set() } }
}
