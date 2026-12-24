import Foundation
import Testing
@testable import MonitorMatchCore

/// 動きが遅れて届く Mac で、手の動きが消えないか、続けて飛ばないかを確かめる。
@Suite struct LagTests {
    let a: Arrangement, crossing: Crossing

    init() throws {
        let e = desk.edges(of: deskSeam)!
        let fit = EdgeFit(first: 720, second: 540, firstScale: e.firstScale, secondScale: e.secondScale)
        a = try MovePlanner.plan(desk, seam: deskSeam, fit: fit).after
        crossing = Crossing(a, fits: [deskSeam: fit])
    }

    enum Way { case old, new }

    struct Result {
        var warps = 0
        /// 1回の補正で、進んでいた向きと逆に戻した量のうち、いちばん大きいもの。
        var pulledBack = 0.0
        /// 手と逆の画面へ移した回数。
        var wrongWay = 0
        var end = CursorPoint(x: 0, y: 0)
        /// 「移せていない」とみなした回数の、いちばん多かったとき。
        var ignored = 0
    }

    /// `speed` は、時刻から手の速さ（1秒あたりのポイント）を返す。
    func run(_ way: Way, _ habits: TimedMac.Habits, from start: CursorPoint, for length: Double, speed: (Double) -> (Double, Double)) -> Result {
        var mac = TimedMac(a, habits, at: start), tracker = CrossingTracker(crossing), r = Result()
        var last = start, movedAt = -1.0, isFirst = false // 読み直さないやり方で使う
        _ = tracker.handle(PointerMove(time: 0, location: start, moved: CursorPoint(x: 0, y: 0)), now: { start })
        for i in 0..<Int(length / habits.sample) {
            let v = speed(Double(i) * habits.sample)
            mac.hand(v.0 * habits.sample, v.1 * habits.sample)
            while let move = mac.next() {
                let now = mac.cursor, target: CursorPoint
                switch way {
                case .old:
                    // 読み直さないやり方：届いた時の位置から計算した先へ、読み直さずに移す。
                    guard move.time > movedAt else { continue }
                    let previous = last, moved = isFirst ? move.location - previous : move.moved
                    last = move.location
                    isFirst = false
                    // まだ越えていなくても、動いた量を足すと越えるなら「止められた」とみなして、先に移していた。
                    let wanted = previous + moved, here = crossing.display(at: previous)
                    let isEarly = here != nil && here?.id == crossing.display(at: move.location)?.id && crossing.display(at: wanted) != nil
                        && Crossing.isClose(move.location, to: Crossing.clamped(wanted, in: here!.frame), moved: moved)
                    guard let t = crossing.destination(from: previous, moved: moved, to: isEarly ? wanted : move.location) else { continue }
                    target = t
                    last = t
                    isFirst = true
                    movedAt = mac.time
                case .new:
                    let step = tracker.handle(move, now: { now })
                    r.ignored = max(r.ignored, tracker.ignoredMoves)
                    guard let step else { continue }
                    target = step.target
                    tracker.didMove(step, at: mac.time)
                }
                r.warps += 1
                r.pulledBack = max(r.pulledBack, (now.x - target.x) * (v.0 < 0 ? -1 : 1))
                if (now.x < 0) != (target.x < 0) { r.wrongWay += 1 }
                mac.move(to: target)
            }
        }
        r.end = mac.cursor
        return r
    }

    static let all: [TimedMac.Habits] = [(0.008, 0.008), (0.001, 0.001), (0.001, 0.008)].flatMap { sample, report in
        [0.007, 0.010].map { TimedMac.Habits(sample: sample, report: report, lag: $0) }
    }

    @Test(arguments: all)
    func 読み直すと引き戻しが無くなる(_ habits: TimedMac.Habits) {
        for (vx, vy) in [(-2000.0, 0.0), (-600, 0), (-900, 700), (2000, 0), (600, -300)] {
            let start = CursorPoint(x: vx < 0 ? 100 : -100, y: 200)
            let old = run(.old, habits, from: start, for: 0.4) { _ in (vx, vy) }
            let new = run(.new, habits, from: start, for: 0.4) { _ in (vx, vy) }
            #expect(old.warps == 1 && old.pulledBack > abs(vx) * 0.004, "読み直さないと、遅れの分だけ戻る")
            #expect(new.warps == 1 && new.pulledBack <= 0.011)
            // 手が動いた分が、そのまま残っている（移した先を整数にする分だけ先へ出る）。
            let wanted = start.x + vx * habits.sample * Double(Int(0.4 / habits.sample))
            #expect(abs(new.end.x - wanted) <= 1.01)
            #expect(abs(old.end.x - wanted) > abs(vx) * 0.004)
        }
    }

    @Test(arguments: all, [0.0, 0.012, 0.03])
    func 境目の上で細かく往復しても続けて移さない(_ habits: TimedMac.Habits, settling: Double) {
        var habits = habits
        habits.settling = settling
        // 1秒に6往復、幅は左右に 8 ポイントずつ。
        let shake: (Double) -> (Double, Double) = { t in (8 * 37.7 * cos(37.7 * t), 0) }
        let old = run(.old, habits, from: CursorPoint(x: 2, y: 100), for: 1.5, speed: shake)
        let new = run(.new, habits, from: CursorPoint(x: 2, y: 100), for: 1.5, speed: shake)
        #expect(old.warps >= 15)
        #expect(new.warps <= 1 && new.wrongWay == 0)
    }

    /// 移した後の 12ミリ秒、動きが移す前の位置で届くことにする。実機でこうなるかは分かっていない。
    @Test func 移す前の位置で届くときに逆の画面へ移し続けない() {
        let fine: (Double) -> (Double, Double) = { t in (8 * 37.7 * cos(37.7 * t), 20 * sin(3 * t)) }
        let slow: (Double) -> (Double, Double) = { t in (60 * cos(12 * t), 0) }
        for (lag, x, speed) in [(0.0, 2.0, fine), (0.007, 1, slow)] {
            let habits = TimedMac.Habits(sample: 0.001, report: 0.001, lag: lag, settling: 0.012)
            let old = run(.old, habits, from: CursorPoint(x: x, y: 100), for: 1.5, speed: speed)
            let new = run(.new, habits, from: CursorPoint(x: x, y: 100), for: 1.5, speed: speed)
            #expect(old.wrongWay > 10, "\(old)")
            #expect(new.wrongWay == 0 && new.warps <= 2, "\(new)")
        }
    }

    @Test func 越える前には移さない() {
        // 読み直さないやり方では、動いた量が整数に丸まる分で「越えた」とみなすことがある。
        let habits = TimedMac.Habits(sample: 0.001, report: 0.001, lag: 0)
        let fine: (Double) -> (Double, Double) = { t in (8 * 37.7 * cos(37.7 * t), 20 * sin(3 * t)) }
        let start = CursorPoint(x: 2, y: 100)
        #expect(run(.old, habits, from: start, for: 1.5, speed: fine).wrongWay > 0)
        #expect(run(.new, habits, from: start, for: 1.5, speed: fine).wrongWay == 0)
    }

    /// 実機では、移した分が次の「動いた量」に混ざって届く。それを「移す前の位置で届いた」と取り違えない。
    /// 取り違えると、動きを0.1秒見落とし、3回続くと「移せていない」とみなして補正が止まる。
    @Test(arguments: all)
    func 移した分が混ざって届いても取り違えない(_ habits: TimedMac.Habits) {
        var habits = habits
        habits.mixesWarp = true
        // 画面の上半分を、速く左上へ、右下へと繰り返す。移す向きと、手の向きがいつも逆になる。
        let r = run(.new, habits, from: CursorPoint(x: 300, y: 700), for: 1.92) { t in
            Int((t + 1e-9) / 0.24) % 2 == 0 ? (-2500, -2500) : (2500, 2500)
        }
        #expect(r.warps == 8 && r.wrongWay == 0 && r.ignored == 0, "\(habits) \(r)")
    }

    /// 向き・速さ・遅れをいろいろ変えても、離れた後は机の上の正しい高さにいて、戻されない。
    @Test func 往復したあとも高さがずれていかない() {
        for habits in Self.all {
            for speed in [60.0, 400, 1500, 4000] {
                // 境目から左右に 60 ポイントまで、行って戻るを繰り返し、右の画面で終わる。
                let half = 120 / speed, n = 6
                let r = run(.new, habits, from: CursorPoint(x: 60, y: 90), for: half * Double(n) + 0.05) { t in
                    t >= half * Double(n) ? (0, 0) : (Int(t / half) % 2 == 0 ? -speed : speed, 0)
                }
                #expect(r.warps <= n && r.pulledBack <= 0.011, "\(habits) \(speed) \(r)")
                #expect(r.end.x > 0 && abs(r.end.y - 90) <= 2, "\(habits) \(speed) \(r)")
            }
        }
    }

    @Test func 止まった後の動きも手の続きから() {
        // 止める時間が 0 にならなかったとき。補正がさらに悪くすることは無い。
        var habits = TimedMac.Habits(lag: 0.007, freeze: 0.25)
        for reports in [false, true] {
            habits.reportsWhileFrozen = reports
            let r = run(.new, habits, from: CursorPoint(x: 60, y: 90), for: 0.6) { _ in (-600, 0) }
            #expect(r.warps == 1 && r.end.x < -100)
        }
    }
}

@Suite struct CrossingLogTests {
    private func line(_ kind: CrossingLogLine.Kind, _ time: Double, x: Double, dx: Double = 0, now: Double? = nil, to: Double = 0, hand: Int = 0) -> CrossingLogLine {
        CrossingLogLine(kind: kind, time: time, seen: time + (kind == .move ? 0.007 : 0), location: CursorPoint(x: x, y: 5), moved: CursorPoint(x: dx, y: 0),
                        now: CursorPoint(x: now ?? x, y: 5), target: CursorPoint(x: to, y: 25), shift: CursorPoint(x: 0, y: kind == .warp ? 20 : 0), hand: hand)
    }

    @Test func 行は書いて読み戻せる() throws {
        let l = line(.warp, 12.3456, x: -3.25, dx: -6, now: -9.5, to: -10, hand: 435_711)
        #expect(CrossingLogLine(l.text) == l)
        #expect(l.text.split(separator: ",").count == CrossingLogLine.columns.split(separator: ",").count)
        for bad in ["", "# start", "move,1,2", l.text + ",9", l.text.replacingOccurrences(of: "-3.25", with: "nan")] { #expect(CrossingLogLine(bad) == nil) }
    }

    @Test func 補正の前後だけ境目の近くだけを残す() {
        var f = CrossingLogFilter()
        #expect(f.add(line(.move, 1, x: 50), distance: 50).isEmpty)
        #expect(f.add(line(.move, 1.8, x: 20), distance: 20).isEmpty)
        #expect(f.add(line(.move, 1.9, x: 900), distance: 900).isEmpty)
        let out = f.add(line(.warp, 2, x: -3), distance: 0)
        #expect(out.map(\.time) == [1.8, 2], "0.5秒より前と、境目から遠い動きは残さない")
        #expect(f.add(line(.move, 2.3, x: -40), distance: 40).count == 1)
        #expect(f.add(line(.move, 2.4, x: -400), distance: 400).isEmpty)
        #expect(f.add(line(.move, 2.6, x: -40), distance: 40).isEmpty)
    }

    @Test func 引き戻しと止まった時間を数える() {
        let before = (0..<5).map { line(.move, 1 + Double($0) * 0.008, x: 30 - Double($0) * 8, dx: -8, hand: $0) }
        // 本当は -18 まで進んでいたのに -2 へ移し、次に動いたのは 0.25秒後。
        let bad = before + [line(.warp, 1.04, x: -2, now: -18, to: -2, hand: 5), line(.move, 1.29, x: -10, dx: -8, hand: 30)]
        let r = CrossingLogReport(bad.map(\.text).joined(separator: "\n"))
        #expect(r.warps.count == 1 && r.pulled.count == 1 && r.stopped.count == 1)
        #expect(abs(r.warps[0].pulledBack - 16) < 0.01 && abs(r.warps[0].stopped! - 0.25) < 0.001 && r.warps[0].handDuringStop == 25)
        // 良い例。
        let good = before + [line(.warp, 1.04, x: -2, now: -18, to: -18, hand: 5), line(.move, 1.048, x: -26, dx: -8, hand: 6)]
        let g = CrossingLogReport(good.map(\.text).joined(separator: "\n"))
        #expect(g.pulled.isEmpty && g.stopped.isEmpty && g.warps[0].stopped != nil)
        // 手を止めて 1秒後に動かしたのは、止まったと数えない。
        let rest = [line(.move, 0.2, x: 3, dx: -1), line(.warp, 1.04, x: -2, now: -2, to: -2), line(.move, 1.4, x: -10, dx: -8)]
        #expect(CrossingLogReport(rest.map(\.text).joined(separator: "\n")).warps[0].stopped == nil)
        // 移した分（下へ20）が次の「動いた量」に混ざる。手は斜め上へ動いていて、カーソルは移した先の続きにいる。
        func slanted(_ next: CursorPoint, _ moved: CursorPoint) -> Bool {
            var up = before
            for i in up.indices { up[i].moved.y = -14 }
            var after = line(.move, 1.048, x: next.x, dx: moved.x)
            after.location.y = next.y
            after.moved.y = moved.y
            return CrossingLogReport((up + [line(.warp, 1.04, x: -18, to: -18), after]).map(\.text).joined(separator: "\n")).warps[0].cameBack
        }
        #expect(!slanted(CursorPoint(x: -26, y: 11), CursorPoint(x: -8, y: 6)))
        // 本当に、移す前の位置の続きで届いたとき。
        #expect(slanted(CursorPoint(x: -26, y: -9), CursorPoint(x: -8, y: -14)))
        // 開き直した後とはつなげない。
        let two = CrossingLogReport((bad.map(\.text) + ["# start"] + good.map(\.text)).joined(separator: "\n"))
        #expect(two.warps.count == 2 && !two.warps[1].isRepeated)
    }
}
