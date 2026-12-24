import AppKit
import ImageIO
import MonitorMatchCore
import UniformTypeIdentifiers

/// 合わせる前と後の、カーソルの通り道の動く絵。README と紹介ページに載せる。
/// 架空の2台の机で計算した通り道だけを描き、アプリの画面は写さない。`--trace 出力.gif` で書き出す。
@MainActor
enum CrossingMovie {
    /// 1秒の枚数と、1回横切るのにかける時間、横切った後に見せておく時間（秒）。
    static let rate = 20.0, crossing = 1.5, pause = 0.6

    /// 机の上の、カーソルの出発点。高さは、左の画面の上の端から（mm）。
    private static let passes: [(goesRight: Bool, height: Double)] = [(true, 100), (false, 215), (true, 258)]

    /// 机の上の置き場所（mm）。合わせる前も後も同じで、Mac の中の配置だけが違う。
    static let big = CrossingTrace.desk.arrangement[Sample.left]!.size!, small = CrossingTrace.desk.arrangement[Sample.right]!.size!
    static let shift = CrossingTrace.desk.fit.shift

    /// 合わせる前は、2台の上の端がそろう配置。
    private static let before: Arrangement = {
        var a = CrossingTrace.desk.arrangement
        let top = a[Sample.left]!.frame.y
        for i in a.displays.indices where a.displays[i].id == Sample.right { a.displays[i].frame.y = top }
        return a
    }()

    /// 横切る1回ごとの、通った点（机の上の mm）。
    static func paths(aligned: Bool) -> [[NSPoint]] {
        let a = aligned ? CrossingTrace.desk.arrangement : before
        let left = a[Sample.left]!.frame, right = a[Sample.right]!.frame
        let steps = Int(rate * crossing)
        func place(_ p: CursorPoint) -> NSPoint {
            p.x < 0
                ? NSPoint(x: (p.x - Double(left.x)) / Double(left.width) * big.width, y: (p.y - Double(left.y)) / Double(left.height) * big.height)
                : NSPoint(x: big.width + p.x / Double(right.width) * small.width, y: shift + (p.y - Double(right.y)) / Double(right.height) * small.height)
        }
        return passes.map { pass in
            let start = pass.goesRight
                ? CursorPoint(x: -1300, y: Double(left.y) + pass.height / big.height * Double(left.height))
                : CursorPoint(x: 1300, y: Double(right.y) + (pass.height - shift) / small.height * Double(right.height))
            var mac = PretendMac(a, crossing: aligned ? CrossingTrace.desk.crossing : nil, at: start)
            var points = [place(start)]
            for _ in 0..<steps {
                mac.move((pass.goesRight ? 2600 : -2600) / Double(steps), 0)
                points.append(place(mac.cursor))
            }
            return points
        }
    }

    static func write(_ language: Language, to path: String) throws {
        let view = MovieView(language), each = Int(rate * (crossing + pause)), count = passes.count * each
        guard let out = CGImageDestinationCreateWithURL(URL(fileURLWithPath: path) as CFURL, UTType.gif.identifier as CFString, count, nil)
        else { throw CocoaError(.fileWriteUnknown) }
        CGImageDestinationSetProperties(out, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
        let delay = [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFUnclampedDelayTime: 1 / rate, kCGImagePropertyGIFDelayTime: 1 / rate]] as CFDictionary
        for i in 0..<count {
            view.pass = i / each
            view.step = i % each
            guard let image = Snapshot.render(view, scale: 1.5).cgImage else { throw CocoaError(.fileWriteUnknown) }
            CGImageDestinationAddImage(out, image, delay)
        }
        guard CGImageDestinationFinalize(out) else { throw CocoaError(.fileWriteUnknown) }
    }
}

private final class MovieView: NSView {
    var pass = 0, step = 0
    private let labels: [String]
    private let paths = [CrossingMovie.paths(aligned: false), CrossingMovie.paths(aligned: true)]
    private static let scale: CGFloat = 0.6, margin: CGFloat = 18, row: CGFloat = 252

    init(_ language: Language) {
        labels = language == .ja ? ["合わせる前", "合わせたあと"] : ["Before", "After"]
        let width = CGFloat(CrossingMovie.big.width + CrossingMovie.small.width) * Self.scale + Self.margin * 2
        super.init(frame: NSRect(x: 0, y: 0, width: width.rounded(), height: Self.row * 2 + 14))
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.white.setFill()
        bounds.fill()
        for (i, label) in labels.enumerated() {
            let top = CGFloat(i) * Self.row + 12
            NSAttributedString(string: label, attributes: [.font: NSFont.systemFont(ofSize: 19, weight: .semibold), .foregroundColor: NSColor.black])
                .draw(at: NSPoint(x: Self.margin, y: top))
            drawDesk(paths[i], top: top + 32)
        }
    }

    private func drawDesk(_ paths: [[NSPoint]], top: CGFloat) {
        let k = Self.scale, big = CrossingMovie.big, small = CrossingMovie.small
        func at(_ p: NSPoint) -> NSPoint { NSPoint(x: Self.margin + p.x * k, y: top + p.y * k) }
        for (x, y, size) in [(0, 0, big), (big.width, CrossingMovie.shift, small)] {
            let o = at(NSPoint(x: x, y: y))
            let shape = NSBezierPath(rect: NSRect(x: o.x, y: o.y, width: size.width * k, height: size.height * k).insetBy(dx: 1, dy: 1))
            NSColor(white: 0.93, alpha: 1).setFill()
            shape.fill()
            NSColor(white: 0.45, alpha: 1).setStroke()
            shape.lineWidth = 2
            shape.stroke()
        }
        let points = paths[pass].prefix(step + 1).map(at)
        for (a, b) in zip(points, points.dropFirst()) {
            let line = NSBezierPath()
            line.move(to: a)
            line.line(to: b)
            line.lineWidth = 3
            line.lineCapStyle = .round
            Ink.line.setStroke()
            line.stroke()
        }
        drawPointer(at: points.last!)
    }

    private func drawPointer(at tip: NSPoint) {
        let shape = NSBezierPath()
        shape.move(to: tip)
        for (x, y) in [(0, 25), (6, 20), (10, 29), (14, 27), (10, 18.5), (18, 18)] as [(CGFloat, CGFloat)] { shape.line(to: NSPoint(x: tip.x + x, y: tip.y + y)) }
        shape.close()
        shape.lineJoinStyle = .round
        NSColor.white.setStroke()
        shape.lineWidth = 4
        shape.stroke()
        NSColor.black.setFill()
        shape.fill()
    }
}
