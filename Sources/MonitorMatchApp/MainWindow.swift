import AppKit

/// アプリのただ1つの窓。Mac の標準の枠のまま、中央に出す。
@MainActor
final class MainWindow: NSObject, NSWindowDelegate {
    /// 開き方。
    enum Opening {
        /// 人がアプリを開いた。
        case asked
        /// 画面がつながったので、自分で出した。キーの入力先を奪わない。`leaves` なら、さわらなければ消える。
        case arrived(leaves: Bool)
    }

    private let mode: WindowMode
    private(set) var window: PressWindow?
    /// 自分で出して、まださわられていない。
    private(set) var isUntouched = false
    /// 消えるまでの残り（秒）。
    private var remaining: Double?
    private var timer: Timer?

    /// 人が閉じようとした。false なら、まだ閉じない。
    var mayClose: () -> Bool = { true }
    /// 閉じた、または自分で消えた。
    var onClose: () -> Void = {}
    /// 押していたボタンを離した。
    var onRelease: () -> Void = {}
    var isShown: Bool { window != nil }
    var isPressed: Bool { window?.isPressed == true }

    init(mode: WindowMode) { self.mode = mode }

    func show(_ view: NSView, title: String, opening: Opening = .asked) {
        stopLeaving()
        let window = self.window ?? PressWindow()
        if self.window == nil {
            self.window = window
            window.delegate = self
            window.title = title
            window.onPress = { [weak self] in self?.touched() }
            window.onRelease = { [weak self] in self?.onRelease() }
            update(view)
            window.setFrameOrigin(Self.middle(of: MacDisplays.mainWindowFrame, window.frame.size))
        } else {
            update(view)
        }
        switch opening {
        case .asked:
            isUntouched = false
            mode.present(window, asKey: true)
        case .arrived(let leaves):
            isUntouched = true
            mode.present(window, asKey: false)
            if leaves { startLeaving() }
        }
        // 開いただけでは、図の画面を選んだ見た目にしない。Tab を押すと、図から順に選べる。
        window.makeFirstResponder(nil)
    }

    /// 開いていれば、中身だけを替える。上の端は動かさない。
    func update(_ view: NSView) {
        guard let window else { return }
        let top = window.frame.maxY
        window.setContentSize(view.frame.size)
        window.contentView = view
        window.setFrameOrigin(NSPoint(x: window.frame.minX, y: top - window.frame.height))
    }

    /// 主画面の真ん中。
    static func middle(of screen: NSRect, _ size: NSSize) -> NSPoint {
        NSPoint(x: (screen.midX - size.width / 2).rounded(), y: (screen.midY - size.height / 2).rounded())
    }

    /// 片付ける。`quietly` なら、線の画面に進むときなので、アプリは前にいるままにする。
    func close(quietly: Bool = false) {
        guard let window else { return }
        self.window = nil
        stopLeaving()
        isUntouched = false
        window.orderOut(nil)
        onClose()
        if !quietly { mode.leave() }
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if mayClose() { close() }
        return false
    }

    // MARK: 自分で出したとき

    /// さわった。ここからは、人が開いたときと同じ。
    private func touched() {
        isUntouched = false
        stopLeaving()
    }

    func windowDidBecomeKey(_ notification: Notification) {
        touched()
        mode.joinDock()
    }

    static let stay = 5.0
    private static let tick = 0.25

    private func startLeaving() {
        remaining = Self.stay
        let timer = Timer(timeInterval: Self.tick, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.pass(Self.tick, pointer: NSEvent.mouseLocation) } }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func stopLeaving() {
        remaining = nil
        timer?.invalidate()
        timer = nil
    }

    /// 時間がたった。カーソルが窓の上にある間は数えず、離れた後も少し待つ。
    func pass(_ seconds: Double, pointer: NSPoint) {
        guard let window, let left = remaining else { return }
        if window.frame.contains(pointer) { return remaining = max(left, 2) }
        remaining = left - seconds
        if remaining! <= 0 { close() }
    }

    /// 画面が変わったなどで、残すか消すかが変わった。
    func setLeaves(_ leaves: Bool) {
        guard isUntouched, leaves != (remaining != nil) else { return }
        if leaves { startLeaving() } else { stopLeaving() }
    }
}

/// 押している途中かどうかが分かる、ふつうの窓。
final class PressWindow: NSWindow {
    init() {
        super.init(contentRect: .zero, styleMask: [.titled, .closable], backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        acceptsMouseMovedEvents = true // この窓が前にある間も、境目をまたぐ動きを読む
        autorecalculatesKeyViewLoop = true
        collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
    }

    /// 中のどこかを押している途中。この間に中身を作り直すと、離したことがボタンに届かない。
    private(set) var isPressed = false
    var onPress: () -> Void = {}
    var onRelease: () -> Void = {}

    override func sendEvent(_ event: NSEvent) {
        _ = Unmanaged.passRetained(self).autorelease() // 押した結果、この窓が閉じられることがある
        if event.type == .leftMouseDown {
            isPressed = true
            onPress()
        }
        super.sendEvent(event)
        switch event.type {
        // 部品によっては、押してから離すまでを、ここまでに自分で済ませている。
        case .leftMouseDown: if NSApp.currentEvent?.type == .leftMouseUp { release() }
        case .leftMouseUp: release()
        // 離した合図が届かなかったときの備え。本物の動きは、押している間は leftMouseDragged で届く。
        case .mouseMoved where NSEvent.pressedMouseButtons & 1 == 0: release()
        default: break
        }
    }

    private func release() {
        guard isPressed else { return }
        isPressed = false
        onRelease()
    }
}
