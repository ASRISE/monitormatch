import Foundation
import Testing
@testable import MonitorMatchApp
@testable import MonitorMatchCore

/// 時間の流れる作り物の Mac を、本物のカーソルの代わりにつなぐ。
@MainActor
final class TimedPointer: PointerPort {
    private var mac: TimedMac
    private var handler: ((PointerMove) -> Void)?
    private(set) var handCount = 0
    private(set) var moves = 0
    let isHidden = false

    init(_ arrangement: Arrangement, _ habits: TimedMac.Habits, at start: CursorPoint) { mac = TimedMac(arrangement, habits, at: start) }

    var location: CursorPoint? { mac.cursor }
    var time: Double { mac.time }
    func start(_ handler: @escaping (PointerMove) -> Void) { self.handler = handler }
    func stop() { handler = nil }
    func move(to point: CursorPoint) -> Double? {
        moves += 1
        mac.move(to: point)
        return mac.time
    }
    func hand(_ dx: Double, _ dy: Double) {
        handCount += 1
        mac.hand(dx, dy)
        while let move = mac.next() { handler?(move) }
    }
}

@MainActor
@Suite struct RecordTests {
    let desk = CrossingTrace.desk

    private func withFolder(_ body: (URL) throws -> Void) throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("monitormatch-test-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try body(folder)
    }

    /// 本物の補正と記録に、左へ右へと4回越える動きを流して、記録から数える。
    private func record(_ habits: TimedMac.Habits) throws -> CrossingLogReport {
        var report: CrossingLogReport?
        try withFolder { folder in
            let pointer = TimedPointer(desk.arrangement, habits, at: CursorPoint(x: 150, y: 400))
            let recorder = CrossingRecorder(folder: folder), corrector = Corrector(pointer: pointer, recorder: recorder)
            corrector.run(desk.crossing)
            for way in [-1.0, 1, -1, 1] { for _ in 0..<75 { pointer.hand(way * 6, 0) } } // 0.6秒ずつ、1秒に 750 ポイント
            corrector.run(nil)
            recorder.finish()
            let text = try #require(CrossingRecorder.read(folder: folder))
            #expect(text.hasPrefix("# start"))
            report = CrossingLogReport(text)
            #expect(report?.warps.count == pointer.moves && pointer.moves > 0)
        }
        return try #require(report)
    }

    @Test(arguments: [0.007, 0.010], [0.008, 0.001])
    func 止まらないMacでは引き戻しも停止も数えない(lag: Double, sample: Double) throws {
        let r = try record(.init(sample: sample, report: sample, lag: lag))
        #expect(r.pulled.isEmpty && r.stopped.isEmpty)
        #expect(r.lags.allSatisfy { abs($0 - lag) < 0.0085 })
    }

    @Test(arguments: [false, true])
    func 移した後に止まるMacでは記録の命令が見つける(reportsWhileFrozen: Bool) throws {
        let r = try record(.init(lag: 0.007, freeze: 0.25, reportsWhileFrozen: reportsWhileFrozen))
        #expect(r.stopped.count == r.warps.count)
        #expect(r.stopped.allSatisfy { abs($0.stopped! - 0.25) < 0.02 && $0.handDuringStop > 20 })
        #expect(CrossingRecorder.summary(r).contains("100ミリ秒以上が \(r.warps.count)回"))
    }

    /// 速く斜めに何度も越えても、「移せていない」と取り違えて補正を止めない。
    @Test(arguments: [0.0, 0.007])
    func 斜めに続けて越えても補正が止まらない(lag: Double) {
        let pointer = TimedPointer(desk.arrangement, .init(lag: lag, mixesWarp: true), at: CursorPoint(x: 300, y: 700))
        let corrector = Corrector(pointer: pointer)
        var failures = 0
        corrector.onFailure = { failures += 1 }
        corrector.run(desk.crossing)
        for i in 0..<8 { for _ in 0..<30 { pointer.hand(i % 2 == 0 ? -20 : 20, i % 2 == 0 ? -20 : 20) } }
        #expect(failures == 0 && corrector.crossing != nil && pointer.moves == 8, "\(pointer.moves)")
    }

    @Test func 記録は上限を超えない() throws {
        try withFolder { folder in
            let recorder = CrossingRecorder(folder: folder, limit: 5_000)
            for i in 0..<500 {
                recorder.add(CrossingLogLine(kind: .warp, time: Double(i), seen: Double(i), location: CursorPoint(x: 1, y: 2), moved: CursorPoint(x: 1, y: 0),
                                             now: CursorPoint(x: 1, y: 2), hand: i), distance: 0)
            }
            recorder.finish()
            let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.fileSizeKey])
            #expect(files.count == 2)
            for f in files { #expect(try f.resourceValues(forKeys: [.fileSizeKey]).fileSize! <= 5_000) }
            #expect(CrossingRecorder.read(folder: folder)!.contains("499.0000"), "新しい方を残す")
        }
    }

    @Test func ふだんの版では記録しない() { #expect(!CrossingRecorder.isEnabledInThisBuild) }
}
