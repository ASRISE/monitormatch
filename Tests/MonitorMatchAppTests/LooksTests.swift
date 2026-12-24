import AppKit
import Testing
@testable import MonitorMatchApp
@testable import MonitorMatchCore

@MainActor
@Suite struct LooksTests {
    /// 自分で並べた窓と板。大きさを聞く確認は Mac の標準の部品なので、ここでは見ない。
    nonisolated static let pages = Snapshot.Screen.allCases.filter { $0.rawValue.hasPrefix("window") || $0.rawValue.hasPrefix("arrange") || $0.rawValue.hasPrefix("card") }

    /// どの画面も、日本語と英語の両方で、文字やボタンが切れたり窓からはみ出したりしない。
    @Test(arguments: Self.pages, Language.allCases)
    func 文字が切れない(_ screen: Snapshot.Screen, _ language: Language) {
        let view = Snapshot.make(screen, Texts(language)).view
        view.layoutSubtreeIfNeeded()
        for part in all(view) where (part is NSTextField || part is NSButton) && !part.isHiddenOrHasHiddenAncestor {
            let control = part as! NSControl
            let need = control.sizeThatFits(NSSize(width: part.frame.width, height: .greatestFiniteMagnitude))
            #expect(part.frame.height + 1 >= need.height, "\(control.stringValue) の高さ")
            if !(part is NSTextField) { #expect(part.frame.width + 1 >= control.fittingSize.width, "\(control) の幅") }
            #expect(view.bounds.insetBy(dx: -1, dy: -1).contains(part.convert(part.bounds, to: view)), "\(control.stringValue) が窓の外")
        }
    }

    /// 同じ並びの部品どうしが重ならない。
    @Test(arguments: Self.pages, Language.allCases)
    func 部品が重ならない(_ screen: Snapshot.Screen, _ language: Language) {
        let view = Snapshot.make(screen, Texts(language)).view
        view.layoutSubtreeIfNeeded()
        for stack in all(view).compactMap({ $0 as? NSStackView }) {
            let shown = stack.arrangedSubviews.filter { !$0.isHidden && $0.frame.width > 0 }
            for (i, a) in shown.enumerated() {
                for b in shown[(i + 1)...] {
                    let hit = a.frame.intersection(b.frame)
                    #expect(hit.isNull || hit.width < 1 || hit.height < 1)
                }
            }
        }
    }

    /// 部品のすき間は、決めた間隔より広がらない（窓の高さが中身に合っている）。
    @Test(arguments: Self.pages, Language.allCases)
    func 余白が空きすぎない(_ screen: Snapshot.Screen, _ language: Language) {
        let view = Snapshot.make(screen, Texts(language)).view
        view.layoutSubtreeIfNeeded()
        for stack in all(view).compactMap({ $0 as? NSStackView }) where stack.orientation == .vertical {
            let shown = stack.arrangedSubviews.filter { !$0.isHidden } // 上から順
            for (a, b) in zip(shown, shown.dropFirst()) {
                let own = stack.customSpacing(after: a), gap = own == NSStackView.useDefaultSpacing ? stack.spacing : own
                #expect(a.frame.minY - b.frame.maxY < gap + 4)
            }
        }
    }

    @Test func 画面に出さないと決めた言葉が無い() throws {
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../Sources/MonitorMatchApp/Texts.swift").standardized
        let source = try String(contentsOf: file, encoding: .utf8)
        for word in ["オフセット", "DPI", "ベゼル", #"\bpt\b"#, "[Oo]ffset", "[Bb]ezel", "ポイント", "メニューバー", "[Mm]enu bar"] {
            #expect(source.range(of: word, options: .regularExpression) == nil, "\(word)")
        }
    }

    /// 線のそばの板は小さく、することは1文、ボタンは2つだけ。
    @Test(arguments: Language.allCases)
    func 板は小さくボタンは2つ(_ language: Language) {
        let t = Texts(language), card = Card(t, undo: {}, done: {})
        #expect(card.frame.width <= 420 && card.frame.height <= 120)
        #expect(words(card) == [t.connect, t.undo, t.done])
        #expect(all(card).compactMap { $0 as? NSButton }.filter { $0.keyEquivalent == "\r" }.map(\.title) == [t.done])
    }

    /// 合っているかどうかはアプリには分からないので、緑とチェックはどこにも使わない。
    @Test func 緑とチェックを使わない() throws {
        let sources = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../Sources/MonitorMatchApp").standardized
        for file in try FileManager.default.contentsOfDirectory(at: sources, includingPropertiesForKeys: nil) where file.pathExtension == "swift" {
            let source = try String(contentsOf: file, encoding: .utf8)
            #expect(!source.contains("systemGreen") && !source.contains("\"checkmark"), "\(file.lastPathComponent)")
        }
    }

    /// 線の絵が、決めた高さに出る。上下が逆になると、合わせたつもりの高さがずれる。
    @Test(arguments: [EdgeMap.Side.first, .second], [SeamDirection.sideBySide, .stacked])
    func 線は決めた位置に描かれる(_ side: EdgeMap.Side, _ direction: SeamDirection) throws {
        let size = NSSize(width: 800, height: 600)
        let view = LineView(side: side, direction: direction, scale: 0.25, name: "", position: 100, texts: Texts(.ja), size: size)
        func blue() throws -> [Int] {
            let rep = Snapshot.render(view, scale: 1), length = Int(direction == .sideBySide ? size.height : size.width)
            // 取っ手も短い線も無い、真ん中の列を見る。
            return try (0..<length).filter { i in
                let c = try #require(direction == .sideBySide ? rep.colorAt(x: 400, y: i) : rep.colorAt(x: i, y: 300))
                return c.alphaComponent > 0.9 && c.blueComponent > 0.8 && c.redComponent < 0.4
            }
        }
        #expect(try !blue().isEmpty && blue().allSatisfy { abs($0 - 100) <= 3 })
        view.position = 250
        #expect(try !blue().isEmpty && blue().allSatisfy { abs($0 - 250) <= 3 })
    }

    /// 短い線は、1ポイントの大きさが違う2台でも、机の上で同じ間隔に出て、線と一緒に動く。
    @Test(arguments: [SeamDirection.sideBySide, .stacked])
    func 短い線は机の上で同じ間隔に出る(_ direction: SeamDirection) throws {
        let views = zip([EdgeMap.Side.first, .second], [0.235, 0.2]).map { side, scale in
            (LineView(side: side, direction: direction, scale: scale, name: "", position: 300, texts: Texts(.ja), size: NSSize(width: 900, height: 700)), CGFloat(scale))
        }
        for (view, scale) in views {
            let mm = view.mark.tickOffsets.map { $0 * scale }.sorted()
            #expect(mm.count >= 6 && mm.allSatisfy { abs($0 / 40 - ($0 / 40).rounded()) < 0.001 && abs($0) > 1 })
            #expect(zip(mm, mm.dropFirst()).allSatisfy { abs($1 - $0 - 40) < 0.01 || abs($1 - $0 - 80) < 0.01 }, "線の所だけ空く")
            let length: CGFloat = direction == .sideBySide ? 700 : 900
            // どちらの端に線があっても、画面の反対の端まで届く。
            #expect(mm.last! / scale > length - 40 / scale && mm.first! / scale < 40 / scale - length)
        }
        // 境目のそばにだけ描かれ、線を動かすと一緒に動く。
        let (view, scale) = views[0]
        for at in [300, 260] {
            view.position = at
            let rep = Snapshot.render(view, scale: 1), y = at + Int((40 / scale).rounded())
            func blue(_ across: Int) throws -> Bool {
                try (y - 2...y + 2).contains { i in
                    let c = try #require(direction == .sideBySide ? rep.colorAt(x: across, y: i) : rep.colorAt(x: i, y: across))
                    return c.alphaComponent > 0.5 && c.blueComponent > 0.8 && c.redComponent < 0.5
                }
            }
            let end = direction == .sideBySide ? 900 : 700
            #expect(try blue(end - 5) && !blue(end - 100), "\(at)")
        }
    }

    /// 板は、線がどこにあっても線に重ならず、画面からはみ出さない。
    @Test func 板は線を隠さない() {
        let card = NSSize(width: 420, height: 120)
        for screen in [NSSize(width: 1512, height: 982), NSSize(width: 2560, height: 1440), NSSize(width: 1080, height: 1920)] {
            for seamAtEnd in [true, false] {
                var was: Bool?
                for line in stride(from: 0, through: screen.height, by: 20) {
                    let p = Card.place(card, screen: screen, line: line, direction: .sideBySide, seamAtEnd: seamAtEnd, wasAfter: was)
                    was = p.after
                    let rect = NSRect(origin: p.origin, size: card)
                    #expect(NSRect(origin: .zero, size: screen).contains(rect))
                    #expect(line + LineSize.grip < rect.minY || line - LineSize.grip > rect.maxY)
                }
            }
        }
        // 上下の並び（線は縦）。
        for line in stride(from: 0, through: 2560, by: 20) as StrideThrough<CGFloat> {
            let p = Card.place(card, screen: NSSize(width: 2560, height: 1440), line: line, direction: .stacked, seamAtEnd: true)
            #expect(line + LineSize.grip < p.origin.x || line - LineSize.grip > p.origin.x + card.width)
        }
    }

    @Test(arguments: [Snapshot.Screen.line, .done, .lineSide, .lineStacked, .doneStacked], Language.allCases)
    func 実際の大きさの板も線を隠さない(_ screen: Snapshot.Screen, _ language: Language) throws {
        guard case .scene(let scene) = Snapshot.make(screen, Texts(language)) else { return #expect(Bool(false)) }
        let card = scene.card, stacked = screen == .lineStacked || screen == .doneStacked
        #expect(card.frame.width > 200 && NSRect(origin: .zero, size: card.screen).contains(card.frame))
        let (low, high) = stacked ? (card.frame.minX, card.frame.maxX) : (card.frame.minY, card.frame.maxY)
        #expect(card.line + LineSize.grip < low || card.line - LineSize.grip > high)
    }

    @Test func 主な部品に読み上げの名前がある() {
        for l in Language.allCases {
            for part in all(Snapshot.make(.windowThree, Texts(l)).view) {
                if part is NSButton || part is NSSwitch {
                    let control = part as! NSControl
                    #expect(![control.accessibilityLabel(), (control as? NSButton)?.title].allSatisfy { ($0 ?? "").isEmpty })
                }
                if part is DeskMap { #expect(part.accessibilityLabel()?.contains("Desk 27") == true) }
            }
            let line = LineView(side: .first, direction: .sideBySide, scale: 0.23, name: "Desk 27", position: 720,
                                texts: Texts(l), size: NSSize(width: 2560, height: 1440))
            #expect(line.accessibilityLabel()?.contains("Desk 27") == true)
            #expect((line.accessibilityValue() as? String)?.contains("50%") == true)
            var moved = 0
            line.onNudge = { moved += $0 }
            #expect(line.accessibilityPerformIncrement() && moved == 1)
        }
    }
}
