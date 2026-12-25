import Foundation
import Testing
@testable import MonitorMatchCore

/// 手前や奥にある画面、内側へ向けた画面、後ろへ倒した画面。座った所から見て、線を合わせた後に何 mm 残るか。
@Suite struct DepthTests {
    typealias End = AlignmentDraft.End
    static let note = DisplayID("note"), wide = DisplayID("wide"), east = DisplayID("east")

    /// 左に 14インチの MacBook、右に 27インチ。
    static let beside = Arrangement([display(note, 0, 0, 1512, 982, mm: (302, 196), main: true), display(wide, 1512, -300, 2560, 1440, mm: (602, 339))])
    /// 27インチの下に MacBook。
    static let stacked = Arrangement([display(note, 0, 0, 1512, 982, mm: (302, 196), main: true), display(wide, -524, -1440, 2560, 1440, mm: (602, 339))])
    /// 27インチを3台。
    static let three = Arrangement([display(note, -2560, 0, 2560, 1440, mm: (602, 339)), display(wide, 0, 0, 2560, 1440, mm: (602, 339), main: true),
                                    display(east, 2560, 0, 2560, 1440, mm: (602, 339))])

    /// 合わせた後に残る mm。1か所、2か所（動かせる端のうち、悪い方）、3か所（悪い方の順）。
    static func worst(_ seat: Seat, _ seam: Seam, slip: Int = 0) -> [Double] {
        let start = AlignmentDraft(seat.arrangement, seam: seam)!, open = End.allCases.filter { seat.align(start).end($0, .first) != nil }
        func left(_ ends: [End]) -> Double { seat.worst(seam, seat.align(start, ends: ends, slip: slip).fit) }
        return [left([]), open.map { left([$0]) }.max() ?? left([]), max(left([.low, .high]), left([.high, .low]))]
    }

    /// 1本目を合わせた後に、動かせる端の数。向かい合う所が短いと、2つに足りない。
    static func ends(_ seat: Seat) -> Int {
        let draft = seat.align(AlignmentDraft(seat.arrangement, seam: seat.arrangement.seams[0])!)
        return End.allCases.filter { draft.end($0, .first) != nil }.count
    }

    static func text(_ v: [Double]) -> String { v.map { String(format: "%5.1fmm", $0) }.joined(separator: " / ") }

    /// MacBook と 27インチ。`depth` は、27インチがどれだけ奥か。`drop` は、目から MacBook の真ん中までの下がり。250 なら、下の端は 27インチの下へはみ出す。
    static func besideSeat(_ distance: Double, depth: Double, lean: Double = 0, turn: Double = 0, roll: Double = 0, drop: Double = 250) -> Seat {
        Seat(beside, [note: .init(.init(-160, drop, distance), turn: -turn, lean: lean, roll: roll), wide: .init(.init(310, 150, distance + depth))])
    }
    static func stackedSeat(_ distance: Double, depth: Double, lean: Double = 0, turn: Double = 0) -> Seat {
        Seat(stacked, [note: .init(.init(0, 330, distance), turn: turn, lean: lean), wide: .init(.init(0, 40, distance + depth))])
    }

    static let distances = [500.0, 600, 700, 800], depths = [0.0, 100, 150, 200, 250]

    @Test func 正面に同じ距離で並ぶなら1か所で合う() {
        for d in Self.distances {
            for seat in [Self.besideSeat(d, depth: 0), Self.stackedSeat(d, depth: 0)] {
                let seam = seat.arrangement.seams[0], start = AlignmentDraft(seat.arrangement, seam: seam)!, draft = seat.align(start)
                #expect(seat.worst(seam, draft.fit) < 0.25 && !draft.isStretched)
                // 端の線も、初めからつながっている。
                for end in End.allCases {
                    guard let a = draft.end(end, .first), let b = draft.end(end, .second) else { continue }
                    let x = Double(draft.line.first) * draft.edges.firstScale + a, y = Double(draft.line.second) * draft.edges.secondScale + b
                    #expect(abs(seat.facing(seam, .first, x) - y) < 0.25)
                }
            }
        }
    }

    @Test func 手前と奥なら2か所で合う() {
        for (name, make) in [("左右", { Self.besideSeat($0, depth: $1) }), ("上下", { Self.stackedSeat($0, depth: $1) })] as [(String, (Double, Double) -> Seat)] {
            for depth in Self.depths.dropFirst() {
                // 500mm の近さで 250mm 奥だと、低い MacBook と向かい合う所が 61mm しか無く、端の線は出ない。1か所だけになる。
                let all = Self.distances.map { make($0, depth) }.filter { Self.ends($0) > 0 }.map { Self.worst($0, $0.arrangement.seams[0]) }
                #expect(all.count >= 3)
                let top = (0..<3).map { i in all.map { $0[i] }.max()! }
                print("\(name) \(Int(depth))mm 手前:", Self.text(top))
                #expect(top[0] > 5 && top[1] < 1 && top[2] < 1, "\(name) \(depth) \(top)")
            }
        }
    }

    @Test func 後ろへ倒しても内側へ向けても3か所で合う() {
        var cases: [(String, Seat)] = []
        for d in Self.distances { for depth in Self.depths { for lean in [10.0, 20, 30] {
            for drop in [130.0, 250] { cases.append(("左右・後ろへ\(Int(lean))度", Self.besideSeat(d, depth: depth, lean: lean, drop: drop))) }
            cases.append(("上下・後ろへ\(Int(lean))度", Self.stackedSeat(d, depth: depth, lean: lean)))
            cases.append(("左右・後ろへ\(Int(lean))度・内側へ30度", Self.besideSeat(d, depth: depth, lean: lean, turn: 30, drop: 130)))
        }
        for turn in [15.0, 30, 45] {
            cases.append(("左右・内側へ\(Int(turn))度", Self.besideSeat(d, depth: depth, turn: turn, drop: 130)))
            if turn < 45 { cases.append(("上下・横へ\(Int(turn))度", Self.stackedSeat(d, depth: depth, turn: turn))) }
        }
        cases.append(("左右・面の中で3度", Self.besideSeat(d, depth: depth, lean: 20, roll: 3, drop: 130)))
        } }
        for (key, group) in Dictionary(grouping: cases, by: { "\($0.0)｜端の線\(Self.ends($0.1))つ" }).sorted(by: { $0.key < $1.key }) {
            let all = group.map { Self.worst($0.1, $0.1.arrangement.seams[0]) }, top = (0..<3).map { i in all.map { $0[i] }.max()! }, name = group[0].0
            print("\(key)（\(group.count)通り）:", Self.text(top))
            // 線から画面の端までが短い側では、端の線が出ないか、もう片方を動かした後に出なくなることがある。ずれが残るのは、その短い所だけ。
            switch Self.ends(group[0].1) {
            case 2: #expect(top[2] < 6 && all.filter { $0[2] >= 1 }.count <= 2, "\(key) \(top)")
            case 1: #expect(top[2] < 6, "\(key) \(top)")
            default: #expect(group.allSatisfy { seat in seat.1.shared(seat.1.arrangement.seams[0]).map { $0.upperBound - $0.lowerBound < 90 } ?? true }, "\(key)")
            }
            if name.hasPrefix("左右・内側へ") { #expect(top[1] < 1, "左右の並びで内側へ向けただけなら、2か所で足りる") }
        }
    }

    @Test func 二台とも内側と三台の両端が内側() {
        for turn in [15.0, 30, 45] {
            let c = cos(turn * .pi / 180), s = sin(turn * .pi / 180)
            for back in [0.0, 100, 250] {
                // 2台が、真ん中で接したまま両方とも内側を向く。右の画面は `back` だけ奥。
                let pair = Arrangement([Self.three.displays[0], display(Self.wide, 0, 0, 2560, 1440, mm: (602, 339), main: true)])
                let two = Seat(pair, [Self.note: .init(.init(-301 * c, 80, 700 - 301 * s), turn: -turn), Self.wide: .init(.init(301 * c, 80, 700 + back - 301 * s), turn: turn)])
                // 3台。両端が内側を向き、真ん中だけ `back` だけ奥。
                let all = Seat(Self.three, [Self.note: .init(.init(-301 - 301 * c, 80, 650 - 301 * s), turn: -turn), Self.wide: .init(.init(0, 80, 650 + back)),
                                            Self.east: .init(.init(301 + 301 * c, 80, 650 - 301 * s), turn: turn)])
                for (name, seat) in [("2台", two), ("3台", all)] {
                    for seam in seat.arrangement.seams {
                        let left = Self.worst(seat, seam)
                        print("\(name) 内側へ\(Int(turn))度・奥行きの差\(Int(back))mm:", Self.text(left))
                        #expect(left[1] < 1 && left[2] < 1 && (back > 0 || left[0] < 1), "\(name) \(turn) \(back) \(left)")
                    }
                }
            }
        }
    }

    /// 合わせるときに、どの所も1ポイントずつ、いちばん悪い向きに狂ったとき。
    @Test func 少し狂っても離れた所が大きくずれない() {
        for lean in [0.0, 20, 30] { for depth in Self.depths { for slip in [-1, 1] {
            for seat in [Self.besideSeat(600, depth: depth, lean: lean, drop: 130), Self.stackedSeat(600, depth: depth, turn: lean)] {
                let left = Self.worst(seat, seat.arrangement.seams[0], slip: slip)
                #expect(left[2] < 2.5, "\(lean) \(depth) \(left)")
            }
        } } }
    }

    // MARK: 覚える値

    /// 比を入れる前の式。1か所だけ合わせた人の答えは、これと同じでないといけない。
    @Test func 一か所だけなら前の版と同じ値() {
        for a in [desk, Self.beside, Self.stacked] {
            let seam = a.seams[0]
            for delta in [-150, -7, 0, 40, 220] {
                var draft = AlignmentDraft(a, seam: seam)!
                draft.slide(.first, by: delta)
                draft.chooseEnds()
                let e = draft.edges, fit = draft.fit, shift = Double(draft.line.first) * e.firstScale - Double(draft.line.second) * e.secondScale
                #expect(fit == EdgeFit(firstScale: e.firstScale, secondScale: e.secondScale, shift: shift))
                for p in stride(from: -200.0, through: 2800, by: 37) {
                    #expect(fit.secondPosition(forFirst: p) == (p * e.firstScale - shift) / e.secondScale)
                    #expect(fit.firstPosition(forSecond: p) == (p * e.secondScale + shift) / e.firstScale)
                    #expect(fit.error(at: p, offset: 33) == shift + (p - 33) * e.secondScale - p * e.firstScale)
                }
            }
        }
    }

    @Test func 前の版で覚えた値を読める() throws {
        let old = #"{"firstScale":0.235,"secondScale":0.2,"shift":12.5}"#
        let fit = try JSONDecoder().decode(EdgeFit.self, from: Data(old.utf8))
        #expect(fit == EdgeFit(firstScale: 0.235, secondScale: 0.2, shift: 12.5) && fit.ratio == 1 && fit.bend == 0)
        let new = EdgeFit(firstScale: 0.235, secondScale: 0.2, shift: 12.5, ratio: 0.8, bend: 0.0004)
        #expect(try JSONDecoder().decode(EdgeFit.self, from: JSONEncoder().encode(new)) == new)
    }

    /// 合わせ直すときは、前の線がそのまま出て、さわらずに終われば値も同じ。
    @Test func もう一度開いても形が変わらない() {
        let seat = Self.besideSeat(600, depth: 150, lean: 20, drop: 130), seam = seat.arrangement.seams[0]
        let draft = seat.align(AlignmentDraft(seat.arrangement, seam: seam)!, ends: [.low, .high]), again = AlignmentDraft(seat.arrangement, seam: seam, known: draft.fit)!
        #expect(again.fit == draft.fit && again.isStretched)
        #expect(zip(again.ticks(.first), again.ticks(.second)).allSatisfy { a, b in
            let x = Double(again.line.first) * again.edges.firstScale + a, y = Double(again.line.second) * again.edges.secondScale + b
            return abs(seat.facing(seam, .first, x) - y) < 1
        })
        // 片方の端だけを直しても、もう片方は動かない。
        var next = again
        let still = next.end(.low, .second)
        next.slide(.high, on: .second, by: 9)
        #expect(abs(next.end(.low, .second)! - still!) < 1e-9 && next.end(.high, .second) != again.end(.high, .second))
    }

    // MARK: 端の線

    @Test func 端を動かしても1本目は動かない() {
        for (end, side) in [(End.low, EdgeMap.Side.first), (.high, .second)] {
            var draft = AlignmentDraft(Self.beside, seam: Self.beside.seams[0])!
            let line = draft.line
            draft.slide(end, on: side, by: 60)
            #expect(draft.line == line && draft.isStretched)
            #expect(abs(draft.fit.secondPosition(forFirst: Double(line.first)) - Double(line.second)) < 1e-6)
            // 戻せば、1か所だけ合わせたときと同じになる。
            draft.slide(end, on: side, by: -60)
            #expect(draft.fit.isNearly(AlignmentDraft(Self.beside, seam: Self.beside.seams[0])!.fit, firstLength: draft.edges.firstLength))
        }
    }

    @Test func 接している所が短ければ端の線は無い() {
        let a = Arrangement([display(Self.note, 0, 0, 1920, 1080, mm: (527, 296), main: true), display(Self.wide, 1920, 850, 1920, 1080, mm: (527, 296))])
        let draft = AlignmentDraft(a, seam: a.seams[0])!
        #expect(End.allCases.allSatisfy { draft.end($0, .first) == nil } && !draft.ticks(.first).isEmpty)
    }

    /// めちゃくちゃに動かしても、対応は一方通行で、どちらの向きにも戻れる。
    @Test func どう動かしても行き先が飛ばず元に戻れる() {
        var random = Seeded(7)
        for a in [Self.beside, Self.stacked, desk] {
            for _ in 0..<150 {
                var draft = AlignmentDraft(a, seam: a.seams[0])!
                for _ in 0..<6 {
                    let side: EdgeMap.Side = Bool.random(using: &random) ? .first : .second, delta = Int.random(in: -900...900, using: &random)
                    switch Int.random(in: 0..<3, using: &random) {
                    case 0: draft.slide(side, by: delta)
                    case 1: draft.slide(.low, on: side, by: delta)
                    default: draft.slide(.high, on: side, by: delta)
                    }
                    draft.chooseEnds()
                }
                let fit = draft.fit, e = draft.edges, to = (0...40).map { fit.secondPosition(forFirst: Double(e.firstLength) * Double($0) / 40) }
                #expect(zip(to, to.dropFirst()).allSatisfy { $0 < $1 }, "\(fit)")
                for i in 0...40 {
                    let p = Double(e.firstLength) * Double(i) / 40, q = fit.secondPosition(forFirst: p)
                    guard (0...Double(e.secondLength)).contains(q) else { continue }
                    #expect(abs(fit.firstPosition(forSecond: q) - p) < 0.01, "\(fit) \(p)")
                }
                let best = fit.bestOffset(firstLength: e.firstLength, secondLength: e.secondLength), c = e.contact(offset: Double(best))
                #expect(c.end - c.start >= Double(min(e.firstLength, e.secondLength) / 10) - 1)
            }
        }
    }

    /// 強く曲がった対応でも、カーソルは行って戻れ、どこかで止まったままにならない。
    @Test func カーソルは行って戻れる() throws {
        for ends in [[], [End.low], [.low, .high]] {
            for (seat, name) in [(Self.besideSeat(500, depth: 250, lean: 30, drop: 130), "左右"), (Self.stackedSeat(500, depth: 250, turn: 30), "上下")] {
                let seam = seat.arrangement.seams[0], fit = seat.align(AlignmentDraft(seat.arrangement, seam: seam)!, ends: ends).fit
                let a = try MovePlanner.plan(seat.arrangement, seam: seam, fit: fit).after, crossing = Crossing(a, fits: [seam: fit])
                let first = a[seam.first]!, second = a[seam.second]!, sideways = seam.direction == .sideBySide
                let shared = try #require(seat.shared(seam))
                for i in 1..<20 {
                    let x = shared.lowerBound + (shared.upperBound - shared.lowerBound) * Double(i) / 20, along = Double(first.frame.start(seam.direction)) + (x / fit.firstScale).rounded()
                    // 1か所だけのときは、端の方に、向かいに画面が無いとみなす所がある。
                    guard (5...Double(second.frame.length(seam.direction)) - 5).contains(fit.secondPosition(forFirst: x / fit.firstScale)) else { continue }
                    var mac = PretendMac(a, crossing: crossing, at: sideways ? CursorPoint(x: Double(first.frame.maxX) - 3, y: along) : CursorPoint(x: along, y: Double(first.frame.maxY) - 3))
                    for _ in 0..<4 { if sideways { mac.move(6, 0) } else { mac.move(0, 6) } }
                    #expect(second.frame.contains(mac.cursor), "\(name) \(i) \(mac.cursor)")
                    let here = (sideways ? mac.cursor.y : mac.cursor.x) - Double(second.frame.start(seam.direction))
                    #expect(abs(here - fit.secondPosition(forFirst: along - Double(first.frame.start(seam.direction)))) < 3.1, "\(name) \(i)")
                    for _ in 0..<8 { if sideways { mac.move(-6, 0) } else { mac.move(0, -6) } }
                    #expect(first.frame.contains(mac.cursor), "\(name) \(i) 戻れない")
                    #expect(abs((sideways ? mac.cursor.y : mac.cursor.x) - along) < 5, "\(name) \(i) \(mac.cursor) \(along)")
                }
            }
        }
    }

    // MARK: 図

    @Test func 図は座った所から見た大きさで描く() throws {
        let seat = Self.besideSeat(600, depth: 150, drop: 130), seam = seat.arrangement.seams[0]
        let one = seat.align(AlignmentDraft(seat.arrangement, seam: seam)!), two = seat.align(one, ends: [.high])
        let before = DeskLayout.rects(seat.arrangement, fits: [seam: one.fit], gap: 20), after = DeskLayout.rects(seat.arrangement, fits: [seam: two.fit], gap: 20)
        #expect(before[Self.wide]!.height == 339 && before[Self.note] == after[Self.note])
        // 奥の画面が 600/750 に見える。
        #expect(abs(after[Self.wide]!.height / 339 - 0.8) < 0.01 && abs(after[Self.wide]!.width / 602 - 0.8) < 0.01)
        // 合わせた線の高さは、図の中でも同じ。
        let l = two.line, r = after[Self.wide]!
        #expect(abs(Double(l.first) * two.edges.firstScale - (r.y + Double(l.second) / 1440 * r.height)) < 0.5)
        // 主画面が反対側でも同じ。
        var other = seat.arrangement
        for i in other.displays.indices { other.displays[i].isMain.toggle() }
        let flipped = DeskLayout.rects(other, fits: [seam: two.fit], gap: 20), n = flipped[Self.note]!
        #expect(abs(n.height / 196 - 1.25) < 0.01 && flipped[Self.wide]!.height == 339)
        #expect(abs((n.y + Double(l.first) / 982 * n.height) - Double(l.second) * two.edges.secondScale) < 0.5)
    }

    /// 見た目の大きさで描いた図でも、並べ替えは前と同じようにできる。
    @Test func 端も合わせた後で並べ替えられる() throws {
        let seat = Self.besideSeat(600, depth: 150), seam = seat.arrangement.seams[0], fit = seat.align(AlignmentDraft(seat.arrangement, seam: seam)!, ends: [.high]).fit
        for id in [Self.note, Self.wide] {
            let r = try #require(Rearranger(seat.arrangement, moving: id, fits: [seam: fit], gap: 20)), home = r.desk[id]!, next = r.desk[id == Self.note ? Self.wide : Self.note]!
            #expect(r.option(at: home).arrangement == seat.arrangement)
            for (dx, dy) in [(0.0, -next.height - home.height), (0, next.height + home.height), (id == Self.note ? next.maxX : -next.width - home.width, 0)] {
                var to = home
                to.x = dx == 0 ? next.midX - home.width / 2 : next.x + dx
                to.y = next.midY - home.height / 2 + dy
                let a = r.option(at: to).arrangement
                #expect(a.isConnected && !a.hasOverlap && a.origins != seat.arrangement.origins)
            }
        }
    }
}

/// 毎回同じ並びになる乱数。
private struct Seeded: RandomNumberGenerator {
    var state: UInt64
    init(_ seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return state ^ (state >> 29)
    }
}
