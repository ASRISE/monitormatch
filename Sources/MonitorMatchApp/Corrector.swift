import AppKit
import MonitorMatchCore

/// カーソルの動きを読み、移す。実機と偽物を差し替えられるように分けてある。
@MainActor
protocol PointerPort: AnyObject {
    func start(_ handler: @escaping (PointerMove) -> Void)
    func stop()
    /// アプリがカーソルを隠しているか。
    var isHidden: Bool { get }
    /// いまの本当の位置。届いた動きより新しい。
    var location: CursorPoint? { get }
    /// 今の時刻（秒）。動きの時刻と同じ数え方。
    var time: Double { get }
    /// Mac がマウスから受け取った動きの数。記録だけに使う。
    var handCount: Int { get }
    /// 移した時刻を返す。移せなかったら nil。
    func move(to point: CursorPoint) -> Double?
}

/// 実機のカーソル。読むのはマウスの動きだけで、キー入力は見ない。
/// 動きが無い間は何も呼ばれないので、CPU も使わない。
final class MacPointer: PointerPort {
    private var monitors: [Any] = []

    /// カーソルを移すと、Mac は初めの設定では 0.25秒、手の動きを止める。それを 0 にする。
    /// この設定は、これを持っている間、このアプリが移すときだけに効く。
    private let source: CGEventSource? = {
        let source = CGEventSource(stateID: .combinedSessionState)
        source?.localEventsSuppressionInterval = 0
        return source
    }()

    func start(_ handler: @escaping (PointerMove) -> Void) {
        stop()
        let kinds: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged]
        let read: (NSEvent) -> Void = { event in
            guard let p = event.cgEvent?.location else { return }
            let move = PointerMove(time: event.timestamp, location: CursorPoint(x: p.x, y: p.y), moved: CursorPoint(x: event.deltaX, y: event.deltaY))
            MainActor.assumeIsolated { handler(move) }
        }
        // ほかのアプリに届く動きと、Monitor Match の窓が前にあるときの動き。
        monitors = [
            NSEvent.addGlobalMonitorForEvents(matching: kinds, handler: read),
            NSEvent.addLocalMonitorForEvents(matching: kinds) { read($0); return $0 },
        ].compactMap { $0 }
    }

    func stop() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
    }

    /// カーソルが見えているかを返す Mac の関数。古い関数で Swift からは直接呼べないので、名前で探す。無ければ見えているとみなす。
    private static let cursorIsVisible: (@convention(c) () -> UInt32)? = {
        let everywhere = UnsafeMutableRawPointer(bitPattern: -2) // RTLD_DEFAULT
        return dlsym(everywhere, "CGCursorIsVisible").map { unsafeBitCast($0, to: (@convention(c) () -> UInt32).self) }
    }()

    var isHidden: Bool { Self.cursorIsVisible.map { $0() == 0 } ?? false }

    var location: CursorPoint? { CGEvent(source: nil).map { CursorPoint(x: $0.location.x, y: $0.location.y) } }
    var time: Double { ProcessInfo.processInfo.systemUptime }
    var handCount: Int {
        [CGEventType.mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged]
            .reduce(0) { $0 + Int(CGEventSource.counterForEventType(.hidSystemState, eventType: $1)) }
    }

    func move(to point: CursorPoint) -> Double? {
        guard CGWarpMouseCursorPosition(CGPoint(x: point.x, y: point.y)) == .success else { return nil }
        // 止める時間が 0 にならない Mac でも早く動き出すように、つなぎ直しもしておく。
        CGAssociateMouseAndMouseCursorPosition(1)
        return time
    }
}

/// 何も読まず、何も動かさない。`--demo` と `--check` で使う。
final class StillPointer: PointerPort {
    func start(_ handler: @escaping (PointerMove) -> Void) {}
    func stop() {}
    var isHidden: Bool { false }
    var location: CursorPoint? { nil }
    var time: Double { 0 }
    var handCount: Int { 0 }
    func move(to point: CursorPoint) -> Double? { nil }
}

/// 境目をまたぐ動きを見つけて、カーソルを移す。
@MainActor
final class Corrector {
    private let pointer: PointerPort
    private var tracker: CrossingTracker?
    private var failures = 0
    /// 続けて移せなかったので止めた。
    var onFailure: () -> Void = {}

    private let recorder: CrossingRecorder?

    init(pointer: PointerPort, recorder: CrossingRecorder? = nil) { self.pointer = pointer; self.recorder = recorder }

    var crossing: Crossing? { tracker?.crossing }

    /// nil なら止める。
    func run(_ crossing: Crossing?) {
        guard crossing != self.crossing else { return }
        guard let crossing else {
            tracker = nil
            return pointer.stop()
        }
        let isNew = tracker == nil
        tracker = CrossingTracker(crossing)
        failures = 0
        if isNew { pointer.start { [weak self] in self?.handle($0) } }
    }

    private func handle(_ move: PointerMove) {
        record(move)
        if let step = tracker?.handle(move, now: { pointer.location }) {
            if pointer.isHidden {
                tracker?.cancel()
            } else if let time = pointer.move(to: step.target) {
                failures = 0
                tracker?.didMove(step, at: time)
                recorder?.add(CrossingLogLine(kind: .warp, time: move.time, seen: time, location: move.location, moved: move.moved, now: step.now,
                                              target: step.target, shift: step.correction.shift, hand: pointer.handCount), distance: 0)
            } else {
                failures += 1
                tracker?.cancel()
            }
        }
        // 移せていないのに「合っています」と出し続けない。
        if failures >= 3 || (tracker?.ignoredMoves ?? 0) >= 3 {
            run(nil)
            onFailure()
        }
    }

    private func record(_ move: PointerMove) {
        guard let recorder, let distance = tracker?.crossing.distanceToNearestEdge(move.location), distance <= CrossingLogFilter.reach else { return }
        recorder.add(CrossingLogLine(kind: .move, time: move.time, seen: pointer.time, location: move.location, moved: move.moved,
                                     now: pointer.location ?? move.location, hand: pointer.handCount), distance: distance)
    }
}
