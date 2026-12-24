import Testing
@testable import MonitorMatchCore

/// 3台以上の並び。線を正しくつなげたら、どの境目も机の上のとおりに越えられるか。
@Suite struct ManyDisplaysTests {
    @Test(arguments: RealDesk.all)
    func 全部の境目を合わせると机の上のとおりに越える(_ desk: RealDesk) {
        let start = desk.arrangement
        #expect(!start.hasOverlap && start.isConnected)
        #expect(Set(MovePlanner.steps(start)) == Set(start.seams), "どの境目も案内に入る")
        let tuned = Tuned(desk), report = CrossingReport(desk, tuned.arrangement, tuned.fits)
        #expect(!tuned.arrangement.hasOverlap && tuned.arrangement.isConnected)
        #expect(tuned.arrangement.main?.frame.origin == GridPoint(x: 0, y: 0))
        #expect(report.tried > 60 && report.wrong.isEmpty, "\(report.wrong)")
        #expect(report.worst < 0.5, "\(report.worst)mm")
    }

    /// 実際の机は、見本のとおりには並んでいない。位置を少しずつ変えて確かめる。
    @Test(arguments: RealDesk.all)
    func 机の上の位置が少し違っても越えられる(_ desk: RealDesk) {
        var random = Steps()
        for _ in 0..<25 {
            var desk = desk
            for i in desk.items.indices { desk.items[i].real = random.near(desk.items[i].real, 18) }
            // 机の上で重なる置き方は、ありえない。
            let rects = desk.arrangement.displays.map { desk.real($0.id) }
            guard !rects.indices.contains(where: { i in rects[(i + 1)...].contains { min(rects[i].maxX, $0.maxX) - max(rects[i].x, $0.x) > 0 && min(rects[i].maxY, $0.maxY) - max(rects[i].y, $0.y) > 0 } }) else { continue }
            let tuned = Tuned(desk), report = CrossingReport(desk, tuned.arrangement, tuned.fits)
            #expect(report.wrong.isEmpty, "\(desk.items.map(\.real)) \(report.wrong)")
            #expect(report.worst < 0.5)
        }
    }

    /// 1か所だけを選んで合わせても、前に合わせた境目は崩れない。
    @Test(arguments: RealDesk.all)
    func 一か所だけ合わせ直してもほかは崩れない(_ desk: RealDesk) throws {
        let tuned = Tuned(desk)
        for seam in tuned.arrangement.seams {
            // その境目の画面だけが、机の上で 9mm 動いた。
            var fit = desk.fit(seam, in: tuned.arrangement)
            fit.shift += 9
            let others = tuned.arrangement.seams.filter { $0 != seam && tuned.fits[$0] != nil }
            let plan = try MovePlanner.plan(tuned.arrangement, seam: seam, fit: fit, keeping: others)
            #expect(!plan.after.hasOverlap && plan.after.isConnected)
            for other in others { #expect(plan.after.edges(of: other)?.offset == tuned.arrangement.edges(of: other)?.offset) }
        }
    }
}

/// いつも同じ順で出る、でたらめに見える数。
struct Steps {
    private var state: UInt64 = 42
    mutating func next() -> Double {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return Double(state >> 33) / Double(1 << 31)
    }
    mutating func near(_ p: (Double, Double), _ range: Double) -> (Double, Double) {
        (p.0 + (next() * 2 - 1) * range, p.1 + (next() * 2 - 1) * range)
    }
}
