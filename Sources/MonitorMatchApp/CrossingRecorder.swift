import Foundation
import MonitorMatchCore

/// 補正した前後の動きを、この Mac の中のファイルに残す。試す版だけで使い、ふだんは作らない。
final class CrossingRecorder {
    /// 1つのファイルの上限。超えたら古い方を捨てて、2つまで残す。
    static let limit = 1_000_000

    static var folder: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/MonitorMatch", isDirectory: true)
    }
    /// 組み立てるときに `--record` を付けた版だけ true。
    static var isEnabledInThisBuild: Bool { Bundle.main.object(forInfoDictionaryKey: "MonitorMatchRecordsCrossings") as? Bool ?? false }

    private let file: URL
    private let older: URL
    private let limit: Int
    private var filter = CrossingLogFilter()
    /// 書くのは別の列で行い、カーソルを移すのを待たせない。
    private let queue = DispatchQueue(label: "jp.asrise.monitormatch.record", qos: .utility)

    init(folder: URL = CrossingRecorder.folder, limit: Int = CrossingRecorder.limit) {
        (file, older) = Self.files(in: folder)
        self.limit = limit
        write("# start \(CrossingLogLine.columns)\n")
    }

    private static func files(in folder: URL) -> (URL, URL) {
        (folder.appendingPathComponent("crossings.csv"), folder.appendingPathComponent("crossings-old.csv"))
    }

    func add(_ line: CrossingLogLine, distance: Double) {
        let lines = filter.add(line, distance: distance)
        if !lines.isEmpty { write(lines.map { $0.text + "\n" }.joined()) }
    }

    /// 書き終わるまで待つ。
    func finish() { queue.sync {} }

    private func write(_ text: String) {
        queue.async { [file, older, limit] in
            let files = FileManager.default
            try? files.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            if let size = try? files.attributesOfItem(atPath: file.path)[.size] as? Int, size + text.utf8.count > limit {
                try? files.removeItem(at: older)
                try? files.moveItem(at: file, to: older)
            }
            if !files.fileExists(atPath: file.path) { files.createFile(atPath: file.path, contents: nil) }
            guard let handle = try? FileHandle(forWritingTo: file) else { return }
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: Data(text.utf8))
        }
    }

    // MARK: 数える

    static func read(folder: URL = CrossingRecorder.folder) -> String? {
        let (new, old) = files(in: folder)
        let parts = [old, new].compactMap { try? String(contentsOf: $0, encoding: .utf8) }
        return parts.isEmpty ? nil : parts.joined(separator: "\n")
    }

    static func report(_ path: String?) -> Int32 {
        guard let text = path.map({ try? String(contentsOfFile: $0, encoding: .utf8) }) ?? read() else {
            print("記録がありません: \(path ?? folder.path)")
            return 1
        }
        print(summary(CrossingLogReport(text)))
        return 0
    }

    static func summary(_ r: CrossingLogReport) -> String {
        func middle(_ v: [Double], _ at: Double = 0.5) -> Double { v.isEmpty ? 0 : v.sorted()[min(v.count - 1, Int(Double(v.count) * at))] }
        func points(_ v: Double) -> String { String(format: "%.1fポイント", v) }
        func ms(_ v: Double) -> String { String(format: "%.0fミリ秒", v * 1000) }
        let pulls = r.warps.map(\.pulledBack), stops = r.warps.compactMap(\.stopped)
        var lines = [
            "移した回数：\(r.warps.count)回",
            "引き戻された量：最大 \(points(pulls.max() ?? 0))、中央値 \(points(middle(pulls)))、\(points(CrossingLogReport.pullLimit))以上が \(r.pulled.count)回",
            "止まった時間：最大 \(ms(stops.max() ?? 0))、中央値 \(ms(middle(stops)))、\(ms(CrossingLogReport.stopLimit))以上が \(r.stopped.count)回"
                + "（うち、その間もマウスから動きが届いていたのは \(r.stopped.filter { $0.handDuringStop > 1 }.count)回）",
            "止まった時間を数えられなかった回数：\(r.warps.count - stops.count)回（手を止めていた、または次の動きが記録に無い）",
            "\(ms(CrossingLogReport.repeatLimit))以内に続けて移した回数：\(r.warps.filter(\.isRepeated).count)回",
            "移したのに、次の動きが元の位置から届いた回数：\(r.warps.filter(\.cameBack).count)回",
            "動きが届くまでの遅れ：中央値 \(ms(middle(r.lags)))、95%が \(ms(middle(r.lags, 0.95))) 以内",
        ]
        let bad = r.warps.filter { $0.pulledBack >= CrossingLogReport.pullLimit || ($0.stopped ?? 0) >= CrossingLogReport.stopLimit || $0.isRepeated || $0.cameBack }
        if !bad.isEmpty {
            lines.append("気になる所（新しい順に10件まで。時刻は記録の seen の値）")
            lines += bad.suffix(10).reversed().map { w in
                "  \(String(format: "%.3f", w.at))  戻り \(points(w.pulledBack))、止まり \(w.stopped.map(ms) ?? "不明")\(w.isRepeated ? "、続けて" : "")\(w.cameBack ? "、元の位置から" : "")"
            }
        }
        return lines.joined(separator: "\n")
    }
}
