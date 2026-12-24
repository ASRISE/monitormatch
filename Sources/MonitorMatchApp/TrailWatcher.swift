import AppKit
import MonitorMatchCore

/// カーソルの動きを読むだけで、境目を越えた跡を作る。カーソルは動かさない。
/// 補正の側（`Corrector`）とは別に読むので、補正が効いていない境目でも、そのままの跡が出る。
@MainActor
final class TrailWatcher {
    private let pointer: PointerPort
    private var trail: CrossingTrail?
    private var show: ([CrossingTrail.Part]) -> Void = { _ in }
    private var hide: () -> Void = {}
    private var timer: Timer?

    /// 越えてから、跡を残しておく時間（秒）。
    static let stay = 0.5

    init(pointer: PointerPort) { self.pointer = pointer }

    func start(_ arrangement: Arrangement, seam: Seam, show: @escaping ([CrossingTrail.Part]) -> Void, hide: @escaping () -> Void) {
        stop()
        guard let trail = CrossingTrail(arrangement, seam: seam) else { return }
        self.trail = trail
        self.show = show
        self.hide = hide
        pointer.start { [weak self] _ in
            // 同じ動きを受け取った補正が、カーソルを移し終えてから位置を読む。
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.read() } }
        }
    }

    func stop() {
        guard trail != nil else { return }
        trail = nil
        timer?.invalidate()
        timer = nil
        pointer.stop()
        hide()
    }

    func read() {
        guard let location = pointer.location, trail?.add(location, at: pointer.time) == true, let parts = trail?.parts, !parts.isEmpty else { return }
        show(parts)
        timer?.invalidate()
        let timer = Timer(timeInterval: Self.stay, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.hide() } }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }
}
