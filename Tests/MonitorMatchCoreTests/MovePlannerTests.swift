import Testing
@testable import MonitorMatchCore

@Suite struct MovePlannerTests {
    func fit(_ a: Arrangement, _ seam: Seam, _ first: Double, _ second: Double) -> EdgeFit {
        let e = a.edges(of: seam)!
        return EdgeFit(first: first, second: second, firstScale: e.firstScale, secondScale: e.secondScale)
    }

    @Test func 主画面は動かしても原点のまま() throws {
        let plan = try MovePlanner.plan(desk, seam: deskSeam, fit: fit(desk, deskSeam, 700, 500))
        #expect(plan.after[smallID]!.frame.origin == GridPoint(x: 0, y: 0))
        #expect(plan.after[bigID]!.frame.x == -2560)
        #expect(plan.after[bigID]!.frame.y != -104)
        #expect(plan.residual.start.rounded() == 12)
        #expect(plan.residual.end.rounded() == -12)
        #expect(!plan.after.hasOverlap && plan.after.isConnected)
        #expect(plan.alsoChanged.isEmpty)
    }

    @Test func 解像度と大きさは変えない() throws {
        let plan = try MovePlanner.plan(desk, seam: deskSeam, fit: fit(desk, deskSeam, 700, 500))
        for d in desk.displays {
            #expect(plan.after[d.id]!.frame.width == d.frame.width)
            #expect(plan.after[d.id]!.frame.height == d.frame.height)
        }
    }

    @Test func 横に3台なら先の画面も一緒に動く() throws {
        let a = Arrangement([
            display(bigID, 0, 0, 1920, 1080, mm: (480, 270), main: true),
            display(smallID, 1920, 0, 1920, 1080, mm: (480, 270)),
            display(third, 3840, 50, 1920, 1080, mm: (480, 270)),
        ])
        let seam = Seam(first: bigID, second: smallID, direction: .sideBySide)
        let plan = try MovePlanner.plan(a, seam: seam, fit: fit(a, seam, 500, 400))
        #expect(plan.after[smallID]!.frame.y == 100)
        #expect(plan.after[third]!.frame.y == 150)
        #expect(plan.alsoChanged.isEmpty)
        #expect(plan.residual.worst < 0.001)
    }

    @Test func 左右と上下の混ざった並びでは上の画面も付いてくる() throws {
        // main の右に smallID、smallID の上に third。
        let a = Arrangement([
            display(bigID, 0, 0, 1920, 1080, mm: (480, 270), main: true),
            display(smallID, 1920, 0, 1920, 1080, mm: (480, 270)),
            display(third, 2000, -1080, 1920, 1080, mm: (480, 270)),
        ])
        let seam = Seam(first: bigID, second: smallID, direction: .sideBySide)
        let plan = try MovePlanner.plan(a, seam: seam, fit: fit(a, seam, 500, 400))
        #expect(plan.after[smallID]!.frame.origin == GridPoint(x: 1920, y: 100))
        #expect(plan.after[third]!.frame.origin == GridPoint(x: 2000, y: -980))
        #expect(!plan.after.hasOverlap && plan.after.isConnected)
    }

    @Test func 上下の並びでは横に動く() throws {
        let a = Arrangement([
            display(bigID, 0, 0, 1920, 1080, mm: (480, 270), main: true),
            display(smallID, 200, 1080, 1512, 982, mm: (302, 196)),
        ])
        let seam = Seam(first: bigID, second: smallID, direction: .stacked)
        #expect(a.seams == [seam])
        let plan = try MovePlanner.plan(a, seam: seam, fit: fit(a, seam, 960, 700))
        #expect(plan.after[smallID]!.frame.y == 1080)
        #expect(plan.after[smallID]!.frame.x != 200)
        #expect(abs(plan.residual.middle) < 0.25)
    }

    @Test func 田の字の4台でも重なりや離れを作らない() throws {
        let a = Arrangement([
            display(bigID, 0, 0, 1920, 1080, mm: (480, 270), main: true),
            display(smallID, 1920, 0, 1920, 1080, mm: (480, 270)),
            display(third, 0, 1080, 1920, 1080, mm: (480, 270)),
            display(fourth, 1920, 1080, 1920, 1080, mm: (480, 270)),
        ])
        #expect(a.seams.count == 4)
        let seam = Seam(first: bigID, second: smallID, direction: .sideBySide)
        let plan = try MovePlanner.plan(a, seam: seam, fit: fit(a, seam, 500, 440))
        #expect(plan.after[smallID]!.frame.y == 60)
        #expect(plan.after[fourth]!.frame.y == 1140)
        #expect(plan.after[third]!.frame.origin == GridPoint(x: 0, y: 1080))
        #expect(!plan.after.hasOverlap && plan.after.isConnected)
        #expect(plan.alsoChanged == [Seam(first: third, second: fourth, direction: .sideBySide)])
    }

    @Test func 動かせない並びでは配置をそのままにして補正に任せる() throws {
        // third が上から bigID と smallID の両方に触れているので、smallID を上下に動かすと必ず重なるか離れる。
        let a = Arrangement([
            display(bigID, 0, 0, 1000, 1000, mm: (250, 250), main: true),
            display(smallID, 1000, 0, 1000, 1000, mm: (250, 250)),
            display(third, 500, -1000, 1000, 1000, mm: (250, 250)),
        ])
        let seam = Seam(first: bigID, second: smallID, direction: .sideBySide)
        let measured = fit(a, seam, 500, 600)
        let plan = try MovePlanner.plan(a, seam: seam, fit: measured)
        #expect(plan.needsCorrectionOnly && !plan.changesAnything && plan.after == a)
        #expect(plan.residual.worst.rounded() == 25, "残るずれは、いまの配置のもの")
        #expect(Crossing(plan.after, fits: [seam: measured]).corrects(seam))
    }

    @Test func どの組み合わせで動かしても並びは壊れない() {
        // 位置をいろいろ変えた3台で、重なりや離れが出ないことを確かめる。
        for dy in stride(from: -900, through: 900, by: 150) {
            for tx in stride(from: -1400, through: 1800, by: 400) {
                let a = Arrangement([
                    display(bigID, 0, 0, 2560, 1440, mm: (602, 339), main: true),
                    display(smallID, 2560, dy, 1920, 1080, mm: (410, 231)),
                    display(third, tx, 1440, 1512, 982, mm: (302, 196)),
                ])
                guard !a.hasOverlap, a.isConnected else { continue }
                for seam in a.seams {
                    for line in [100.0, 500, 900] {
                        guard let plan = try? MovePlanner.plan(a, seam: seam, fit: fit(a, seam, line, 500)) else { continue }
                        #expect(!plan.after.hasOverlap)
                        #expect(plan.after.isConnected)
                        #expect(plan.after[bigID]!.frame.origin == GridPoint(x: 0, y: 0))
                    }
                }
            }
        }
    }

    @Test func 主画面に近い順に進む() {
        #expect(MovePlanner.steps(desk) == [deskSeam])
        // third - bigID - smallID(主画面) の順に横に並ぶ。
        var a = desk
        a.displays.append(display(third, -4480, 0, 1920, 1080, mm: (480, 270)))
        let far = Seam(first: third, second: bigID, direction: .sideBySide)
        #expect(MovePlanner.steps(a) == [deskSeam, far])
    }

    @Test func 輪になった並びでは先に合わせた境目をずらさない() throws {
        var a = Arrangement([
            display(bigID, 0, 0, 1920, 1080, mm: (480, 270), main: true),
            display(smallID, 1920, 0, 1920, 1080, mm: (480, 270)),
            display(third, 0, 1080, 1920, 1080, mm: (480, 270)),
            display(fourth, 1920, 1080, 1920, 1080, mm: (480, 270)),
        ])
        let steps = MovePlanner.steps(a)
        #expect(steps.count == 4)
        #expect(steps[..<2].allSatisfy { $0.contains(bigID) })
        // 順に合わせていっても、前に合わせた境目は動かない。
        for (i, step) in steps[..<2].enumerated() {
            let done = Array(steps[..<i])
            // 1つ目で下の段が右へずれる。2つ目は、その段とぶつからない上へ動かす。
            let line = i == 0 ? (500.0, 440.0) : (440.0, 500.0)
            let plan = try MovePlanner.plan(a, seam: step, fit: fit(a, step, line.0, line.1), keeping: done)
            #expect(Set(plan.alsoChanged).isDisjoint(with: done))
            a = plan.after
            #expect(!a.hasOverlap && a.isConnected)
            #expect(MovePlanner.steps(a).count == 4, "斜めの2台のわずかな接触は、案内に入れない")
            if i == 0 {
                #expect(try MovePlanner.plan(a, seam: steps[1], fit: fit(a, steps[1], 500, 440), keeping: [step]).needsCorrectionOnly)
            }
        }
    }

    @Test func 動かせない境目も案内に入れる() {
        let a = Arrangement([
            display(bigID, 0, 0, 1000, 1000, mm: (250, 250), main: true),
            display(smallID, 1000, 0, 1000, 1000, mm: (250, 250)),
            display(third, 500, -1000, 1000, 1000, mm: (250, 250)),
        ])
        #expect(Set(MovePlanner.steps(a)) == Set(a.seams))
    }

    @Test func 無くなった境目と実寸の分からない画面は断る() {
        let gone = Seam(first: smallID, second: bigID, direction: .stacked)
        #expect(throws: PlanError.seamUnavailable) {
            try MovePlanner.plan(desk, seam: gone, fit: EdgeFit(firstScale: 1, secondScale: 1, shift: 0))
        }
        var unknown = desk
        unknown.displays[1].size = nil
        #expect(throws: PlanError.seamUnavailable) {
            try MovePlanner.plan(unknown, seam: deskSeam, fit: EdgeFit(firstScale: 1, secondScale: 1, shift: 0))
        }
    }

    @Test func 角だけで触れている組は境目にしない() {
        let a = Arrangement([
            display(bigID, 0, 0, 100, 100, mm: (25, 25), main: true),
            display(smallID, 100, 100, 100, 100, mm: (25, 25)),
        ])
        #expect(a.seams.isEmpty)
        #expect(!a.isConnected)
    }

    @Test func 同じ名前の画面は位置で見分ける() {
        var a = desk
        a.displays[0].name = "Office 24"
        a.displays[1].name = "Office 24"
        #expect(a.nameMarks == [bigID: .left, smallID: .right])
        #expect(desk.nameMarks.isEmpty)
    }
}
