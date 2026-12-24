import Testing
@testable import MonitorMatchCore

@Suite struct PhysicalSizeTests {
    @Test func ふつうの実寸はそのまま使う() {
        let s = SizeMM(width: 409.8, height: 230.5)
        #expect(PhysicalSize.usable(reported: s, width: 1920, height: 1080) == s)
        // ノートの画面と、大きいテレビ。
        #expect(PhysicalSize.usable(reported: SizeMM(width: 302, height: 196), width: 1512, height: 982) != nil)
        #expect(PhysicalSize.usable(reported: SizeMM(width: 1218, height: 685), width: 1920, height: 1080) != nil)
    }

    @Test func 使えない値は分からないものとして扱う() {
        let bad: [(Double, Double)] = [
            (0, 0), (-1, 300), (.nan, 300),
            (160, 90), (1600, 900),                       // 縦横の比をそのまま申告
            (1920 * 25.4 / 72, 1080 * 25.4 / 72),         // Mac の仮の値
            (40, 22), (9000, 5000), (410, 410),
        ]
        for (w, h) in bad {
            #expect(PhysicalSize.usable(reported: SizeMM(width: w, height: h), width: 1920, height: 1080) == nil, "\(w)×\(h)")
        }
    }

    @Test func 縦置きは縦横を入れ替える() {
        #expect(PhysicalSize.usable(reported: SizeMM(width: 602, height: 339), width: 1440, height: 2560)
            == SizeMM(width: 339, height: 602))
    }

    @Test func インチから実寸を出す() throws {
        let s = try #require(PhysicalSize.fromInches(27, width: 2560, height: 1440))
        #expect(abs(s.width - 597.7) < 0.1)
        #expect(abs(s.diagonalInches - 27) < 1e-9)
        #expect(PhysicalSize.fromInches(0, width: 2560, height: 1440) == nil)
        #expect(PhysicalSize.fromInches(500, width: 2560, height: 1440) == nil)
    }
}

@Suite struct DeskLayoutTests {
    @Test func 実寸の比率で並べる() throws {
        let rects = DeskLayout.rects(desk, fits: [:], gap: 40)
        let a = try #require(rects[bigID]), b = try #require(rects[smallID])
        #expect(a.width == 602 && a.height == 339 && b.width == 410 && b.height == 231)
        #expect(abs(b.x - a.maxX - 40) < 1e-9)
        // 通れる範囲の真ん中どうしが同じ高さ。
        #expect(abs((a.y + 644 * 339 / 1440) - (b.y + 540 * 231 / 1080)) < 1e-6)
    }

    @Test func 大きさの違う4台が輪に並んでも図の上で重ならない() {
        let a = Arrangement([
            display(bigID, 0, 0, 2560, 1440, mm: (602, 339), main: true),
            display(smallID, 2560, 0, 1920, 1080, mm: (410, 231)),
            display(third, 0, 1440, 1920, 1080, mm: (700, 394)),
            display(fourth, 1920, 1440, 3840, 2160, mm: (600, 337)),
        ])
        let rects = Array(DeskLayout.rects(a, fits: [:], gap: 20).values)
        #expect(rects.count == 4)
        for (i, p) in rects.enumerated() {
            for q in rects[(i + 1)...] {
                let ox = min(p.maxX, q.maxX) - max(p.x, q.x), oy = min(p.maxY, q.maxY) - max(p.y, q.y)
                #expect(!(ox > 0.5 && oy > 0.5))
            }
        }
    }
}
