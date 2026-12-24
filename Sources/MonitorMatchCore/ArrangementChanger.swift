/// 後から戻すために覚えておく配置。画面の組と解像度が同じときだけ使える。
public struct ArrangementRecord: Codable, Equatable, Sendable {
    public struct Item: Codable, Equatable, Sendable {
        public var id: DisplayID
        public var frame: GridRect
    }
    public var items: [Item]

    public init(_ arrangement: Arrangement) {
        items = arrangement.displays.map { Item(id: $0.id, frame: $0.frame) }.sorted { $0.id < $1.id }
    }

    public var origins: [DisplayID: GridPoint] {
        Dictionary(items.map { ($0.id, $0.frame.origin) }, uniquingKeysWith: { a, _ in a })
    }

    /// 同じ画面が、同じ解像度でつながっているか。
    public func fits(_ arrangement: Arrangement) -> Bool {
        let now = ArrangementRecord(arrangement).items
        return now.count == items.count && zip(now, items).allSatisfy {
            $0.id == $1.id && $0.frame.width == $1.frame.width && $0.frame.height == $1.frame.height
        }
    }
}

/// つないである画面の読み取り。
public enum DisplayReading: Equatable, Sendable {
    case ready(Arrangement)
    case blocked(BlockReason)

    public var arrangement: Arrangement? {
        if case .ready(let a) = self { return a }
        return nil
    }
}

public enum BlockReason: Equatable, Sendable {
    case noDisplay
    case onlyOne
    case mirrored
}

/// 配置の読み書き。実機と偽物を差し替えられるように分けてある。
public protocol DisplayPort: AnyObject {
    func read() -> DisplayReading
    /// 画面が申告した実寸。使えない値なら nil。手で入れた値は含めない。
    func reportedSize(of id: DisplayID) -> SizeMM?
    /// 位置だけを書く。解像度は変えない。
    func write(_ origins: [DisplayID: GridPoint]) throws
}

public protocol RecordStore: AnyObject {
    /// 「元に戻す」で戻る先。配置を書く前に入れるので、途中でアプリが落ちても次に開いたときに戻せる。
    var previous: ArrangementRecord? { get set }
}

/// 配置を書く、元に戻す。
///
/// 線を動かし直したときや境目が2つ以上あるときは、続けて何度か書く。何度書いても、`restorePrevious` で始める前の配置へ1回で戻る。
public final class ArrangementChanger {
    public enum Failure: Error, Equatable, Sendable {
        /// 測ったときと画面の組・位置・解像度が違う。
        case changedMeanwhile
        /// 重なりや離れがある。
        case invalidArrangement
        case writeFailed
        /// 戻る先が無い、または画面の組か解像度が違う。
        case cannotRestore
    }

    private let port: DisplayPort
    private let store: RecordStore
    /// 合わせ始めてから、配置を書いたか。
    public private(set) var hasWritten = false

    public init(port: DisplayPort, store: RecordStore) {
        self.port = port
        self.store = store
    }

    /// 新しく合わせ始める。
    public func begin() { hasWritten = false }

    public var canRestorePrevious: Bool {
        guard let now = port.read().arrangement, let previous = store.previous else { return false }
        return previous.fits(now) && previous != ArrangementRecord(now)
    }

    /// 位置が変わらないときは何も書かない。
    public func apply(from base: Arrangement, to next: Arrangement) throws {
        guard let current = port.read().arrangement, Self.sameFrames(current, base) else { throw Failure.changedMeanwhile }
        guard ArrangementRecord(next).fits(current), !next.hasOverlap,
              next.isConnected || !current.isConnected,
              let main = next.main, main.frame.x == 0, main.frame.y == 0 else { throw Failure.invalidArrangement }
        guard next.origins != current.origins else { return }

        let kept = store.previous
        if !hasWritten { store.previous = ArrangementRecord(current) }
        do {
            try port.write(next.origins)
        } catch {
            store.previous = kept
            throw Failure.writeFailed
        }
        hasWritten = true
    }

    /// 合わせ始める前の配置に戻す。
    public func restorePrevious() throws {
        guard let previous = store.previous, let now = port.read().arrangement, previous.fits(now) else { throw Failure.cannotRestore }
        do { try port.write(previous.origins) } catch { throw Failure.writeFailed }
        store.previous = nil
        hasWritten = false
    }

    public static func sameFrames(_ a: Arrangement, _ b: Arrangement) -> Bool {
        ArrangementRecord(a) == ArrangementRecord(b)
    }
}
