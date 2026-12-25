import MonitorMatchCore

/// `--snapshot` とテストで使う、架空の画面の組。
public enum Sample: String, CaseIterable, Sendable {
    /// 大きさの違う2台（左右）。
    case two
    /// ノートの上に1台（上下）。
    case stacked
    /// 3台。左右と上下の混ざった並び。
    case three
    /// 3台を横に。右端は小さいタブレット。
    case row
    /// 4台を田の字に。
    case four
    /// 大きい画面の右に、小さい2台を縦に。
    case side
    /// 5台。上に3台、下に2台。縦向きが混ざる。
    case five
    /// 片方の実寸が読めない。
    case unknown
    /// MacBook の右に1台。MacBook の方が低い。
    case beside
    /// MacBook の斜め上に1台。横に半分ほどずれている。
    case shifted
    /// 2台の下に MacBook。
    case under
    /// 同じ大きさの2台が斜め。辺が少しだけ接している。
    case diagonal
    /// 同じ大きさの2台が斜め。角だけが触れている。
    case corner

    static let left = DisplayID("sample-left"), right = DisplayID("sample-right"), below = DisplayID("sample-below"), other = DisplayID("sample-other"), fifth = DisplayID("sample-fifth")

    var arrangement: Arrangement {
        let big = Display(id: Self.left, name: "Desk 27", frame: GridRect(x: -2560, y: -104, width: 2560, height: 1440), size: SizeMM(width: 602, height: 339))
        let small = Display(id: Self.right, name: "Mobile 18", frame: GridRect(x: 0, y: 0, width: 1920, height: 1080), size: SizeMM(width: 410, height: 231), isMain: true)
        let note = SizeMM(width: 302, height: 196)
        func laptop(_ x: Int, _ y: Int, id: DisplayID = Self.below, isMain: Bool = false) -> Display {
            Display(id: id, name: "内蔵Retinaディスプレイ", frame: GridRect(x: x, y: y, width: 1512, height: 982), size: note, isMain: isMain, isLaptop: true, notch: 664...848)
        }
        func office(_ id: DisplayID, _ x: Int, _ y: Int, isMain: Bool = false) -> Display {
            Display(id: id, name: "Office 24", frame: GridRect(x: x, y: y, width: 1920, height: 1080), size: SizeMM(width: 527, height: 296), isMain: isMain)
        }
        switch self {
        case .two:
            return Arrangement([small, big])
        case .stacked:
            return Arrangement([
                laptop(0, 0, isMain: true),
                Display(id: Self.left, name: "Desk 27", frame: GridRect(x: -524, y: -1440, width: 2560, height: 1440), size: SizeMM(width: 602, height: 339)),
            ])
        case .three:
            return Arrangement([small, big, laptop(200, 1080)])
        case .row:
            return Arrangement([small, big, Display(id: Self.below, name: "Tablet 11", frame: GridRect(x: 1920, y: 180, width: 1103, height: 802), size: SizeMM(width: 221, height: 160))])
        case .four:
            let size = SizeMM(width: 527, height: 296)
            return Arrangement([(Self.left, 0, 0), (Self.right, 1920, 0), (Self.below, 0, 1080), (Self.other, 1920, 1080)].map { id, x, y in
                Display(id: id, name: "Office 24", frame: GridRect(x: x, y: y, width: 1920, height: 1080), size: size, isMain: x == 0 && y == 0)
            })
        case .side:
            return Arrangement([
                Display(id: Self.left, name: "Wide 34", frame: GridRect(x: 0, y: 0, width: 3440, height: 1440), size: SizeMM(width: 797, height: 334), isMain: true),
                Display(id: Self.right, name: "Mobile 14", frame: GridRect(x: 3440, y: -180, width: 1512, height: 982), size: note),
                laptop(3440, 802),
            ])
        case .five:
            let mid = SizeMM(width: 527, height: 296)
            return Arrangement([
                Display(id: Self.below, name: "Desk 27", frame: GridRect(x: 0, y: 0, width: 2560, height: 1440), size: big.size, isMain: true),
                Display(id: Self.left, name: "Office 24", frame: GridRect(x: -700, y: -1080, width: 1920, height: 1080), size: mid),
                Display(id: Self.right, name: "Office 24", frame: GridRect(x: 1220, y: -1080, width: 1920, height: 1080), size: mid),
                Display(id: Self.other, name: "Tall 24", frame: GridRect(x: 3140, y: -1500, width: 1080, height: 1920), size: SizeMM(width: 296, height: 527)),
                laptop(2560, 458, id: Self.fifth),
            ])
        case .beside:
            return Arrangement([laptop(0, 0, isMain: true), Display(id: Self.right, name: "Desk 27", frame: GridRect(x: 1512, y: -700, width: 2560, height: 1440), size: big.size)])
        case .shifted:
            return Arrangement([laptop(0, 0, isMain: true), Display(id: Self.right, name: "Desk 27", frame: GridRect(x: 756, y: -1440, width: 2560, height: 1440), size: big.size)])
        case .under:
            return Arrangement([laptop(0, 0, isMain: true), office(Self.left, -1164, -1080), office(Self.right, 756, -1080)])
        case .diagonal:
            return Arrangement([office(Self.left, 0, 0, isMain: true), office(Self.right, 1920, 900)])
        case .corner:
            return Arrangement([office(Self.left, 0, 0, isMain: true), office(Self.right, 1920, 1080)])
        case .unknown:
            var b = big
            b.size = nil
            return Arrangement([small, b])
        }
    }

    public func port() -> DemoDisplays { DemoDisplays(.ready(arrangement)) }
}
