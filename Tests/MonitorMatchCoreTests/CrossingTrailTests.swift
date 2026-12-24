import Testing
@testable import MonitorMatchCore

@Suite struct CrossingTrailTests {
    let fit = desk.edges(of: deskSeam)!.assumedFit

    /// 作り物の Mac で、右の画面の `y` から左へまっすぐ動かし、本物と同じ順で位置を渡す。
    private func cross(y: Double, corrected: Bool, step: Double = 12) -> CrossingTrail {
        var mac = PretendMac(desk, crossing: corrected ? Crossing(desk, fits: [deskSeam: fit]) : nil, at: CursorPoint(x: 800, y: y))
        var trail = CrossingTrail(desk, seam: deskSeam)!
        for i in 0..<130 {
            mac.move(-step, 0)
            _ = trail.add(mac.cursor, at: Double(i) * 0.008)
        }
        return trail
    }

    /// 机の上の高さ（mm）。
    private func heights(_ trail: CrossingTrail) -> (left: Double, right: Double)? {
        guard let l = trail.parts.first(where: { $0.display == bigID })?.points.first,
              let r = trail.parts.first(where: { $0.display == smallID })?.points.first else { return nil }
        #expect(l.x == 2560 && r.x == 0, "境目まで描く")
        return (l.y * fit.firstScale, r.y * fit.secondScale + fit.shift)
    }

    @Test(arguments: [30.0, 540, 1050]) func 補正が効いていれば跡は机の上でつながる(y: Double) throws {
        let h = try #require(heights(cross(y: y, corrected: true)))
        #expect(abs(h.left - h.right) < 1)
    }

    @Test func ずれていれば跡にも段が付く() throws {
        let h = try #require(heights(cross(y: 30, corrected: false)))
        #expect(abs(h.left - h.right) > 8)
    }

    @Test func 跡は決めた長さで切れる() {
        for part in cross(y: 540, corrected: true).parts {
            let d = desk[part.display]!, mm = d.size!.width / Double(d.frame.width)
            let xs = part.points.map(\.x)
            #expect((xs.max()! - xs.min()!) * mm <= CrossingTrail.reach + 0.01)
            #expect(xs.allSatisfy { (0...Double(d.frame.width)).contains($0) })
        }
    }

    @Test func 越えなければ何も出ずほかの画面へ出たら消える() {
        var trail = CrossingTrail(desk, seam: deskSeam)!
        for i in 0..<50 { let shown = trail.add(CursorPoint(x: 800 - Double(i), y: 300), at: Double(i) * 0.01); #expect(!shown) }
        #expect(trail.parts.isEmpty)
        trail = cross(y: 540, corrected: true)
        #expect(!trail.parts.isEmpty)
        _ = trail.add(CursorPoint(x: 0, y: 5000), at: 9)
        #expect(trail.parts.isEmpty)
    }

    @Test func 越えた直後の直す前の位置は跡に入れない() throws {
        var trail = CrossingTrail(desk, seam: deskSeam)!
        for (t, x, y) in [(0.0, 40.0, 60.0), (0.01, 20, 60), (0.02, -5, 60), (0.03, -20, 6), (0.05, -60, 6), (0.06, -90, 6)] {
            _ = trail.add(CursorPoint(x: x, y: y), at: t)
        }
        let left = try #require(trail.parts.first { $0.display == bigID })
        #expect(left.points.allSatisfy { $0.y == 6 + 104 })
    }
}
