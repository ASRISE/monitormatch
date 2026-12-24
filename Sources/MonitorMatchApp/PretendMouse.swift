import AppKit

/// 作り物のマウス。本物のカーソルは動かさず、自分の窓にだけ、押す・動かす・離すの合図を送る。`--check` とテストで使う。
/// `--check` では、合図は本物と同じようにアプリの順番待ちの列を通し、届いたことを番号で確かめてから次へ進む。
@MainActor
enum PretendMouse {
    enum Outcome {
        case delivered
        /// 本物のマウスの操作が混ざった。何が起きても数えない。
        case mixed
        /// 合図が届かなかった。
        case lost
    }

    /// 本物の合図とまず重ならない番号から始める。列を通ると16ビットに切られるので、32767を超えないようにする。
    private static var lastNumber = 20_000
    /// 本物のマウスの操作が届いた回数。
    private static var strangers = 0
    private static let clicks: NSEvent.EventTypeMask = [.leftMouseDown, .leftMouseUp, .leftMouseDragged, .rightMouseDown, .rightMouseUp, .otherMouseDown, .otherMouseUp]
    /// ほかのアプリを、本物のマウスで押したとき。動かしただけなら、こちらには影響しない。
    private static var watcher: Any?

    /// `point`（窓の中の場所）を押して離す。`by` だけ動かしてから離すこともできる。
    /// - Parameters:
    ///   - count: 1 なら1回、2 ならダブルクリック。
    ///   - directly: 列を通さず、窓に渡す。テストで列を進めると、テストの仕組みごと終わってしまう。
    ///   - between: 押している途中で起きること。
    static func click(_ window: NSWindow, at point: NSPoint, by move: NSSize = .zero, count: Int = 1, directly: Bool = false, between: @escaping @MainActor () -> Void = {}) -> Outcome {
        if watcher == nil { watcher = NSEvent.addGlobalMonitorForEvents(matching: clicks) { _ in MainActor.assumeIsolated { strangers += 1 } } }
        let before = strangers
        var arrived = true
        for i in 1...count { arrived = arrived && press(window, point, move, i, directly, between) }
        if !directly { drain() }
        return strangers != before ? .mixed : arrived ? .delivered : .lost
    }

    /// `view` の真ん中を押す。
    static func click(_ view: NSView, by move: NSSize = .zero, count: Int = 1, directly: Bool = false, between: @escaping @MainActor () -> Void = {}) -> Outcome {
        guard let window = view.window else { return .lost }
        return click(window, at: view.convert(NSPoint(x: view.bounds.midX, y: view.bounds.midY), to: nil), by: move, count: count, directly: directly, between: between)
    }

    private static func press(_ window: NSWindow, _ from: NSPoint, _ move: NSSize, _ clicks: Int, _ directly: Bool, _ between: @escaping @MainActor () -> Void) -> Bool {
        let to = NSPoint(x: from.x + move.width, y: from.y + move.height)
        func event(_ type: NSEvent.EventType, _ point: NSPoint) -> NSEvent {
            lastNumber = lastNumber < 32_000 ? lastNumber + 1 : 20_000
            return NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                      windowNumber: window.windowNumber, context: nil, eventNumber: lastNumber, clickCount: clicks, pressure: 1)!
        }
        func deliver(_ event: NSEvent) -> Bool {
            guard !directly else {
                window.sendEvent(event)
                return true
            }
            NSApp.postEvent(event, atStart: false)
            return wait(for: event)
        }
        // 標準の部品は、押してから離すまでを自分で待つ。待ち始めたら、続きを列に入れる。
        let up = event(.leftMouseUp, to)
        var isWaiting = false, isOver = false
        CFRunLoopPerformBlock(CFRunLoopGetMain(), RunLoop.Mode.eventTracking.rawValue as CFString) {
            MainActor.assumeIsolated {
                guard !isOver else { return }
                isWaiting = true
                between()
                NSApp.postEvent(up, atStart: false)
            }
        }
        defer { isOver = true }
        guard deliver(event(.leftMouseDown, from)) else { return false }
        if isWaiting { return isSame(NSApp.currentEvent, up) || (!directly && wait(for: up)) }
        isOver = true
        between()
        if move != .zero, !deliver(event(.leftMouseDragged, to)) { return false }
        return deliver(up)
    }

    private static func isSame(_ a: NSEvent?, _ b: NSEvent) -> Bool { a.map { $0.type == b.type && $0.eventNumber == b.eventNumber } ?? false }

    /// その合図が列から出て、窓に渡るまで。先に並んでいたものも、アプリが動いているときと同じように渡す。
    private static func wait(for event: NSEvent) -> Bool {
        let limit = Date().addingTimeInterval(5)
        while Date() < limit {
            guard let next = NSApp.nextEvent(matching: .any, until: limit, inMode: .default, dequeue: true) else { continue }
            let isOurs = isSame(next, event)
            send(next, isOurs: isOurs)
            if isOurs { return true }
        }
        return false
    }

    private static func send(_ event: NSEvent, isOurs: Bool) {
        if !isOurs, clicks.union(.mouseMoved).contains(NSEvent.EventTypeMask(type: event.type)) { strangers += 1 }
        NSApp.sendEvent(event)
    }

    /// いま列にあるものを全部渡す。
    private static func drain() {
        while let next = NSApp.nextEvent(matching: .any, until: .distantPast, inMode: .default, dequeue: true) { send(next, isOurs: false) }
    }

    /// `isDone` になるまで、アプリを動かしておく。
    @discardableResult static func pump(upTo seconds: Double, until isDone: () -> Bool = { false }) -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while !isDone() {
            guard Date() < end else { return false }
            if let next = NSApp.nextEvent(matching: .any, until: min(end, Date().addingTimeInterval(0.01)), inMode: .default, dequeue: true) { send(next, isOurs: false) }
        }
        return true
    }
}
