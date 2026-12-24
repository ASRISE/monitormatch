import Testing
@testable import MonitorMatchCore

private final class Watch {
    private var tracker: ArrivalTracker
    init(_ reading: DisplayReading) { tracker = ArrivalTracker(reading) }
    func settled(_ reading: DisplayReading, at time: Double) -> Bool { tracker.settled(reading, at: time) }
    func slept() { tracker.slept() }
    func woke(at time: Double) { tracker.woke(at: time) }
}

/// 画面が新しくつながったときだけを見分ける。
@Suite struct ArrivalTrackerTests {
    private func desk(_ ids: [String], width: Int = 1920, step: Int = 1920) -> DisplayReading {
        guard ids.count > 1 else { return .blocked(.onlyOne) }
        return .ready(Arrangement(ids.enumerated().map { i, id in
            Display(id: DisplayID(id), name: id, frame: GridRect(x: i * step, y: 0, width: width, height: 1080), size: nil, isMain: i == 0)
        }))
    }

    @Test func つながったら1回だけ知らせる() {
        let t = Watch(desk(["a"]))
        #expect(t.settled(desk(["a", "b"]), at: 0))
        #expect(!t.settled(desk(["a", "b"]), at: 1))
        #expect(t.settled(desk(["a", "b", "c"]), at: 2))
    }

    @Test func 抜いただけと解像度や並びの変更では知らせない() {
        let t = Watch(desk(["a", "b", "c"]))
        #expect(!t.settled(desk(["a", "b", "c"], width: 1280, step: 1280), at: 0))
        #expect(!t.settled(desk(["c", "a", "b"]), at: 1), "並べ替え")
        #expect(!t.settled(desk(["a", "b"]), at: 2), "抜いた")
        #expect(t.settled(desk(["a", "b", "c"]), at: 3), "つなぎ直した")
    }

    @Test func スリープから同じ組に戻っただけなら知らせない() {
        let t = Watch(desk(["a", "b", "c"]))
        t.slept()
        #expect(!t.settled(desk(["a"]), at: 10), "眠っている間に消えた")
        t.woke(at: 1000)
        // 1台ずつ、間を空けて戻ってくる。
        #expect(!t.settled(desk(["a"]), at: 1002))
        #expect(!t.settled(desk(["a", "b"]), at: 1010))
        #expect(!t.settled(desk(["a", "b", "c"]), at: 1030))
    }

    @Test func スリープ中に別の画面につなぎ替えたら知らせる() {
        let t = Watch(desk(["a", "b"]))
        t.slept()
        t.woke(at: 1000)
        #expect(t.settled(desk(["a", "projector"]), at: 1003))
        // 戻らなかった画面は、しばらくしたら抜いたとみなす。
        #expect(!t.settled(desk(["a", "projector"]), at: 1000 + ArrivalTracker.returning + 1))
        #expect(t.settled(desk(["a", "b"]), at: 2000))
    }

    @Test func ミラーリングの入り切りでは知らせない() {
        let t = Watch(desk(["a", "b"]))
        #expect(!t.settled(.blocked(.mirrored), at: 0))
        #expect(!t.settled(desk(["a", "b"]), at: 1))
    }
}
