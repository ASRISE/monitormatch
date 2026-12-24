import AppKit
import MonitorMatchCore

/// 作り物のマウスの動きを、アプリと同じ計算に流し、机の上での通り道を表と絵にする。本物のカーソルには触らない。
@MainActor
enum CrossingTrace {
    /// 1回の動き方。
    struct Motion {
        var name: String
        var start: CursorPoint
        var moves: [(Double, Double)]
    }

    /// 架空の2台（左が 2560×1440・602×339mm、右が 1920×1080・410×231mm）を、線1本で合わせたところ。
    static let desk: (arrangement: Arrangement, crossing: Crossing, seam: Seam, fit: EdgeFit) = {
        let a = Sample.two.arrangement, seam = a.seams[0], fit = a.edges(of: seam)!.assumedFit
        let after = try! MovePlanner.plan(a, seam: seam, fit: fit).after
        return (after, Crossing(after, fits: [seam: fit]), seam, fit)
    }()

    static var motions: [Motion] {
        let big = desk.arrangement[Sample.left]!.frame
        func across(_ step: Double) -> [(Double, Double)] { Array(repeating: (step, 0), count: Int(900 / abs(step))) }
        var all = [1.0, 270, 540, 810, 1078].map { Motion(name: "右から左へ、高さ \(Int($0))", start: CursorPoint(x: 450, y: $0), moves: across(-9)) }
        all += [160.0, 640, 1130].map { Motion(name: "左から右へ、高さ \(Int($0))", start: CursorPoint(x: -450, y: Double(big.y) + $0), moves: across(9)) }
        all.append(Motion(name: "向かいに画面は無いが、Mac が通す所（いちばん近い端に出る）", start: CursorPoint(x: -450, y: Double(big.y) + 120), moves: across(9)))
        all.append(Motion(name: "向かいに画面が無く、Mac も止める所", start: CursorPoint(x: -450, y: Double(big.y) + 60), moves: across(9)))
        all.append(Motion(name: "速く、斜めに1回で", start: CursorPoint(x: 420, y: 90), moves: [(-900, 160)]))
        all.append(Motion(name: "境目の上で100往復して、離れる", start: CursorPoint(x: 2, y: 930), moves: (0..<200).map { ($0 % 2 == 0 ? -5 : 5, 0) } + [(40, 0)]))
        return all
    }

    /// 通った点（机の上の mm。左の画面の左上が原点）。
    static func path(_ motion: Motion, corrected: Bool) -> (points: [NSPoint], mac: PretendMac) {
        var mac = PretendMac(desk.arrangement, crossing: corrected ? desk.crossing : nil, at: motion.start)
        var points = [place(mac.cursor)]
        for (dx, dy) in motion.moves {
            mac.move(dx, dy)
            points.append(place(mac.cursor))
        }
        return (points, mac)
    }

    private static func place(_ p: CursorPoint) -> NSPoint {
        let big = desk.arrangement[Sample.left]!, small = desk.arrangement[Sample.right]!
        return p.x < 0
            ? NSPoint(x: (p.x - Double(big.frame.x)) * big.scale(.stacked)!, y: (p.y - Double(big.frame.y)) * desk.fit.firstScale)
            : NSPoint(x: big.size!.width + p.x * small.scale(.stacked)!, y: (p.y - Double(small.frame.y)) * desk.fit.secondScale + desk.fit.shift)
    }

    static func run(_ output: String?) -> Int32 {
        print("机の上での高さのずれ（mm）。まっすぐ動かしたとき、出発と到着の差。")
        print("ふだんのMac  補正あり  移した回数  動き")
        for m in motions {
            let plain = path(m, corrected: false), fixed = path(m, corrected: true)
            // 斜めの動きは、まっすぐ続いた先との差で比べる。
            func gap(_ points: [NSPoint]) -> Double {
                let end = m.moves.reduce((m.start.x, m.start.y)) { ($0.0 + $1.0, $0.1 + $1.1) }
                guard end.1 != m.start.y else { return points.last!.y - points[0].y }
                let time = m.start.x / (m.start.x - end.0), rise = end.1 - m.start.y
                return points.last!.y - points[0].y - rise * time * desk.fit.secondScale - rise * (1 - time) * desk.fit.firstScale
            }
            let numbers = [gap(plain.points), gap(fixed.points)].map { String(format: "%8.1f", $0) }.joined(separator: "  ")
            print("\(numbers)  \(String(format: "%6d", fixed.mac.jumps))      \(m.name)")
        }
        guard let output else { return 0 }
        NSApplication.shared.setActivationPolicy(.prohibited)
        let url = URL(fileURLWithPath: output), isMovie = url.pathExtension == "gif"
        do {
            for l in Language.allCases {
                let path = url.deletingPathExtension().path + "-\(l.rawValue)." + (isMovie ? "gif" : "png")
                if isMovie {
                    try CrossingMovie.write(l, to: path)
                } else {
                    guard let data = Snapshot.render(TraceView(l)).representation(using: .png, properties: [:]) else { throw CocoaError(.fileWriteUnknown) }
                    try data.write(to: URL(fileURLWithPath: path))
                }
                print(path)
            }
            return 0
        } catch {
            print("書き出せませんでした: \(error.localizedDescription)")
            return 1
        }
    }
}

/// 上が、ふだんの Mac。下が、補正あり。
private final class TraceView: NSView {
    private let labels: [String]
    init(_ language: Language) {
        labels = language == .ja ? ["ふだんの Mac", "補正あり"] : ["macOS as usual", "With correction"]
        super.init(frame: NSRect(x: 0, y: 0, width: 1060, height: 790))
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.white.setFill()
        bounds.fill()
        for (row, corrected) in [false, true].enumerated() {
            let left: CGFloat = 24, top = CGFloat(row) * 390 + 40
            NSAttributedString(string: labels[row], attributes: [.font: NSFont.systemFont(ofSize: 15, weight: .semibold), .foregroundColor: NSColor.black])
                .draw(at: NSPoint(x: left, y: top - 28))
            let desk = CrossingTrace.desk, big = desk.arrangement[Sample.left]!.size!, small = desk.arrangement[Sample.right]!.size!
            for r in [NSRect(x: 0, y: 0, width: big.width, height: big.height), NSRect(x: big.width, y: desk.fit.shift, width: small.width, height: small.height)] {
                let shape = NSBezierPath(rect: r.offsetBy(dx: left, dy: top))
                NSColor(white: 0.93, alpha: 1).setFill()
                shape.fill()
                NSColor(white: 0.45, alpha: 1).setStroke()
                shape.lineWidth = 1.5
                shape.stroke()
            }
            for m in CrossingTrace.motions {
                let points = CrossingTrace.path(m, corrected: corrected).points.map { NSPoint(x: $0.x + left, y: $0.y + top) }
                let line = NSBezierPath()
                line.move(to: points[0])
                points.dropFirst().forEach(line.line)
                line.lineWidth = 2
                Ink.line.setStroke()
                line.stroke()
                Ink.line.setFill()
                NSBezierPath(ovalIn: NSRect(x: points[0].x - 4, y: points[0].y - 4, width: 8, height: 8)).fill()
            }
        }
    }
}
