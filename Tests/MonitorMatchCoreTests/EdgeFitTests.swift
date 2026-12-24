import Testing
@testable import MonitorMatchCore

@Suite struct EdgeFitTests {
    let edges = desk.edges(of: deskSeam)!

    @Test func 大きさの違う2台では端から端のずれが約23mm() {
        #expect(desk.seams == [deskSeam])
        #expect(edges.offset == 104)
        #expect(edges.contact.start == 104)
        #expect(edges.contact.end == 1184)
        #expect(abs(edges.spread - 23.25) < 0.05)
        #expect(edges.spread.rounded() == 23)
    }

    @Test func 真ん中で合わせると上下の端に約12mmずつ残る() {
        let r = edges.assumedFit.residual(edges, offset: edges.offset)
        #expect(abs(r.middle) < 0.001)
        #expect(r.start.rounded() == 12)
        #expect(r.end.rounded() == -12)
        #expect(abs((r.start - r.end) - edges.spread) < 0.001)
    }

    @Test func どう動かしても端から端の差は減らない() {
        let fit = edges.assumedFit
        for offset in stride(from: 0, through: 360, by: 40) {
            let r = fit.residual(edges, offset: offset)
            #expect(abs(abs(r.start - r.end) - edges.spread) < 0.001)
        }
    }

    @Test func 線を合わせた位置で実寸の高さがそろう() {
        // bigID の上から 700、smallID の上から 500 で1本に見えた。
        let fit = EdgeFit(first: 700, second: 500, firstScale: edges.firstScale, secondScale: edges.secondScale)
        #expect(abs(fit.secondPosition(forFirst: 700) - 500) < 1e-9)
        #expect(abs(fit.error(at: 700, offset: 200)) < 1e-9)
    }

    @Test(arguments: [(300, 500), (700, 500), (720, 540), (1100, 560), (1300, 200), (200, 900)])
    func いちばんよい位置は通れる範囲の真ん中でずれが無い(first: Int, second: Int) {
        let fit = EdgeFit(first: Double(first), second: Double(second), firstScale: edges.firstScale, secondScale: edges.secondScale)
        let best = fit.bestOffset(firstLength: 1440, secondLength: 1080)
        let r = fit.residual(edges, offset: best)
        // 1ポイント単位でしか置けないので、その分だけは残る。
        #expect(abs(r.middle) <= 0.24)
        #expect(abs(abs(r.start) - abs(r.end)) <= 0.5)
    }

    @Test func 同じ大きさの画面なら1本でぴったりそろう() {
        let fit = EdgeFit(first: 400, second: 460, firstScale: 0.25, secondScale: 0.25)
        let best = fit.bestOffset(firstLength: 1080, secondLength: 1080)
        #expect(best == -60)
        let e = EdgePair(firstLength: 1080, secondLength: 1080, firstScale: 0.25, secondScale: 0.25, offset: 0)
        #expect(fit.residual(e, offset: best).worst < 0.001)
    }

    @Test func 実際の位置が大きく離れていても境目はなくならない() {
        for shift in [-2000.0, 2000.0] {
            let fit = EdgeFit(firstScale: 0.25, secondScale: 0.25, shift: shift)
            let best = fit.bestOffset(firstLength: 1440, secondLength: 1080)
            let c = EdgePair(firstLength: 1440, secondLength: 1080, firstScale: 0.25, secondScale: 0.25, offset: best).contact
            #expect(c.end - c.start == 108)
        }
    }

    @Test func 辺の上の点は両方向に行って戻れる() {
        let fit = EdgeFit(first: 700, second: 500, firstScale: edges.firstScale, secondScale: edges.secondScale)
        let map = EdgeMap(fit: fit, firstLength: 1440, secondLength: 1080)
        for p in stride(from: 300.0, through: 1100, by: 50) {
            let there = map.cross(from: .first, at: p)
            #expect(there.isFacing)
            let back = map.cross(from: .second, at: there.position)
            #expect(abs(back.position - p) < 1e-9)
        }
        // 小さい画面の上の端と下の端は、大きい画面の 231mm 分に当たる。
        let top = map.cross(from: .second, at: 0).position, bottom = map.cross(from: .second, at: 1080).position
        #expect(abs((bottom - top) * edges.firstScale - 231) < 1e-6)
    }

    @Test func 向かい側に画面が無い点はいちばん近い端に寄せる() {
        let fit = EdgeFit(first: 720, second: 540, firstScale: edges.firstScale, secondScale: edges.secondScale)
        let map = EdgeMap(fit: fit, firstLength: 1440, secondLength: 1080)
        #expect(map.cross(from: .first, at: 0) == .init(position: 0, isFacing: false))
        #expect(map.cross(from: .first, at: 1440) == .init(position: 1080, isFacing: false))
    }
}

@Suite struct AlignmentDraftTests {
    @Test func 最初の線はいまの配置で同じ高さに出る() {
        let d = AlignmentDraft(seam: deskSeam, edges: desk.edges(of: deskSeam)!)
        #expect(d.line == LinePair(first: 644, second: 540))
    }

    @Test func どちらの線も動かせて片方を動かしてももう片方は動かない() {
        var d = AlignmentDraft(seam: deskSeam, edges: desk.edges(of: deskSeam)!)
        d.slide(.first, by: -30)
        #expect(d.line == LinePair(first: 614, second: 540))
        d.slide(.second, by: 25)
        #expect(d.line == LinePair(first: 614, second: 565))
        // 離した時の2本の位置が、そのまま同じ高さになる。
        #expect(abs(d.fit.secondPosition(forFirst: 614) - 565) < 1e-9)
    }

    @Test func 線は画面の端で止まる() {
        var d = AlignmentDraft(seam: deskSeam, edges: desk.edges(of: deskSeam)!)
        d.slide(.first, by: -9999)
        d.slide(.second, by: 9999)
        #expect(d.line == LinePair(first: 0, second: 1080))
    }

    /// どちらの線で同じずれを直しても、結果は同じ。
    @Test func どちらの線を動かしても同じ結果になる() throws {
        let e = EdgePair(firstLength: 1440, secondLength: 1440, firstScale: 0.25, secondScale: 0.25, offset: 0)
        var one = AlignmentDraft(seam: deskSeam, edges: e), other = one
        one.slide(.first, by: 40)
        other.slide(.second, by: -40)
        #expect(abs(one.fit.shift - other.fit.shift) < 1e-9)
    }
}
