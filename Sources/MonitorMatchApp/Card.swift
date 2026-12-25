import AppKit
import MonitorMatchCore

/// 線のそばに出す板。Mac の標準の窓から、題とボタンの帯を隠したもの。
/// `nonactivatingPanel` なので、アプリが前に出られなくても、押したこととキーを1回目から受け取る。
final class CardPanel: NSPanel {
    init(_ card: Card) {
        super.init(contentRect: card.frame, styleMask: [.titled, .fullSizeContentView, .nonactivatingPanel], backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        isMovable = false
        hidesOnDeactivate = false
        acceptsMouseMovedEvents = true // この窓が前にある間も、境目をまたぐ動きを読む
        animationBehavior = .none
        level = .popUpMenu
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        contentView = card
    }
    override var canBecomeKey: Bool { true }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

/// 板の中身。することを1文で書き、ボタンは「元に戻す」と「完了」だけ。
final class Card: NSView {
    private let edge = Parts.text("", size: NSFont.smallSystemFontSize)
    private let ends: NSTextField

    init(_ texts: Texts, undo: @escaping () -> Void, done: @escaping () -> Void) {
        ends = Parts.text(texts.connectEnds, size: NSFont.smallSystemFontSize)
        ends.textColor = .secondaryLabelColor
        ends.isHidden = true
        super.init(frame: .zero)
        let words = Parts.text(texts.connect, size: 15, weight: .medium)
        edge.textColor = .secondaryLabelColor
        edge.lineBreakMode = .byTruncatingMiddle
        edge.isHidden = true
        let column = Parts.column([edge, words, ends], spacing: 16)
        column.setCustomSpacing(4, after: edge)
        edge.widthAnchor.constraint(lessThanOrEqualTo: words.widthAnchor).isActive = true
        let row = Parts.row([Parts.spacer(), ActionButton(texts.undo, undo), ActionButton(texts.done, isMain: true, done)])
        column.addArrangedSubview(row)
        row.widthAnchor.constraint(equalTo: column.widthAnchor).isActive = true
        Parts.pad(column, into: self, 20, 18)
        Parts.settle(self)
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// どの2台の間か。
    func tell(_ words: String) {
        edge.stringValue = words
        edge.isHidden = false
        Parts.settle(self)
    }

    /// 端の線も動かせることを、1行だけ足す。大きさが変わったら true。
    func offerEnds(_ on: Bool) -> Bool {
        guard ends.isHidden == on else { return false }
        ends.isHidden = !on
        if let column = ends.superview as? NSStackView, let words = column.arrangedSubviews.dropFirst().first { column.setCustomSpacing(on ? 4 : 16, after: words) }
        Parts.settle(self)
        return true
    }

    // MARK: 置き場所

    /// 板は、広い方の画面に出す。同じ広さなら左（上）。
    static func side(of seam: Seam, in arrangement: Arrangement) -> EdgeMap.Side {
        guard let a = arrangement[seam.first]?.size, let b = arrangement[seam.second]?.size else { return .first }
        return a.width * a.height >= b.width * b.height ? .first : .second
    }

    /// 境目と線のそばで、線を隠さない所。座標は左上が原点。
    /// `seamAtEnd` は、境目がこの画面の右（下）にあるとき true。
    /// `wasAfter` は、いま線のどちら側にいるか。入るかぎり、同じ側に居続ける。
    static func place(_ card: NSSize, screen: NSSize, line: CGFloat, direction: SeamDirection, seamAtEnd: Bool,
                      wasAfter: Bool? = nil) -> (origin: NSPoint, after: Bool) {
        let side = direction == .sideBySide
        let length = side ? screen.height : screen.width, depth = side ? screen.width : screen.height
        let along = side ? card.height : card.width, across = side ? card.width : card.height
        // 線とのすき間。つかめる所（線から28）にも触れない。上はメニューバーの分を空ける。
        let gap: CGFloat = 44, top: CGFloat = side ? 36 : 12, end: CGFloat = 12
        let after = line + gap, before = line - gap - along
        let fitsAfter = after + along <= length - end, fitsBefore = before >= top
        let useAfter = fitsAfter && fitsBefore ? (wasAfter ?? true) : fitsAfter || (!fitsBefore && line < length / 2)
        let a = min(max(useAfter ? after : before, top), max(top, length - end - along))
        // 境目のそばの短い線と、端の線の取っ手も隠さない。
        let inset = min(136, max(12, (depth - across) / 2))
        let b = seamAtEnd ? depth - inset - across : inset
        return (side ? NSPoint(x: b, y: a) : NSPoint(x: a, y: b), useAfter)
    }
}
