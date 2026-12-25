/// 画面を見分ける名札。つなぎ直しても変わらない文字列（実機では画面の UUID）を入れる。
public struct DisplayID: Hashable, Comparable, Codable, Sendable, CustomStringConvertible {
    public let key: String
    public init(_ key: String) { self.key = key }
    public static func < (a: DisplayID, b: DisplayID) -> Bool { a.key < b.key }
    public var description: String { key }
}

/// Mac の配置の座標。単位はポイント、左上が原点で、y は下へ増える。
public struct GridPoint: Hashable, Codable, Sendable {
    public var x: Int
    public var y: Int
    public init(x: Int, y: Int) { self.x = x; self.y = y }
}

public struct GridRect: Hashable, Codable, Sendable {
    public var x: Int
    public var y: Int
    public var width: Int
    public var height: Int

    public init(x: Int, y: Int, width: Int, height: Int) {
        self.x = x; self.y = y; self.width = width; self.height = height
    }

    public var maxX: Int { x + width }
    public var maxY: Int { y + height }
    public var origin: GridPoint { GridPoint(x: x, y: y) }

    public func overlaps(_ other: GridRect) -> Bool {
        x < other.maxX && other.x < maxX && y < other.maxY && other.y < maxY
    }

    public func moved(dx: Int, dy: Int) -> GridRect {
        GridRect(x: x + dx, y: y + dy, width: width, height: height)
    }

    /// 境目に沿った向きの始まり（左右の並びなら上の端、上下の並びなら左の端）。
    public func start(_ direction: SeamDirection) -> Int { direction == .sideBySide ? y : x }
    public func length(_ direction: SeamDirection) -> Int { direction == .sideBySide ? height : width }
}

/// 実寸。単位は mm。
public struct SizeMM: Hashable, Codable, Sendable {
    public var width: Double
    public var height: Double
    public init(width: Double, height: Double) { self.width = width; self.height = height }

    public func length(_ direction: SeamDirection) -> Double { direction == .sideBySide ? height : width }
    public var diagonalInches: Double { (width * width + height * height).squareRoot() / 25.4 }
}

/// 2台の並び方。
public enum SeamDirection: String, Hashable, Codable, Sendable {
    /// 左右の並び。境目は縦、合わせる線は水平。
    case sideBySide
    /// 上下の並び。境目は横、合わせる線は垂直。
    case stacked
}

public struct Display: Equatable, Sendable {
    public var id: DisplayID
    public var name: String
    public var frame: GridRect
    /// 実寸。分からない、または明らかにおかしいときは nil。
    public var size: SizeMM?
    public var isMain: Bool
    /// MacBook の画面か。
    public var isLaptop: Bool
    /// 上の辺のうち、カメラの切り欠きがある範囲（左の端からのポイント）。無ければ nil。
    public var notch: ClosedRange<Int>?

    public init(id: DisplayID, name: String, frame: GridRect, size: SizeMM?, isMain: Bool = false, isLaptop: Bool = false, notch: ClosedRange<Int>? = nil) {
        self.id = id; self.name = name; self.frame = frame; self.size = size; self.isMain = isMain
        self.isLaptop = isLaptop; self.notch = notch
    }

    /// 境目に沿った向きの、1ポイントの長さ（mm）。
    public func scale(_ direction: SeamDirection) -> Double? {
        guard let size, frame.length(direction) > 0 else { return nil }
        return size.length(direction) / Double(frame.length(direction))
    }
}
