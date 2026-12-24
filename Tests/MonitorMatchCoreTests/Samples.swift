import Foundation
@testable import MonitorMatchCore

let smallID = DisplayID("small"), bigID = DisplayID("big"), third = DisplayID("third"), fourth = DisplayID("fourth")

func display(_ id: DisplayID, _ x: Int, _ y: Int, _ w: Int, _ h: Int, mm: (Double, Double)?, main: Bool = false) -> Display {
    Display(id: id, name: id.key, frame: GridRect(x: x, y: y, width: w, height: h),
            size: mm.map { SizeMM(width: $0.0, height: $0.1) }, isMain: main)
}

/// 大きさの違う2台の例。主画面が右、左に大きい画面。
let desk = Arrangement([
    display(smallID, 0, 0, 1920, 1080, mm: (410, 231), main: true),
    display(bigID, -2560, -104, 2560, 1440, mm: (602, 339)),
])
let deskSeam = Seam(first: bigID, second: smallID, direction: .sideBySide)

/// 書き込みを記録するだけの偽物。
final class FakePort: DisplayPort {
    var reading: DisplayReading
    var writes: [[DisplayID: GridPoint]] = []
    var failNextWrite = false
    struct Failure: Error {}

    init(_ arrangement: Arrangement) { reading = .ready(arrangement) }
    func read() -> DisplayReading { reading }
    func reportedSize(of id: DisplayID) -> SizeMM? { reading.arrangement?[id]?.size }
    func write(_ origins: [DisplayID: GridPoint]) throws {
        if failNextWrite { failNextWrite = false; throw Failure() }
        writes.append(origins)
        guard var a = reading.arrangement else { return }
        for i in a.displays.indices {
            if let p = origins[a.displays[i].id] {
                a.displays[i].frame.x = p.x
                a.displays[i].frame.y = p.y
            }
        }
        reading = .ready(a)
    }
}

final class MemoryStore: RecordStore {
    var previous: ArrangementRecord?
}
