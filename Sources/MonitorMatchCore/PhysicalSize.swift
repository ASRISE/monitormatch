/// 画面が申告してきた実寸が、使える値かどうか。
public enum PhysicalSize {
    /// 使える値なら、画面の向きに合わせて返す。返ってこない・明らかにおかしいときは nil。
    public static func usable(reported: SizeMM, width: Int, height: Int) -> SizeMM? {
        guard width > 0, height > 0, reported.width.isFinite, reported.height.isFinite,
              reported.width > 0, reported.height > 0 else { return nil }
        var size = reported
        // 縦置きなのに横長の値を返す画面がある。
        if (size.width > size.height) != (width > height), width != height, size.width != size.height {
            size = SizeMM(width: size.height, height: size.width)
        }
        // 縦横の比（たとえば 16:9）を、そのまま寸法として申告する画面やプロジェクターがある。
        let long = max(size.width, size.height).rounded(), short = min(size.width, size.height).rounded()
        if [(160, 90), (160, 100), (1600, 900), (1600, 1000)].contains(where: { $0.0 == long && $0.1 == short }) {
            return nil
        }
        // 実寸が分からないとき、Mac は 72 ポイント = 1 インチとみなした値を返す。
        let fallback = 25.4 / 72
        let sx = size.width / Double(width), sy = size.height / Double(height)
        if abs(sx / fallback - 1) < 0.002, abs(sy / fallback - 1) < 0.002 { return nil }
        // 小さすぎる・大きすぎる・縦横の比が合わない。
        guard (5...120).contains(size.diagonalInches), (0.85...1.18).contains(sx / sy) else { return nil }
        return size
    }

    public static let inchRange: ClosedRange<Double> = 5...120

    /// 「何インチですか？」の答えから。画面の縦横の比は解像度と同じとみなす。
    public static func fromInches(_ inches: Double, width: Int, height: Int) -> SizeMM? {
        guard inchRange.contains(inches), width > 0, height > 0 else { return nil }
        let w = Double(width), h = Double(height)
        let scale = inches * 25.4 / (w * w + h * h).squareRoot()
        return SizeMM(width: w * scale, height: h * scale)
    }
}
