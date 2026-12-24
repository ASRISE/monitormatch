import Foundation
import Testing
@testable import MonitorMatchCore

@Suite struct ArrangementChangerTests {
    let port = FakePort(desk)
    let store = MemoryStore()

    func moved(_ y: Int) -> Arrangement {
        var a = desk
        a.displays[1].frame.y = y
        return a
    }

    @Test func 書いたあと元に戻せる() throws {
        let c = ArrangementChanger(port: port, store: store)
        #expect(!c.canRestorePrevious)
        try c.apply(from: desk, to: moved(-160))
        #expect(port.writes.count == 1)
        #expect(store.previous == ArrangementRecord(desk))
        #expect(c.hasWritten && c.canRestorePrevious)
        try c.restorePrevious()
        #expect(port.read().arrangement == desk)
        #expect(!c.hasWritten && !c.canRestorePrevious && store.previous == nil)
    }

    @Test func 続けて書いた分はまとめて1回で戻る() throws {
        let c = ArrangementChanger(port: port, store: store)
        store.previous = ArrangementRecord(moved(0))
        c.begin()
        try c.apply(from: desk, to: moved(-160))
        try c.apply(from: moved(-160), to: moved(-200))
        try c.apply(from: moved(-200), to: moved(-90))
        #expect(port.writes.count == 3)
        #expect(store.previous == ArrangementRecord(desk), "戻る先は、始める前の配置")
        try c.restorePrevious()
        #expect(port.read().arrangement == desk && !c.canRestorePrevious)
    }

    @Test func 合わせ始め直すと戻る先も新しくなる() throws {
        let c = ArrangementChanger(port: port, store: store)
        try c.apply(from: desk, to: moved(-160))
        c.begin()
        try c.apply(from: moved(-160), to: moved(-200))
        try c.restorePrevious()
        #expect(port.read().arrangement == moved(-160))
    }

    @Test func 途中で落ちても次に開いたときに元に戻せる() throws {
        // 書き込みの最中に落ちたときのために、戻る先は書く前に入れておく。
        final class Watching: RecordStore {
            let port: FakePort
            var savedBeforeWrite = false
            var previous: ArrangementRecord? { didSet { savedBeforeWrite = port.writes.isEmpty } }
            init(_ port: FakePort) { self.port = port }
        }
        let watching = Watching(port)
        try ArrangementChanger(port: port, store: watching).apply(from: desk, to: moved(-160))
        #expect(watching.savedBeforeWrite)

        let next = ArrangementChanger(port: port, store: watching)
        #expect(next.canRestorePrevious)
        try next.restorePrevious()
        #expect(port.read().arrangement == desk)
    }

    @Test func 位置が変わらなければ書かない() throws {
        store.previous = ArrangementRecord(moved(0))
        let c = ArrangementChanger(port: port, store: store)
        try c.apply(from: desk, to: desk)
        #expect(port.writes.isEmpty && !c.hasWritten)
        #expect(store.previous == ArrangementRecord(moved(0)))
    }

    @Test func 測ったあとに変わっていたら書かない() {
        port.reading = .ready(moved(0))
        let c = ArrangementChanger(port: port, store: store)
        #expect(throws: ArrangementChanger.Failure.changedMeanwhile) { try c.apply(from: desk, to: moved(-160)) }
        port.reading = .blocked(.onlyOne)
        #expect(throws: ArrangementChanger.Failure.changedMeanwhile) { try c.apply(from: desk, to: moved(-160)) }
        #expect(port.writes.isEmpty && store.previous == nil)
    }

    @Test func 重なる配置や離れた配置は書かない() {
        for x in [-1000, -3000] {
            var bad = desk
            bad.displays[1].frame.x = x
            let c = ArrangementChanger(port: port, store: store)
            #expect(throws: ArrangementChanger.Failure.invalidArrangement) { try c.apply(from: desk, to: bad) }
        }
        #expect(port.writes.isEmpty && store.previous == nil)
    }

    @Test func 書き込みに失敗したら戻る先も変えない() {
        store.previous = ArrangementRecord(moved(0))
        port.failNextWrite = true
        let c = ArrangementChanger(port: port, store: store)
        #expect(throws: ArrangementChanger.Failure.writeFailed) { try c.apply(from: desk, to: moved(-160)) }
        #expect(!c.hasWritten && store.previous == ArrangementRecord(moved(0)))
    }

    @Test func 元に戻せなかったらもう一度試せる() throws {
        let c = ArrangementChanger(port: port, store: store)
        try c.apply(from: desk, to: moved(-160))
        port.failNextWrite = true
        #expect(throws: ArrangementChanger.Failure.writeFailed) { try c.restorePrevious() }
        #expect(c.hasWritten && c.canRestorePrevious)
        try c.restorePrevious()
        #expect(port.read().arrangement == desk)
    }

    @Test func 画面の組や解像度が違えば元に戻さない() throws {
        let c = ArrangementChanger(port: port, store: store)
        try c.apply(from: desk, to: moved(-160))
        var other = moved(-160)
        other.displays[0].frame.width = 1600
        other.displays[0].frame.height = 900
        for reading in [DisplayReading.ready(other), .blocked(.mirrored)] {
            port.reading = reading
            #expect(!c.canRestorePrevious)
            #expect(throws: ArrangementChanger.Failure.cannotRestore) { try c.restorePrevious() }
        }
        #expect(port.writes.count == 1)
    }

    @Test func 覚えた配置は保存して読み直せる() throws {
        let record = ArrangementRecord(desk)
        #expect(try JSONDecoder().decode(ArrangementRecord.self, from: JSONEncoder().encode(record)) == record)
    }
}
