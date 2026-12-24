/// 画面が新しくつながったことを見分ける。
/// つないだ直後は知らせが何度も来るので、落ち着いてから `settled` を1回呼ぶ。
public struct ArrivalTracker: Sendable {
    /// スリープから戻った後、画面がそろうのを待つ長さ（秒）。
    public static let returning = 60.0

    /// もうつながっていると知っている画面。
    private var seen: Set<DisplayID>
    private var isAsleep = false
    private var returnsUntil: Double?

    public init(_ reading: DisplayReading) { seen = Self.ids(reading) ?? [] }

    /// 新しい画面があれば true。解像度や位置だけの変更、画面を抜いただけなら false。
    public mutating func settled(_ reading: DisplayReading, at time: Double) -> Bool {
        guard !isAsleep, let now = Self.ids(reading) else { return false }
        let isNew = !now.isSubset(of: seen)
        if let until = returnsUntil, time < until {
            // 1台ずつ戻ってくるので、まだ戻っていない画面も、つながっていたことにしておく。
            seen.formUnion(now)
        } else {
            returnsUntil = nil
            seen = now
        }
        return isNew
    }

    /// Mac か画面が眠った。眠っている間に消えた画面は、抜いたとみなさない。
    public mutating func slept() { isAsleep = true }
    public mutating func woke(at time: Double) {
        isAsleep = false
        returnsUntil = time + Self.returning
    }

    /// 1台だけのときは空。ミラーリング中と、画面が見つからないときは、数え直さない。
    private static func ids(_ reading: DisplayReading) -> Set<DisplayID>? {
        switch reading {
        case .ready(let a): return Set(a.displays.map(\.id))
        case .blocked(.onlyOne): return []
        case .blocked: return nil
        }
    }
}
