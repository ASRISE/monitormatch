import Testing
@testable import MonitorMatchCore

private let a = DisplayID("a"), b = DisplayID("b"), c = DisplayID("c"), d = DisplayID("d")

/// 同じ大きさの画面を、マス目の場所に並べる。先頭が主画面。
private func grid(_ items: [(DisplayID, Int, Int)]) -> Arrangement {
    Arrangement(items.enumerated().map { i, item in
        display(item.0, item.1 * 1920, item.2 * 1080, 1920, 1080, mm: (480, 270), main: i == 0)
    }).anchoredAtMain
}

private func seam(_ first: DisplayID, _ second: DisplayID, _ direction: SeamDirection = .sideBySide) -> Seam {
    Seam(first: first, second: second, direction: direction)
}

@Suite struct RearrangerTests {
    /// つかんだ画面を、`id` の真ん中から (dx, dy) mm の所へ持ってくる。
    private func drop(_ r: Rearranger, on id: DisplayID, _ dx: Double, _ dy: Double) -> Rearranger.Option {
        var rect = r.desk[r.moving]!
        rect.x = r.desk[id]!.midX + dx - rect.width / 2
        rect.y = r.desk[id]!.midY + dy - rect.height / 2
        return r.option(at: rect)
    }

    private func rearranger(_ arrangement: Arrangement, _ id: DisplayID, _ fits: [Seam: EdgeFit] = [:]) -> Rearranger {
        Rearranger(arrangement, moving: id, fits: fits, gap: 16)!
    }

    @Test func 二台を左右と上下に並べ替える() {
        let r = rearranger(grid([(a, 0, 0), (b, 1, 0)]), b)
        #expect(drop(r, on: a, -450, 6).arrangement.seams == [seam(b, a)])
        #expect(drop(r, on: a, 10, -260).arrangement.seams == [seam(b, a, .stacked)])
        #expect(drop(r, on: a, 10, 260).arrangement.seams == [seam(a, b, .stacked)])
        // 主画面をつかんでも、主画面は変わらず、原点のまま。
        let main = rearranger(r.before, a), moved = drop(main, on: b, 470, 0)
        #expect(moved.arrangement.seams == [seam(b, a)] && moved.arrangement.main?.id == a)
        #expect(moved.arrangement[a]!.frame.origin == GridPoint(x: 0, y: 0))
        #expect(moved.arrangement[b]!.frame.origin == GridPoint(x: -1920, y: 0))
    }

    @Test func 段違いに置くと図で見たとおりの段差になる() {
        let r = rearranger(desk, bigID)
        var rect = r.desk[bigID]!
        let old = rect.y
        rect.y += 100
        let option = r.option(at: rect), picture = r.picture(option)
        #expect(option.arrangement.seams == [deskSeam])
        #expect(option.arrangement[bigID]!.frame.y > -104 + 400)
        #expect(abs(picture[bigID]!.y - old - 100) < 1 && picture[smallID] == r.desk[smallID])
        #expect(abs(option.target.y - rect.y) < 0.5)
    }

    @Test func ほとんど動かさなければ元のまま() {
        let r = rearranger(desk, bigID)
        var rect = r.desk[bigID]!
        rect.x += 20
        rect.y -= 15
        #expect(r.option(at: rect).isUnchanged && r.option(at: rect).arrangement == desk)
    }

    @Test func 上の端がほとんどそろっていればそろえる() {
        let r = rearranger(grid([(a, 0, 0), (b, 1, 0)]), b)
        #expect(drop(r, on: a, -480, 9).arrangement[b]!.frame.origin == GridPoint(x: -1920, y: 0))
    }

    @Test func 真ん中を抜くと残りを詰める() {
        let r = rearranger(grid([(a, 0, 0), (b, 1, 0), (c, 2, 0)]), b)
        let end = drop(r, on: c, 480, 0)
        #expect(end.arrangement.seams == [seam(a, c), seam(c, b)])
        #expect(end.arrangement[c]!.frame.origin == GridPoint(x: 1920, y: 0))
        let above = drop(r, on: a, 0, -280)
        #expect(Set(above.arrangement.seams) == [seam(a, c), seam(b, a, .stacked)])
        // どちらの図でも、付いた相手はつかむ前と同じ場所にいる。
        #expect(r.picture(end)[c] == r.desk[c] && r.picture(above)[a] == r.desk[a])
    }

    @Test func 二台の間に差し込む() {
        let r = rearranger(grid([(a, 0, 0), (b, 1, 0), (c, 2, 0)]), a)
        let option = drop(r, on: b, 245, 20)
        #expect(option.arrangement.seams == [seam(b, a), seam(a, c)])
        #expect(option.arrangement.main?.id == a)
        // 縦の並びでも同じ。
        let column = rearranger(grid([(a, 0, 0), (b, 0, 1), (c, 0, 2)]), c)
        #expect(drop(column, on: a, 0, 140).arrangement.seams == [seam(a, c, .stacked), seam(c, b, .stacked)])
    }

    @Test func 角に置くと両どなりに付く() {
        // L字の内側に4台目が入ると、田の字になる。
        let r = rearranger(grid([(a, 0, 0), (b, 1, 0), (c, 0, 1), (d, 2, 0)]), d)
        let option = drop(r, on: b, 15, 280)
        #expect(Set(option.arrangement.seams) == [seam(a, b), seam(c, d), seam(a, c, .stacked), seam(b, d, .stacked)])
    }

    @Test func 角だけで触れていた画面も付けられる() {
        let apart = grid([(a, 0, 0), (b, 1, 1), (c, 2, 0)])
        #expect(!apart.isConnected)
        let option = drop(rearranger(apart, c), on: a, 480, 0)
        #expect(option.arrangement.isConnected && !option.arrangement.hasOverlap && option.arrangement.seams.contains(seam(a, c)))
    }

    @Test func 大きい画面の右に小さい2台を縦に並べる() {
        let start = Arrangement([
            display(a, 0, 0, 3440, 1440, mm: (797, 334), main: true),
            display(b, 3440, 0, 1512, 982, mm: (302, 196)),
            display(c, 4952, 0, 1512, 982, mm: (302, 196)),
        ])
        let option = drop(rearranger(start, c), on: b, 0, 200)
        #expect(Set(option.arrangement.seams) == [seam(a, b), seam(a, c), seam(b, c, .stacked)])
        #expect(option.arrangement[b]!.frame.origin == GridPoint(x: 3440, y: 0), "つかんでいない画面は動かない")
    }

    // MARK: どこに置いても

    /// どの並びの、どの画面を、どこへ持っていっても、Mac が受け付ける配置だけを返す。
    @Test(arguments: RealDesk.all)
    func どこで離しても正しい配置になる(_ real: RealDesk) {
        let start = Tuned(real)
        var worst = 0.0
        for moving in start.arrangement.displays.map(\.id) {
            let r = rearranger(start.arrangement, moving, start.fits), size = r.desk[moving]!
            let left = r.desk.values.map(\.x).min()! - size.width, right = r.desk.values.map(\.maxX).max()!
            let top = r.desk.values.map(\.y).min()! - size.height, bottom = r.desk.values.map(\.maxY).max()!
            for i in 0...8 { for j in 0...8 {
                let rect = RectMM(x: left + (right - left) * Double(i) / 8, y: top + (bottom - top) * Double(j) / 8, width: size.width, height: size.height)
                check(r.option(at: rect), r, &worst)
            } }
            for arrow in Rearranger.Arrow.allCases {
                // 同じ向きに押し続けると、必ず行き止まりになる。
                var now: Rearranger.Option?, count = 0
                while let next = r.option(arrow, from: now), count < 20 {
                    check(next, r, &worst)
                    now = next
                    count += 1
                }
                #expect(count < 20)
            }
        }
        // 差し込むときは2台の真ん中を基準にするので、半分まではずれる。
        #expect(worst < 1, "\(worst)")
    }

    private func check(_ option: Rearranger.Option, _ r: Rearranger, _ worst: inout Double) {
        let after = option.arrangement, before = r.before
        #expect(!after.hasOverlap && after.isConnected)
        #expect(after.displays.map(\.id) == before.displays.map(\.id))
        #expect(after.main?.id == before.main?.id && after.main?.frame.origin == GridPoint(x: 0, y: 0))
        for d in before.displays { #expect(after[d.id]!.frame.width == d.frame.width && after[d.id]!.frame.height == d.frame.height) }
        // つかんだ画面は、わずかに触れているだけではない相手を持つ。
        #expect(option.isUnchanged || after.seams.contains { $0.contains(r.moving) && !after.isSliver($0) })
        // 選んだ基準にした場所と、置いた後の図が、食い違わない。
        let shown = r.picture(option)[r.moving]!, far = max(abs(shown.midX - option.target.midX), abs(shown.midY - option.target.midY))
        #expect(r.picture(option).count == before.displays.count)
        worst = max(worst, far / max(shown.width, shown.height))
        // つかんでいない2台の境目は、離れるか、そのまま。段差は変わらない。
        for seam in after.seams where !seam.contains(r.moving) && before.seams.contains(seam) && !before.isSliver(seam) {
            #expect(after.offset(of: seam) == before.offset(of: seam))
        }
        for seam in r.change(option).toAlign { #expect(r.change(option).keptFits[seam] == nil) }
    }

    // MARK: 矢印キー

    @Test func 矢印キーで上下左右へ動く() throws {
        let r = rearranger(desk, bigID)
        #expect(r.option(.left, from: nil) == nil, "もう左の端にいる")
        #expect(try #require(r.option(.right, from: nil)).arrangement.seams == [seam(smallID, bigID)])
        let up = try #require(r.option(.up, from: nil))
        #expect(up.arrangement.seams == [seam(bigID, smallID, .stacked)])
        #expect(try #require(r.option(.down, from: nil)).arrangement.seams == [seam(smallID, bigID, .stacked)])
        // 上からさらに左を押すと、元の場所に戻る。
        let back = try #require(r.option(.left, from: up))
        #expect(back.isUnchanged)
    }

    @Test func 矢印キーでも1つずつ間に入る() throws {
        let r = rearranger(grid([(a, 0, 0), (b, 1, 0), (c, 2, 0)]), a)
        let first = try #require(r.option(.right, from: nil))
        #expect(first.arrangement.seams == [seam(b, a), seam(a, c)])
        let second = try #require(r.option(.right, from: first))
        #expect(second.arrangement.seams == [seam(b, c), seam(c, a)])
        #expect(r.option(.right, from: second) == nil)
    }

    // MARK: 前に合わせた値

    @Test func 動いていない境目の値は残り新しい境目だけを合わせる() {
        let start = grid([(a, 0, 0), (b, 1, 0), (c, 2, 0)])
        let fits = [seam(a, b): start.edges(of: seam(a, b))!.assumedFit, seam(b, c): start.edges(of: seam(b, c))!.assumedFit]
        let r = rearranger(start, c, fits), option = drop(r, on: a, -480, 0), change = r.change(option)
        #expect(option.arrangement.seams == [seam(c, a), seam(a, b)])
        #expect(change.outdated.isEmpty && change.toAlign == [seam(c, a)])
        #expect(change.keptFits == fits, "離れた境目の値も、戻したときのために残す")
    }

    @Test func 同じ相手との段差を変えたら前の値は忘れる() {
        let fits = [deskSeam: desk.edges(of: deskSeam)!.assumedFit]
        let r = rearranger(desk, bigID, fits)
        var rect = r.desk[bigID]!
        rect.y += 90
        let change = r.change(r.option(at: rect))
        #expect(change.outdated == [deskSeam] && change.keptFits.isEmpty && change.toAlign == [deskSeam])
    }

    @Test func 前に合わせたことのある並びに戻すと覚えた段差になる() {
        // 右に置いたときの値を覚えている。
        let known = EdgeFit(firstScale: 410.0 / 1920, secondScale: 602.0 / 2560, shift: -60)
        let r = rearranger(desk, bigID, [seam(smallID, bigID): known])
        let option = drop(r, on: smallID, 500, 30), e = option.arrangement.edges(of: seam(smallID, bigID))!
        #expect(e.offset == known.bestOffset(firstLength: 1080, secondLength: 1440))
        #expect(r.change(option).toAlign.isEmpty && r.change(option).outdated.isEmpty)
    }

    @Test func 並べ替えと続けて合わせた分は1回で戻る() throws {
        final class Desks: DeskStore { var desks: [DeskFits] = [] }
        let old = desk.edges(of: deskSeam)!.assumedFit, store = Desks(), port = FakePort(desk), records = MemoryStore()
        let memory = FitMemory(store: store), changer = ArrangementChanger(port: port, store: records)
        memory.load(desk)
        memory.begin()
        memory.record(old, for: deskSeam)

        let r = rearranger(desk, bigID, memory.fits)
        var rect = r.desk[bigID]!
        rect.y += 90
        let option = r.option(at: rect), change = r.change(option)
        changer.begin()
        try changer.apply(from: desk, to: option.arrangement)
        memory.rearranged(forgetting: change.outdated)
        #expect(memory.fits.isEmpty && memory.canUndoAll)
        // 続けて線を合わせる。
        for shift in [80.0, 60] {
            let now = port.read().arrangement!, fit = EdgeFit(firstScale: old.firstScale, secondScale: old.secondScale, shift: old.shift - shift)
            try changer.apply(from: now, to: MovePlanner.plan(now, seam: deskSeam, fit: fit).after)
            memory.record(fit, for: deskSeam)
            #expect(memory.fits == [deskSeam: fit])
        }
        #expect(port.writes.count == 3)
        // 開き直しても、並べ替える前まで1回で戻る。
        let next = FitMemory(store: store)
        next.load(port.read().arrangement)
        try ArrangementChanger(port: port, store: records).restorePrevious()
        next.undoAll()
        #expect(port.read().arrangement == desk && next.fits == [deskSeam: old])
    }

    @Test func つかんで動かす計算は手の動きに遅れない() {
        let start = RealDesk.all.last!.arrangement, r = rearranger(start, start.displays[2].id), clock = ContinuousClock()
        let took = clock.measure { for i in 0..<100 { _ = r.option(at: RectMM(x: Double(i) * 10, y: 100, width: 527, height: 296)) } }
        #expect(took < .seconds(1.6), "1回 16ミリ秒より短い: \(took / 100)")
    }
}
