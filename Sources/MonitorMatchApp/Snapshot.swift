import AppKit
import MonitorMatchCore

/// 画面に窓を出さずに、各画面の絵を PNG に書き出す。
@MainActor
public enum Snapshot {
    public enum Screen: String, CaseIterable, Sendable {
        // 窓。
        case window, windowNew = "window-new", windowUndo = "window-undo", windowOff = "window-off", windowStacked = "window-stacked"
        case windowThree = "window-three", windowRow = "window-row", windowHover = "window-hover", windowPartly = "window-partly", windowFour = "window-four", windowFive = "window-five"
        // MacBook と、斜めの並び。`-new` は、まだ合わせていないとき。
        case windowBeside = "window-beside", windowShifted = "window-shifted", windowUnder = "window-under", windowDiagonal = "window-diagonal", windowCorner = "window-corner"
        case windowBesideNew = "window-beside-new", windowStackedNew = "window-stacked-new", windowShiftedNew = "window-shifted-new", windowUnderNew = "window-under-new", windowDiagonalNew = "window-diagonal-new"
        case windowNotice = "window-notice", windowApproval = "window-approval", windowOnlyOne = "window-only-one", windowMirrored = "window-mirrored"
        // 図の画面をつかんで動かしている間。
        case arrangeRow = "arrange-row", arrangeRowSmall = "arrange-row-small", arrange, arrangeAbove = "arrange-above", arrangeInsert = "arrange-insert", arrangeFive = "arrange-five", arrangeKeys = "arrange-keys"
        case arrangeDiagonal = "arrange-diagonal", arrangeCorner = "arrange-corner"
        // 確認。
        case size, sizeUnknown = "size-unknown", closing
        // 線を合わせる所。
        case card, cardThree = "card-three", cardEnds = "card-ends"
        case line, done, lineNear = "line-near", doneNear = "done-near", lineStacked = "line-stacked", doneStacked = "done-stacked", lineSide = "line-side", lineRow = "line-row", doneRow = "done-row"
        case lineBeside = "line-beside", lineShifted = "line-shifted", lineUnder = "line-under", lineDiagonal = "line-diagonal"
        case doneBeside = "done-beside", doneShifted = "done-shifted", doneUnder = "done-under", doneDiagonal = "done-diagonal"
        // 白い窓・暗い窓・写真の壁紙の上での見え方。
        case lineOnWhite = "line-on-white", lineOnDark = "line-on-dark", lineOnPhoto = "line-on-photo"
        case doneOnWhite = "done-on-white", doneOnDark = "done-on-dark"
        // 座った所から見た絵。手前や奥、斜めに置いた画面で、線を合わせる前・1本目の後・端の線の後。
        case seatNear0 = "seat-near-0", seatNear1 = "seat-near-1", seatNear2 = "seat-near-2"
        case seatInward0 = "seat-inward-0", seatInward1 = "seat-inward-1", seatInward2 = "seat-inward-2"
        case seatLean0 = "seat-lean-0", seatLean1 = "seat-lean-1", seatLean2 = "seat-lean-2", seatLean3 = "seat-lean-3"
        case seatStacked0 = "seat-stacked-0", seatStacked1 = "seat-stacked-1", seatStacked2 = "seat-stacked-2"
    }

    /// 1枚分の中身。本物と同じ部品を、架空の画面の組で組み立てる。
    enum Content {
        case page(NSView)
        case card(Card)
        case prompt(Prompt)
        case scene(DeskScene)
        case seat(SeatScene)

        @MainActor var view: NSView {
            switch self {
            case .page(let v): return v
            case .card(let v): return v
            case .prompt(let p):
                p.alert.layout()
                return p.alert.window.contentView!
            case .scene(let v): return v
            case .seat(let v): return v
            }
        }
    }

    public static func write(_ screen: Screen, language: Language, dark: Bool, to path: String) throws {
        NSApplication.shared.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        guard let data = picture(make(screen, Texts(language))).representation(using: .png, properties: [:]) else { throw CocoaError(.fileWriteUnknown) }
        try data.write(to: URL(fileURLWithPath: path))
    }

    static func make(_ screen: Screen, _ t: Texts) -> Content {
        switch screen {
        case .window: return .page(page(.two, t).view())
        case .windowNew: return .page(new(.two, t).view())
        case .windowUndo: return .page(page(.two, t) { $0.canUndo = true }.view())
        case .windowOff: return .page(page(.two, t) { $0.corrects = false }.view())
        case .windowStacked: return .page(page(.stacked, t).view())
        case .windowThree: return .page(page(.three, t).view())
        case .windowRow: return .page(page(.row, t).view())
        case .windowHover:
            let view = page(.row, t).view(), map = view.first(ArrangeMap.self)!, r = map.tiles.last!.frame
            map.hover(at: NSPoint(x: r.midX, y: r.midY))
            return .page(view)
        case .windowPartly: return .page(page(.five, t) { page in MovePlanner.steps(page.arrangement!)[2...].forEach { page.looks[$0] = nil } }.view())
        case .windowFour: return .page(page(.four, t).view())
        case .windowFive: return .page(page(.five, t).view())
        case .windowBeside: return .page(page(.beside, t).view())
        case .windowShifted: return .page(page(.shifted, t).view())
        case .windowUnder: return .page(page(.under, t).view())
        case .windowDiagonal: return .page(page(.diagonal, t).view())
        case .windowCorner: return .page(page(.corner, t).view())
        case .windowBesideNew: return .page(new(.beside, t).view())
        case .windowStackedNew: return .page(new(.stacked, t).view())
        case .windowShiftedNew: return .page(new(.shifted, t).view())
        case .windowUnderNew: return .page(new(.under, t).view())
        case .windowDiagonalNew: return .page(new(.diagonal, t).view())
        case .windowNotice: return .page(page(.two, t) { ($0.notice, $0.canUndo) = (.undoFailed, true) }.view())
        case .windowApproval: return .page(page(.two, t) { ($0.notice, $0.opensAtLogin) = (.loginApproval, true) }.view())
        case .windowOnlyOne: return .page(MainPage(texts: t, blocked: .onlyOne).view())
        case .windowMirrored: return .page(MainPage(texts: t, blocked: .mirrored).view())
        case .arrangeRow: return .page(dragging(.row, Sample.left, to: Sample.below, 430, 0, t))
        case .arrangeRowSmall: return .page(dragging(.row, Sample.below, to: Sample.left, 0, -260, t))
        case .arrange: return .page(dragging(.two, Sample.left, to: Sample.right, 480, 10, t))
        case .arrangeAbove: return .page(dragging(.two, Sample.left, to: Sample.right, 0, -240, t))
        case .arrangeInsert: return .page(dragging(.three, Sample.below, to: Sample.right, -230, 20, t))
        case .arrangeFive: return .page(dragging(.five, Sample.other, to: Sample.left, -430, 0, t))
        case .arrangeKeys: return .page(dragging(.side, Sample.below, keys: [125, 123], t))
        case .arrangeDiagonal: return .page(dragging(.two, Sample.right, to: Sample.left, 440, 250, t))
        case .arrangeCorner: return .page(dragging(.corner, Sample.right, to: Sample.left, 540, 200, t))
        case .size: return .prompt(Prompt(sizeOf: "Desk 27", inches: nil, reported: SizeMM(width: 602, height: 339), texts: t) { _ in })
        case .sizeUnknown: return .prompt(Prompt(sizeOf: "Desk 27", inches: nil, reported: nil, texts: t) { _ in })
        case .closing: return .prompt(Prompt(closing: t) {})
        case .card: return .card(Card(t, undo: {}, done: {}))
        case .cardEnds:
            let card = Card(t, undo: {}, done: {})
            _ = card.offerEnds(true)
            return .card(card)
        case .cardThree:
            let card = Card(t, undo: {}, done: {})
            card.tell(t.between("Desk 27", "Mobile 18"))
            return .card(card)
        case .line: return .scene(DeskScene(.two, off: 60, texts: t))
        case .done: return .scene(DeskScene(.two, off: 0, texts: t))
        case .lineNear: return .scene(DeskScene(.two, off: 60, texts: t, near: true))
        case .doneNear: return .scene(DeskScene(.two, off: 0, texts: t, near: true))
        case .lineStacked: return .scene(DeskScene(.stacked, off: 60, texts: t))
        case .doneStacked: return .scene(DeskScene(.stacked, off: 0, texts: t))
        case .lineSide: return .scene(DeskScene(.side, step: 1, off: 60, texts: t))
        case .lineRow: return .scene(DeskScene(.row, step: 1, off: 60, texts: t))
        case .doneRow: return .scene(DeskScene(.row, step: 1, off: 0, texts: t))
        case .lineBeside: return .scene(DeskScene(.beside, off: 60, texts: t))
        case .lineShifted: return .scene(DeskScene(.shifted, off: 60, texts: t))
        case .lineUnder: return .scene(DeskScene(.under, off: 60, texts: t))
        case .lineDiagonal: return .scene(DeskScene(.diagonal, off: 40, texts: t))
        case .doneBeside: return .scene(DeskScene(.beside, off: 0, texts: t))
        case .doneShifted: return .scene(DeskScene(.shifted, off: 0, texts: t))
        case .doneUnder: return .scene(DeskScene(.under, off: 0, texts: t))
        case .doneDiagonal: return .scene(DeskScene(.diagonal, off: 0, texts: t))
        case .lineOnWhite: return .scene(DeskScene(.two, off: 60, texts: t, near: true, on: .white))
        case .lineOnDark: return .scene(DeskScene(.two, off: 60, texts: t, near: true, on: .dark))
        case .lineOnPhoto: return .scene(DeskScene(.two, off: 60, texts: t, near: true, on: .photo))
        case .doneOnWhite: return .scene(DeskScene(.two, off: 0, texts: t, near: true, on: .white))
        case .doneOnDark: return .scene(DeskScene(.two, off: 0, texts: t, near: true, on: .dark))
        case .seatNear0, .seatNear1, .seatNear2, .seatInward0, .seatInward1, .seatInward2, .seatLean0, .seatLean1, .seatLean2, .seatLean3, .seatStacked0, .seatStacked1, .seatStacked2:
            let parts = screen.rawValue.split(separator: "-")
            return .seat(SeatScene(SeatScene.Place(rawValue: String(parts[1]))!, step: Int(parts[2])!, texts: t))
        }
    }

    /// 合わせ終えた机の、窓の中身。`change` で補正の入切などを変えると、図もそれに合わせる。
    static func page(_ sample: Sample, _ t: Texts, _ change: (inout MainPage) -> Void = { _ in }) -> MainPage {
        let a = sample.arrangement
        var page = MainPage(texts: t, arrangement: a)
        for seam in a.seams {
            page.fits[seam] = a.edges(of: seam)?.assumedFit
            page.looks[seam] = .aligned
        }
        change(&page)
        if !page.corrects { page.looks = page.looks.mapValues { _ in .off } }
        return page
    }

    /// まだ合わせていない机の、窓の中身。
    private static func new(_ sample: Sample, _ t: Texts) -> MainPage { page(sample, t) { ($0.looks, $0.fits) = ([:], [:]) } }

    /// 図の画面を、`near` の真ん中から (dx, dy) mm の所へ持っていったところ。
    private static func dragging(_ sample: Sample, _ id: DisplayID, to near: DisplayID, _ dx: Double, _ dy: Double, _ t: Texts) -> NSView {
        let view = page(sample, t).view(), map = view.first(ArrangeMap.self)!, tile = map.tiles.first { $0.id == id }!
        let from = NSPoint(x: tile.frame.midX, y: tile.frame.midY)
        map.press(id, at: from)
        map.pull(to: NSPoint(x: from.x + MapDrag.slip, y: from.y))
        let drag = map.drag!, r = drag.rearranger.desk[near]!
        map.pull(to: drag.point(centeringAt: r.midX + dx, r.midY + dy))
        map.stage?.settle()
        return view
    }

    private static func dragging(_ sample: Sample, _ id: DisplayID, keys: [UInt16], _ t: Texts) -> NSView {
        let view = page(sample, t).view(), map = view.first(ArrangeMap.self)!
        for key in keys { _ = map.key(key, on: id) }
        map.stage?.settle()
        return view
    }

    // MARK: 描く

    static func picture(_ content: Content) -> NSBitmapImageRep {
        switch content {
        case .scene(let view): return render(view)
        case .seat(let view): return render(view)
        case .card(let card): return framed(CardPanel(card))
        case .prompt(let prompt):
            _ = content.view
            return framed(prompt.alert.window)
        case .page(let view):
            let window = PressWindow()
            window.title = Texts(.ja).appName
            window.setContentSize(view.frame.size)
            window.contentView = view
            return framed(window)
        }
    }

    /// 窓の枠も入れて描く。
    static func framed(_ window: NSWindow) -> NSBitmapImageRep {
        let view = window.contentView!.superview!
        view.layoutSubtreeIfNeeded()
        let rep = bitmap(view.bounds.size, scale: 2)
        view.cacheDisplay(in: view.bounds, to: rep)
        return rep
    }

    private static func bitmap(_ size: NSSize, scale: CGFloat) -> NSBitmapImageRep {
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale),
                                   bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                   colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        rep.size = size
        return rep
    }

    /// 画面に出さない窓に載せて描く。
    static func render(_ view: NSView, scale: CGFloat = 2) -> NSBitmapImageRep {
        let size = view.frame.size
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: .borderless, backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        let holder = NSView(frame: NSRect(origin: .zero, size: size))
        window.contentView = holder
        view.setFrameOrigin(.zero)
        holder.addSubview(view)
        holder.layoutSubtreeIfNeeded()
        let rep = bitmap(size, scale: scale)
        holder.cacheDisplay(in: holder.bounds, to: rep)
        view.removeFromSuperview()
        return rep
    }
}
