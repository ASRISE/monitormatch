import AppKit
import MonitorMatchCore

/// 窓の出し方。
public enum WindowMode: Sendable {
    case visible
    /// 完全に透明で、押したことは下へ通し、前面も奪わない。`--check` で使う。
    case invisible
    /// 窓を作らない。テストで使う。
    case none

    /// `asKey` が false なら、使っているアプリとキーの入力先はそのまま。
    @MainActor func present(_ window: NSWindow, asKey: Bool) {
        switch self {
        case .none: return
        case .invisible:
            window.alphaValue = 0
            window.ignoresMouseEvents = true
            window.orderFrontRegardless()
        case .visible:
            if NSApp.isHidden { NSApp.unhideWithoutActivation() }
            if asKey {
                joinDock()
                NSApp.activate(ignoringOtherApps: true)
                window.makeKeyAndOrderFront(nil)
            } else {
                window.orderFrontRegardless()
            }
        }
    }

    /// 窓を使っている間は、Dock とメニューのある、ふつうのアプリになる。
    @MainActor func joinDock() {
        if case .visible = self, NSApp.activationPolicy() != .regular { NSApp.setActivationPolicy(.regular) }
    }

    /// 窓が無くなったら、Dock から消えて、直前まで使っていたアプリに戻す。
    /// 前にいるままだと、窓が無いのにキーも受け取り、カーソルの動きも読めないことがある。
    @MainActor func leave() {
        guard case .visible = self else { return }
        NSApp.hide(nil)
        NSApp.setActivationPolicy(.accessory)
    }
}

/// 画面を1台まるごと覆う、枠の無い窓。
/// 線を出している間、アプリは Dock のある、ふつうのアプリになる。ふつうのアプリの `NSWindow` は、ほかのアプリが
/// 全画面で出ている画面には重ならないことがあるので、板と同じ `nonactivatingPanel` にする。
final class OverlayWindow: NSPanel {
    init(frame: NSRect, view: NSView) {
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        animationBehavior = .none
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        ignoresMouseEvents = false // 明示すると、透明な所でも押したことを受け取る
        acceptsMouseMovedEvents = true // この窓の上でも、境目をまたぐ動きを読む
        contentView = view
        setFrame(frame, display: false)
    }
    // キーはいつも板が受け取る。線をつかんだ後でも Return や Esc が効く。
    override var canBecomeKey: Bool { false }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

/// 自分の窓が、画面の上で本当はどうなっているか。Mac に、その窓1つのことだけを聞く。許可は要らない。
@MainActor
enum Placed {
    /// 実際に置かれた位置（左上が原点）と、いま見えている所に出ているか。
    static func now(_ window: NSWindow) -> (frame: CGRect, isShown: Bool)? {
        guard window.windowNumber > 0,
              let info = (CGWindowListCopyWindowInfo([.optionIncludingWindow], CGWindowID(window.windowNumber)) as? [[String: Any]])?.first,
              let frame = (info[kCGWindowBounds as String] as? NSDictionary).flatMap({ CGRect(dictionaryRepresentation: $0) }) else { return nil }
        return (frame, info[kCGWindowIsOnscreen as String] as? Bool ?? false)
    }

    /// 窓の座標（左下が原点）を、Mac の返す座標（左上が原点）に直す。
    static func flip(_ r: NSRect) -> CGRect {
        CGRect(x: r.minX, y: CGDisplayBounds(CGMainDisplayID()).height - r.maxY, width: r.width, height: r.height)
    }

    /// `frame` に、見えている状態で出ているか。そうでなければ、置き直して前に出す。
    @discardableResult static func mend(_ window: NSWindow, to frame: NSRect) -> Bool {
        let place = now(window)
        if let place, place.isShown, place.frame == flip(frame) { return true }
        if place?.frame != flip(frame) {
            // 窓が覚えている場所は正しくても、画面の上では前の場所に残っていることがある。同じ場所を渡しても動かないので、1度ずらす。
            if window.frame == frame { window.setFrame(frame.insetBy(dx: 1, dy: 1), display: false) }
            window.setFrame(frame, display: true)
        }
        if place?.isShown != true { window.orderFrontRegardless() }
        return false
    }
}
