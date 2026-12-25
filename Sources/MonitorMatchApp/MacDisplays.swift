import AppKit
import ColorSync
import IOKit
import MonitorMatchCore

/// 画面の実寸を、手で入れた値で上書きするためのもの。
public protocol SizeOverrides: AnyObject {
    func inches(for id: DisplayID) -> Double?
}

/// 実機の読み書き。読むのにも書くのにも、Mac の許可は要らない。
public final class MacDisplays: DisplayPort {
    struct WriteError: Error { let code: CGError }

    private weak var overrides: SizeOverrides?
    public init(overrides: SizeOverrides) { self.overrides = overrides }

    // MARK: 読む

    public func read() -> DisplayReading {
        let online = Self.onlineDisplays()
        if online.isEmpty { return .blocked(.noDisplay) }
        if online.contains(where: { CGDisplayIsInMirrorSet($0.number) != 0 }) { return .blocked(.mirrored) }
        if online.count == 1 { return .blocked(.onlyOne) }

        let names = Self.screenNames(), notches = Self.notches()
        return .ready(Arrangement(online.map { item in
            let b = CGDisplayBounds(item.number)
            let frame = GridRect(x: Int(b.minX), y: Int(b.minY), width: Int(b.width), height: Int(b.height))
            let size = overrides?.inches(for: item.id).flatMap {
                PhysicalSize.fromInches($0, width: frame.width, height: frame.height)
            } ?? Self.reportedSize(item.number)
            let isBuiltIn = CGDisplayIsBuiltin(item.number) != 0
            return Display(id: item.id, name: names[item.number] ?? "", frame: frame, size: size, isMain: CGDisplayIsMain(item.number) != 0,
                           isLaptop: isBuiltIn && Self.hasLid, notch: isBuiltIn ? notches[item.number].flatMap { $0.upperBound <= frame.width ? $0 : nil } : nil)
        }))
    }

    public func reportedSize(of id: DisplayID) -> SizeMM? {
        Self.number(of: id).flatMap(Self.reportedSize)
    }

    private static func reportedSize(_ number: CGDirectDisplayID) -> SizeMM? {
        let mm = CGDisplayScreenSize(number), b = CGDisplayBounds(number)
        return PhysicalSize.usable(reported: SizeMM(width: mm.width, height: mm.height), width: Int(b.width), height: Int(b.height))
    }

    // MARK: 書く

    /// 位置だけを書く。解像度・主画面の設定・ミラーリングには触らない。
    public func write(_ origins: [DisplayID: GridPoint]) throws {
        let numbers = Dictionary(uniqueKeysWithValues: Self.onlineDisplays().map { ($0.id, $0.number) })
        var config: CGDisplayConfigRef?
        var result = CGBeginDisplayConfiguration(&config)
        guard result == .success, let config else { throw WriteError(code: result) }
        for (id, point) in origins {
            guard let number = numbers[id] else {
                CGCancelDisplayConfiguration(config)
                throw WriteError(code: .illegalArgument)
            }
            result = CGConfigureDisplayOrigin(config, number, Int32(point.x), Int32(point.y))
            guard result == .success else {
                CGCancelDisplayConfiguration(config)
                throw WriteError(code: result)
            }
        }
        result = CGCompleteDisplayConfiguration(config, .permanently)
        guard result == .success else { throw WriteError(code: result) }
    }

    // MARK: 名札と番号

    private static func onlineDisplays() -> [(id: DisplayID, number: CGDirectDisplayID)] {
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(0, nil, &count) == .success, count > 0 else { return [] }
        var list = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetOnlineDisplayList(count, &list, &count) == .success else { return [] }
        var seen: [String: Int] = [:]
        return list.prefix(Int(count)).map { number in
            var key = "display-\(CGDisplayVendorNumber(number))-\(CGDisplayModelNumber(number))-\(CGDisplaySerialNumber(number))"
            if let uuid = CGDisplayCreateUUIDFromDisplayID(number)?.takeRetainedValue(),
               let text = CFUUIDCreateString(nil, uuid) as String? {
                key = text
            }
            // 同じ名札を返す画面が2台あっても、取り違えて1台にまとめない。
            seen[key, default: 0] += 1
            return (DisplayID(seen[key]! == 1 ? key : "\(key)#\(seen[key]!)"), number)
        }
    }

    static func number(of id: DisplayID) -> CGDirectDisplayID? {
        onlineDisplays().first { $0.id == id }?.number
    }

    private static func screenNames() -> [CGDirectDisplayID: String] {
        Dictionary(NSScreen.screens.compactMap { s in s.displayNumber.map { ($0, s.localizedName) } }, uniquingKeysWith: { a, _ in a })
    }

    /// ふたのある Mac か。iMac の画面も内蔵なので、内蔵というだけでは MacBook と決められない。
    /// Mac は、ふたのある機種にだけ、ふたの開け閉めの値を持っている（IOPM.h の説明）。
    static let hasLid: Bool = {
        let root = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        guard root != 0 else { return false }
        defer { IOObjectRelease(root) }
        return IORegistryEntryCreateCFProperty(root, "AppleClamshellState" as CFString, kCFAllocatorDefault, 0) != nil
    }()

    /// カメラの切り欠き。上の辺の、左と右の使える所の間。
    private static func notches() -> [CGDirectDisplayID: ClosedRange<Int>] {
        Dictionary(NSScreen.screens.compactMap { s in
            guard let number = s.displayNumber, let left = s.auxiliaryTopLeftArea, let right = s.auxiliaryTopRightArea else { return nil }
            let from = Int(left.width), to = Int(s.frame.width - right.width)
            return from > 0 && from < to ? (number, from...to) : nil
        }, uniquingKeysWith: { a, _ in a })
    }

    /// 窓を置くための座標（左下が原点）での、いまの画面の位置。配置を書いた直後でも、新しい位置を返す。
    static func windowFrame(of id: DisplayID) -> NSRect? {
        number(of: id).map { flip(CGDisplayBounds($0)) }
    }

    static var mainWindowFrame: NSRect { flip(CGDisplayBounds(CGMainDisplayID())) }

    private static func flip(_ b: CGRect) -> NSRect {
        NSRect(x: b.minX, y: CGDisplayBounds(CGMainDisplayID()).height - b.maxY, width: b.width, height: b.height)
    }
}

extension NSScreen {
    var displayNumber: CGDirectDisplayID? {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }
}

/// 書き込みを画面に届けない偽物。`--demo` と `--check` とテストで使う。まちがっても、この Mac の配置は変わらない。
public final class DemoDisplays: DisplayPort {
    public private(set) var reading: DisplayReading
    public private(set) var writes: [[DisplayID: GridPoint]] = []

    /// いまの実機の並びを写し取る。
    convenience init(copying real: MacDisplays) {
        self.init(real.read())
    }

    public init(_ reading: DisplayReading) { self.reading = reading }

    public func read() -> DisplayReading { reading }
    public func reportedSize(of id: DisplayID) -> SizeMM? { reading.arrangement?[id]?.size }
    public func replace(_ next: DisplayReading) { reading = next }

    public func write(_ origins: [DisplayID: GridPoint]) throws {
        writes.append(origins)
        guard var a = reading.arrangement else { return }
        for i in a.displays.indices {
            guard let p = origins[a.displays[i].id] else { continue }
            a.displays[i].frame.x = p.x
            a.displays[i].frame.y = p.y
        }
        reading = .ready(a)
    }
}
