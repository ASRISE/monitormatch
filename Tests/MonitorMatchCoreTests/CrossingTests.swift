import Testing
@testable import MonitorMatchCore

private func p(_ x: Double, _ y: Double) -> CursorPoint { CursorPoint(x: x, y: y) }

/// 確かめる文の中から、続けて動きを渡せるようにしたもの。
private final class Tracker {
    private var inner: CrossingTracker
    init(_ c: Crossing) { inner = CrossingTracker(c) }
    private var step: CrossingTracker.Step?
    var ignoredMoves: Int { inner.ignoredMoves }
    /// `now` を渡さなければ、届いた位置がそのまま本当の位置。
    func send(_ time: Double, _ location: CursorPoint, _ moved: CursorPoint, now: CursorPoint? = nil) -> CursorPoint? {
        step = inner.handle(PointerMove(time: time, location: location, moved: moved), now: { now ?? location })
        return step?.target
    }
    /// 直前に返した先へ移した。
    func didMove(at time: Double) { inner.didMove(step!, at: time) }
}

/// 線を1本合わせたあとの、見本の机。
private func aligned(_ a: Arrangement, _ seam: Seam, first: Double, second: Double) throws -> (Arrangement, EdgeFit) {
    let e = a.edges(of: seam)!
    let fit = EdgeFit(first: first, second: second, firstScale: e.firstScale, secondScale: e.secondScale)
    return (try MovePlanner.plan(a, seam: seam, fit: fit).after, fit)
}

@Suite struct CrossingTests {
    let a: Arrangement, fit: EdgeFit, crossing: Crossing
    let big: GridRect, small: GridRect

    init() throws {
        (a, fit) = try aligned(desk, deskSeam, first: 720, second: 540)
        crossing = Crossing(a, fits: [deskSeam: fit])
        big = a[bigID]!.frame
        small = a[smallID]!.frame
    }

    /// 机の上での高さ（mm、左の画面の上の端から）。
    private func height(_ q: CursorPoint) -> Double {
        q.x < 0 ? (q.y - Double(big.y)) * fit.firstScale : (q.y - Double(small.y)) * fit.secondScale + fit.shift
    }

    // MARK: 大きさの違う2台の例

    @Test func 右から左へは上から下まで1mm未満で出る() throws {
        var worstWithout = 0.0
        for y in stride(from: 0.0, through: 1079, by: 1) {
            let from = p(2, y)
            var mac = PretendMac(a, crossing: nil, at: from), fixed = PretendMac(a, crossing: crossing, at: from)
            mac.move(-6, 0)
            fixed.move(-6, 0)
            #expect(fixed.cursor.x == -4)
            #expect(abs(height(fixed.cursor) - height(from)) < 1, "y=\(y)")
            worstWithout = max(worstWithout, abs(height(mac.cursor) - height(from)))
        }
        #expect(worstWithout.rounded() == 12, "補正が無ければ約12mm ずれる")
    }

    @Test func 左から右へも向かいに画面がある所は端まで1mm未満で出る() {
        let facing = stride(from: 0.0, to: 1440, by: 1).filter { crossing.maps[deskSeam]!.cross(from: .first, at: $0).isFacing }
        #expect(facing.count == 981) // 231mm 分
        for position in facing {
            let from = p(-3, Double(big.y) + position)
            var fixed = PretendMac(a, crossing: crossing, at: from)
            fixed.move(8, 0)
            #expect(fixed.cursor.x == 5)
            #expect(abs(height(fixed.cursor) - height(from)) < 1, "\(position)")
        }
    }

    // MARK: 行き止まり

    @Test func Macが止める所でも机の上で向かいに画面があれば通す() throws {
        // 大きい画面を 400 ポイント下げる。小さい画面の上から 400 は、Mac では行き止まり。
        var a = desk
        a.displays[1].frame.y = 400
        let c = Crossing(a, fits: [deskSeam: EdgeFit(firstScale: fit.firstScale, secondScale: fit.secondScale, shift: 0)])
        var mac = PretendMac(a, crossing: nil, at: p(1, 200)), fixed = PretendMac(a, crossing: c, at: p(1, 200))
        for _ in 0..<3 { mac.move(-5, 0); fixed.move(-5, 0) }
        #expect(mac.cursor == p(0, 200), "ふだんの Mac は止まったまま")
        #expect(fixed.cursor.x == -14 && fixed.jumps == 1)
        #expect(abs((fixed.cursor.y - 400) * fit.firstScale - 200 * fit.secondScale) < 0.2)
        // 端に置いただけ、端に沿って動いただけでは通らない。
        var still = PretendMac(a, crossing: c, at: p(1, 200))
        still.move(-1, 0)
        still.move(0, 30)
        still.move(0, 0)
        #expect(still.cursor == p(0, 230) && still.jumps == 0)
    }

    @Test func 机の上でも向かいに画面が無い所は止まったまま() {
        for y in [Double(big.y) + 3, Double(big.maxY) - 3] {
            var fixed = PretendMac(a, crossing: crossing, at: p(-4, y))
            for _ in 0..<5 { fixed.move(30, 0) }
            #expect(fixed.cursor == p(-1, y) && fixed.jumps == 0)
        }
    }

    @Test func Macが通すのに向かいに画面が無い所はいちばん近い端の少し内側に出る() {
        // 大きい画面の、通れる範囲の上の端と下の端。机の上では、小さい画面より約12mm 外にある。
        for (y, end) in [(2.0, 0.0), (1077, 1079)] {
            var mac = PretendMac(a, crossing: nil, at: p(-1, y)), fixed = PretendMac(a, crossing: crossing, at: p(-1, y))
            mac.move(1, 0)
            fixed.move(1, 0)
            #expect(mac.cursor == p(0, y))
            #expect(fixed.cursor == p(0, abs(end - 3)), "角そのものには出ない")
        }
    }

    @Test func どこから越えても角には出さない() {
        // 角の近くへ向けて、いろいろな向きと速さで越える。
        for y in stride(from: Double(big.y), to: Double(big.maxY), by: 7) {
            for dy in [-400.0, -30, -2, 0, 2, 30, 400] {
                for dx in [1.0, 2, 40, 1921, 5000] {
                    var mac = PretendMac(a, crossing: crossing, at: p(-1, y))
                    mac.move(dx, dy)
                    guard mac.jumps > 0 else { continue }
                    let q = mac.cursor, f = q.x < 0 ? big : small
                    #expect(f.contains(q))
                    let nearX = min(q.x - Double(f.x), Double(f.maxX - 1) - q.x), nearY = min(q.y - Double(f.y), Double(f.maxY - 1) - q.y)
                    #expect(max(nearX, nearY) >= 3, "(\(dx), \(dy)) y=\(y) -> \(q)")
                }
            }
        }
    }

    // MARK: 震えない

    @Test(arguments: [4.0, 200, 333, 540, 800, 1075])
    func 境目の上で細かく往復しても続けて飛ばず流れてもいかない(y: Double) {
        var mac = PretendMac(a, crossing: crossing, at: p(1, y))
        for _ in 0..<400 {
            mac.move(-3, 0)
            mac.move(3, 0)
        }
        #expect(mac.jumps <= 1, "境目から離れるまでは、初めの1回だけ")
        // 離れたら、元の高さにそろう。
        mac.move(30, 0)
        #expect(mac.cursor.x == 31 && abs(mac.cursor.y - y) <= 1)
    }

    @Test func 大きく往復するたびに同じ高さへ戻る() {
        var mac = PretendMac(a, crossing: crossing, at: p(40, 60))
        for _ in 0..<200 {
            mac.move(-80, 0)
            mac.move(80, 0)
        }
        #expect(mac.cursor.x == 40 && abs(mac.cursor.y - 60) <= 1)
    }

    @Test func 移したあとに続けて動かしても1回しか飛ばない() {
        var mac = PretendMac(a, crossing: crossing, at: p(5, 40))
        for _ in 0..<50 { mac.move(-4, 0) }
        #expect(mac.jumps == 1 && mac.cursor.x == -195)
    }

    @Test func 自分が移したことによる動きを数えない() throws {
        let t = Tracker(crossing)
        #expect(t.send(1, p(3, 40), p(0, 0)) == nil)
        let target = try #require(t.send(2, p(-3, 40), p(-6, 0)))
        t.didMove(at: 2.01)
        // 移す前に起きて、後から届いた動き。
        #expect(t.send(2.005, p(-7, 40), p(-4, 0)) == nil)
        #expect(t.send(2.008, p(4, 40), p(11, 0)) == nil)
        // 移した分が、動いた量に混ざって届いた最初の1回。
        #expect(t.send(2.02, p(target.x - 2, target.y), p(-2, target.y - 40)) == nil)
        #expect(t.send(2.03, p(target.x - 30, target.y), p(-28, 0)) == nil)
        // 離れてから戻ると、元の高さに出る。
        let back = try #require(t.send(2.04, p(2, target.y), p(35, 0)))
        #expect(abs(back.y - 40) <= 1)
    }

    @Test func 移す前の位置で動きが届き続けても行き来しない() throws {
        let t = Tracker(crossing)
        _ = t.send(1, p(3, 40), p(0, 0))
        let target = try #require(t.send(2, p(-3, 40), p(-6, 0)))
        t.didMove(at: 2.001)
        // 0.1秒までは、古い位置の動きを捨てて待つ。右の画面に戻ったように見えても移さない。
        #expect(t.send(2.01, p(-1, 40), p(2, 0)) == nil)
        #expect(t.send(2.02, p(2, 40), p(3, 0)) == nil)
        #expect(t.send(2.03, p(target.x + 1, target.y), p(-1, 0)) == nil)
        #expect(t.ignoredMoves == 0)
    }

    @Test func 移せていないことに気づく() {
        let t = Tracker(crossing)
        var time = 0.0
        for i in 1...3 {
            time += 1
            _ = t.send(time, p(60, 40), p(0, 0))
            #expect(t.send(time + 0.01, p(-3, 40), p(-63, 0)) != nil)
            t.didMove(at: time + 0.02)
            #expect(t.send(time + 0.2, p(-5, 40), p(-2, 0)) == nil)
            #expect(t.ignoredMoves == i)
        }
    }

    @Test func 移した直後の混ざった量では行き止まりを通さない() {
        var a = desk
        a.displays[1].frame.y = 400
        let c = Crossing(a, fits: [deskSeam: EdgeFit(firstScale: fit.firstScale, secondScale: fit.secondScale, shift: 0)])
        let t = Tracker(c)
        // 大きい画面から右へ越えて、小さい画面の左の端に移した直後。動いた量だけが大きく届く。
        _ = t.send(1, p(-30, 500), p(0, 0))
        #expect(t.send(2, p(0, 500), p(30, 0)) == p(0, 110))
        t.didMove(at: 2.001)
        #expect(t.send(3, p(0, 110), p(-300, 390)) == nil)
        // 続けて押せば通る。
        #expect(t.send(4, p(0, 110), p(-9, 0)) == nil)
        #expect(t.send(5, p(0, 110), p(-9, 0)) != nil)
    }

    // MARK: 越える前・越えた後

    @Test func Macが通す所ではMacが越えるまで移さない() {
        // 動いた量は整数に丸めて届くので、足すと越えたように見えることがある。
        #expect(crossing.destination(from: p(1.4, 40), moved: p(-2, 0), to: p(0.2, 40)) == nil)
        #expect(crossing.destination(from: p(1.4, 40), moved: p(-2, 0), to: p(0, 40)) == nil)
        #expect(crossing.destination(from: p(1.4, 40), moved: p(-2, 0), to: p(-0.6, 40)) != nil)
    }

    @Test func 移す直前の位置に沿った向きのずれだけを足す() throws {
        let found = try #require(crossing.correction(from: p(3, 40), moved: p(-6, 0), to: p(-3, 40)))
        // 見つけてから今までに、左へ 17.5、下へ 4 進んでいた。
        let target = try #require(crossing.target(for: found, now: p(-20.5, 44)))
        #expect(target.x == -21, "進んだ分は戻さない")
        #expect(target.y == (44 + found.shift.y).rounded())
        #expect(crossing.target(for: found, now: p(2, 44)) == nil, "もう戻っているなら移さない")
    }

    // MARK: 速い・斜め

    @Test func 一回で大きく越えても越えた所の高さから続く() {
        // 右の画面の (300, 100) から、左へ 1000・下へ 200。境目を越えるのは高さ 160 の所。
        var mac = PretendMac(a, crossing: crossing, at: p(300, 100))
        mac.move(-1000, 200)
        #expect(mac.cursor.x == -700)
        let edge = Double(big.y) + fit.firstPosition(forSecond: 160)
        #expect(abs(mac.cursor.y - (edge + 140)) <= 1)
    }

    @Test func 一回で画面の反対の端まで飛んでもはみ出さない() {
        for (dx, dy) in [(9000.0, 0.0), (9000, 9000), (9000, -9000), (400, 5000)] {
            var mac = PretendMac(a, crossing: crossing, at: p(-200, 540))
            mac.move(dx, dy)
            #expect(small.contains(mac.cursor) || big.contains(mac.cursor))
        }
    }

    // MARK: 何もしない

    @Test func 画面の中の動きには何もしない() {
        var mac = PretendMac(a, crossing: crossing, at: p(900, 500))
        for i in 0..<300 { mac.move(Double(i % 41) - 20, Double(i % 23) - 11) }
        #expect(mac.jumps == 0)
    }

    @Test func ほかのアプリがカーソルを移したときは何もしない() {
        // 動いた量はわずかなのに、となりの画面の真ん中にいる。
        #expect(crossing.destination(from: p(900, 100), moved: p(2, 0), to: p(-1200, 100)) == nil)
        #expect(crossing.destination(from: p(30, 100), moved: p(-1, 0), to: p(-30, 900)) == nil)
    }

    @Test func カーソルを固定するアプリが前にあるときは何もしない() {
        var a = desk
        a.displays[1].frame.y = 400
        let c = Crossing(a, fits: [deskSeam: EdgeFit(firstScale: fit.firstScale, secondScale: fit.secondScale, shift: 0)])
        // 位置は変わらず、動いた量だけが届く。画面の真ん中でも、左の端でも。
        for x in [960.0, 0] {
            let t = Tracker(c)
            var time = 0.0
            for (dx, dy) in [(0.0, 0.0), (-20, 9), (-30, -12), (-40, 0), (-2500, 0), (-50, 0)] {
                time += 1
                #expect(t.send(time, p(x, 200), p(dx, dy)) == nil)
            }
            // 固定が外れて動き出したら、また効く。
            #expect(t.send(10, p(4, 200), p(4 - x, 0)) == nil)
            #expect(t.send(11, p(0, 200), p(-9, 0)) != nil)
        }
    }

    @Test func 大きさの差が無ければ何もしない() throws {
        let same = Arrangement([display(smallID, 0, 0, 1920, 1080, mm: (527, 296), main: true), display(bigID, -1920, 0, 1920, 1080, mm: (527, 296))])
        let (after, fit) = try aligned(same, deskSeam, first: 540, second: 540)
        let c = Crossing(after, fits: [deskSeam: fit])
        #expect(!c.isNeeded)
        #expect(crossing.isNeeded && crossing.corrects(deskSeam))
        #expect(!Crossing(a, fits: [:]).isNeeded)
        // 並びが入れ替わって、測った境目がもう無い。
        #expect(!Crossing(a, fits: [Seam(first: smallID, second: bigID, direction: .sideBySide): fit]).isNeeded)
    }

    // MARK: 上下の並びと3台

    @Test func 上下の並びでは同じ左右の位置に出る() throws {
        let seam = Seam(first: bigID, second: smallID, direction: .stacked)
        let stacked = Arrangement([
            display(smallID, 0, 0, 1512, 982, mm: (302, 196), main: true), display(bigID, -524, -1440, 2560, 1440, mm: (602, 339)),
        ])
        let (a, fit) = try aligned(stacked, seam, first: 1280, second: 756)
        let c = Crossing(a, fits: [seam: fit]), top = a[bigID]!.frame
        for x in stride(from: 0.0, to: 1512, by: 9) {
            var mac = PretendMac(a, crossing: c, at: p(x, 2))
            mac.move(0, -5)
            #expect(mac.cursor.y == -3)
            #expect(abs((mac.cursor.x - Double(top.x)) * fit.firstScale - (x * fit.secondScale + fit.shift)) < 1)
        }
    }

    /// 左に大きい画面、右に小さい画面が上下に2台。3台が1か所に集まる。
    private func corner() -> (Arrangement, Crossing) {
        let a = Arrangement([
            display(bigID, 0, 0, 2560, 1440, mm: (602, 339), main: true),
            display(smallID, 2560, -360, 1920, 1080, mm: (410, 231)),
            display(third, 2560, 720, 1920, 1080, mm: (410, 231)),
        ])
        // 机の上では、右の2台の間が、大きい画面の上から 150mm の所にある。
        let s = 339.0 / 1440, r = 231.0 / 1080
        return (a, Crossing(a, fits: [
            Seam(first: bigID, second: smallID, direction: .sideBySide): EdgeFit(firstScale: s, secondScale: r, shift: 150 - 231),
            Seam(first: bigID, second: third, direction: .sideBySide): EdgeFit(firstScale: s, secondScale: r, shift: 150),
            Seam(first: smallID, second: third, direction: .stacked): EdgeFit(firstScale: 410.0 / 1920, secondScale: 410.0 / 1920, shift: 0),
        ]))
    }

    @Test func 三台が集まる所では机の上で向かいにある画面に出る() {
        let (a, c) = corner(), s = 339.0 / 1440
        for y in stride(from: 0.0, to: 1440, by: 5) where abs(y * s - 150) > 1 {
            var mac = PretendMac(a, crossing: c, at: p(2558, y))
            mac.move(5, 0)
            let upper = y * s < 150, f = a[upper ? smallID : third]!.frame
            #expect(f.contains(mac.cursor), "y=\(y)")
            let onDesk = (mac.cursor.y - Double(f.y)) * 231 / 1080 + (upper ? 150 - 231 : 150)
            #expect(abs(onDesk - y * s) < 1, "y=\(y)")
        }
    }

    @Test func 一回で境目を2つ越えても机の上の道すじをたどる() {
        let (a, c) = corner()
        // 大きい画面から右上の画面に入り、そのまま下の画面へ抜ける。
        var mac = PretendMac(a, crossing: c, at: p(2550, 600))
        mac.move(100, 200)
        #expect(a[third]!.frame.contains(mac.cursor))
        // 角のまわりをどう動いても、画面の外に出たり、止まらなくなったりしない。
        mac = PretendMac(a, crossing: c, at: p(2559, 640))
        for i in 0..<2000 {
            mac.move(Double((i * 37) % 61) - 30, Double((i * 53) % 71) - 35)
            #expect(a.displays.contains { $0.frame.contains(mac.cursor) })
        }
    }

    @Test func まだ合わせていない境目はMacの動きのまま() {
        let (a, all) = corner()
        let seam = Seam(first: bigID, second: smallID, direction: .sideBySide)
        let c = Crossing(a, fits: [seam: all.maps[seam]!.fit])
        // 下の画面との境目はまだ。机の上でどちらに出るべきか分からない所では動かさない。
        var mac = PretendMac(a, crossing: c, at: p(2559, 1000))
        mac.move(4, 0)
        #expect(mac.cursor == p(2563, 1000) && mac.jumps == 0)
    }

    @Test func おかしな値でも止まらない() {
        for v in [Double.nan, .infinity, -.infinity] {
            #expect(crossing.destination(from: p(3, 40), moved: p(v, 0), to: p(0, 40)) == nil)
            #expect(crossing.destination(from: p(v, 40), moved: p(1, 0), to: p(0, 40)) == nil)
        }
    }
}
