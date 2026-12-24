// アプリのアイコンを描く。使い方: swift scripts/make-icon.swift <出力.icns>
// 大きさの違う2枚の画面を、1本の青い線がまっすぐ通る絵。
import AppKit

func rgb(_ v: Int, _ a: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat(v >> 16 & 255) / 255, green: CGFloat(v >> 8 & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: a)
}

func gradient(_ stops: [(CGFloat, CGColor)]) -> CGGradient {
    CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!, colors: stops.map(\.1) as CFArray, locations: stops.map(\.0))!
}

/// 1024 の枠で描く。角の丸い地は、枠の中の 824 四方。
func draw(_ px: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    let c = NSGraphicsContext(bitmapImageRep: rep)!.cgContext
    c.scaleBy(x: CGFloat(px) / 1024, y: CGFloat(px) / 1024)
    let tile = CGRect(x: 100, y: 100, width: 824, height: 824), line: CGFloat = 512
    /// 四角の中を、上から下への色の移り変わりで塗る。
    func fill(_ r: CGRect, _ stops: [(CGFloat, CGColor)]) {
        c.saveGState()
        c.clip(to: r)
        c.drawLinearGradient(gradient(stops), start: CGPoint(x: 0, y: r.maxY), end: CGPoint(x: 0, y: r.minY), options: [])
        c.restoreGState()
    }
    c.addPath(CGPath(roundedRect: tile, cornerWidth: 185, cornerHeight: 185, transform: nil))
    c.clip()
    fill(tile, [(0, rgb(0x1D2632)), (1, rgb(0x070A0F))])
    // 小さい絵では、縁と線が消えないように太くする。
    let small = px <= 32
    for r in [CGRect(x: 162, y: 372, width: 400, height: 300), CGRect(x: 602, y: 414, width: 260, height: 200)] {
        let screen = CGPath(roundedRect: r, cornerWidth: 34, cornerHeight: 34, transform: nil)
        c.saveGState()
        c.addPath(screen)
        c.clip()
        fill(r, [(0, rgb(0x3B4A5C)), (1, rgb(0x18202A))])
        c.restoreGState()
        c.addPath(screen)
        c.setStrokeColor(rgb(0x6D8096))
        c.setLineWidth(small ? 20 : 5)
        c.strokePath()
    }
    let thick: CGFloat = small ? 56 : 34
    c.setFillColor(rgb(0x2E90FF))
    c.fill(CGRect(x: 100, y: line - thick / 2, width: 824, height: thick))
    c.flush()
    return rep.representation(using: .png, properties: [:])!
}

let output = URL(fileURLWithPath: CommandLine.arguments[1])
let set = FileManager.default.temporaryDirectory.appendingPathComponent("monitormatch-\(ProcessInfo.processInfo.processIdentifier).iconset")
try FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] {
    try draw(size).write(to: set.appendingPathComponent("icon_\(size)x\(size).png"))
    try draw(size * 2).write(to: set.appendingPathComponent("icon_\(size)x\(size)@2x.png"))
}
let tool = Process()
tool.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
tool.arguments = ["-c", "icns", "-o", output.path, set.path]
try tool.run()
tool.waitUntilExit()
try FileManager.default.removeItem(at: set)
exit(tool.terminationStatus)
