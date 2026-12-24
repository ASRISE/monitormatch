import AppKit

/// 線の青。画面の上の線と、図の線と、カーソルの跡で使う。
/// ほかの色は、明るい・暗いに合わせて変わる Mac の標準の色だけを使う。
enum Ink {
    static let line = NSColor(srgbRed: 0.04, green: 0.48, blue: 1, alpha: 1)
    /// 線のまわりの細い縁。暗い窓や青い壁紙の上でも線が見えるようにする。
    static let rim = NSColor.white
}

private extension NSControl {
    /// 押した結果、自分の載っている窓の中身が差し替わることがある。そのときも、この操作が終わるまでは消えないようにする。
    func stayAlive() { _ = Unmanaged.passRetained(self).autorelease() }
}

/// 押すと閉じ込めた処理が動く、Mac の標準のボタン。
final class ActionButton: NSButton {
    private let run: () -> Void

    /// `isMain` は主なボタン。Return でも押せる。
    init(_ title: String, isMain: Bool = false, _ run: @escaping () -> Void) {
        self.run = run
        super.init(frame: .zero)
        self.title = title
        bezelStyle = .rounded
        controlSize = .large
        if isMain { keyEquivalent = "\r" }
        target = self
        action = #selector(fire)
        setContentCompressionResistancePriority(.required, for: .horizontal)
        setContentHuggingPriority(.defaultHigh, for: .horizontal)
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }
    @objc private func fire() {
        stayAlive()
        run()
    }

    /// ほかのアプリが前にあっても、1回押すだけで効くようにする。
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// 入と切。Mac の標準のスイッチ。
final class ActionSwitch: NSSwitch {
    private let run: (Bool) -> Void

    init(isOn: Bool, label: String, _ run: @escaping (Bool) -> Void) {
        self.run = run
        super.init(frame: .zero)
        state = isOn ? .on : .off
        setAccessibilityLabel(label)
        target = self
        action = #selector(fire)
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }
    @objc private func fire() {
        stayAlive()
        run(state == .on)
    }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

extension NSView {
    /// 中にある、いちばん手前の `kind` の部品。
    func first<T: NSView>(_ kind: T.Type) -> T? {
        for view in subviews { if let found = view as? T ?? view.first(kind) { return found } }
        return nil
    }
}

@MainActor
enum Parts {
    /// `width` を決めた文だけ折り返す。
    static func text(_ string: String, size: CGFloat = NSFont.systemFontSize, weight: NSFont.Weight = .regular, width: CGFloat? = nil) -> NSTextField {
        let label = width == nil ? NSTextField(labelWithString: string) : NSTextField(wrappingLabelWithString: string)
        label.font = .systemFont(ofSize: size, weight: weight)
        label.isSelectable = false
        if let width {
            label.preferredMaxLayoutWidth = width
            label.widthAnchor.constraint(lessThanOrEqualToConstant: width).isActive = true
        }
        return label
    }

    static func column(_ views: [NSView], spacing: CGFloat) -> NSStackView {
        let stack = NSStackView(views: views)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = spacing
        return stack
    }

    static func row(_ views: [NSView], spacing: CGFloat = 8, width: CGFloat? = nil) -> NSStackView {
        let stack = NSStackView(views: views)
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = spacing
        if let width { stack.widthAnchor.constraint(equalToConstant: width).isActive = true }
        return stack
    }

    static func spacer() -> NSView {
        let v = NSView()
        v.setContentHuggingPriority(.init(1), for: .horizontal)
        v.setContentCompressionResistancePriority(.init(1), for: .horizontal)
        return v
    }

    static func separator(_ width: CGFloat) -> NSView {
        let line = NSBox()
        line.boxType = .separator
        line.widthAnchor.constraint(equalToConstant: width).isActive = true
        return line
    }

    static func pad(_ view: NSView, into container: NSView, _ x: CGFloat, _ y: CGFloat) {
        view.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(view)
        NSLayoutConstraint.activate([
            view.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: x),
            view.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -x),
            view.topAnchor.constraint(equalTo: container.topAnchor, constant: y),
            view.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -y),
        ])
    }

    /// 折り返しのある文は、幅が決まってから高さが決まる。落ち着くまで並べ直してから大きさを取る。
    static func settle(_ view: NSView) {
        for _ in 0..<3 {
            view.frame.size = view.fittingSize
            view.layoutSubtreeIfNeeded()
        }
    }
}
