import AppKit
import MonitorMatchCore

/// 窓の中身。画面の並びの図、いまの状態の1行、主なボタン1つ、入切2つ。並べ替えた・合わせた直後だけ「元に戻す」。
@MainActor
struct MainPage: Equatable {
    static let inner: CGFloat = 600, mapSize = NSSize(width: 600, height: 336)

    var texts: Texts
    /// 使えない理由。画面が1台だけのときなど。
    var blocked: BlockReason?
    var arrangement: Arrangement?
    /// いまの並びに無い境目も含めた、覚えている値。
    var fits: [Seam: EdgeFit] = [:]
    var looks: [Seam: DeskMap.Look] = [:]
    var corrects = true
    var opensAtLogin = false
    var canUndo = false
    /// うまくいかなかったときだけ出す1文。
    var notice: Texts.Notice?

    struct Actions {
        var align: () -> Void = {}
        var map = ArrangeMap.Actions()
        var correct: (Bool) -> Void = { _ in }
        var login: (Bool) -> Void = { _ in }
        var undo: () -> Void = {}
    }

    func view(_ actions: Actions = .init()) -> NSView {
        var rows: [NSView] = [picture(actions)]
        if let notice { rows.append(Parts.text(texts.notice(notice), width: Self.inner)) }
        let align = ActionButton(texts.align, isMain: true, actions.align)
        align.isEnabled = arrangement.map { !MovePlanner.steps($0).isEmpty } ?? false
        // いまの状態は、ボタンの左の空いた所に1行だけ。
        let now = Parts.text(arrangement == nil ? "" : status)
        now.textColor = .secondaryLabelColor
        rows.append(Parts.row([now, Parts.spacer()] + (canUndo ? [ActionButton(texts.undo, actions.undo)] : []) + [align], width: Self.inner))
        rows.append(Parts.separator(Self.inner))
        rows.append(switchRow(texts.correction, isOn: corrects, actions.correct))
        rows.append(switchRow(texts.openAtLogin, isOn: opensAtLogin, actions.login))
        let root = NSView()
        Parts.pad(Parts.column(rows, spacing: 14), into: root, 20, 18)
        Parts.settle(root)
        return root
    }

    private func picture(_ actions: Actions) -> NSView {
        if let arrangement {
            return ArrangeMap(arrangement, fits: fits, looks: looks, label: texts.mapLabel(arrangement.displays.map { texts.name($0, in: arrangement) }, status), texts: texts, size: Self.mapSize, actions: actions.map)
        }
        let reason = blocked ?? .noDisplay
        let words = Parts.column([Parts.text(texts.blockedTitle(reason), size: 15, weight: .semibold), Parts.text(texts.blockedBody(reason), width: Self.inner)], spacing: 6)
        words.alignment = .centerX
        let area = NSView()
        words.translatesAutoresizingMaskIntoConstraints = false
        area.addSubview(words)
        NSLayoutConstraint.activate([
            area.widthAnchor.constraint(equalToConstant: Self.mapSize.width), area.heightAnchor.constraint(equalToConstant: Self.mapSize.height),
            words.centerXAnchor.constraint(equalTo: area.centerXAnchor), words.centerYAnchor.constraint(equalTo: area.centerYAnchor),
        ])
        return area
    }

    /// 線を合わせたかどうか。目で見て本当に合ったかは、アプリには分からない。
    private var status: String {
        if arrangement?.isConnected == false { return texts.noWay }
        // 補正を切っている間は、合わせてあっても、補正で直していた境目がずれる。
        if !corrects, looks.values.contains(.off) { return texts.correctionStopped }
        let steps = arrangement.map(MovePlanner.steps) ?? []
        return texts.status(steps.filter { looks[$0] == .aligned }.count, of: steps.count)
    }

    private func switchRow(_ title: String, isOn: Bool, _ run: @escaping (Bool) -> Void) -> NSView {
        Parts.row([Parts.text(title), Parts.spacer(), ActionSwitch(isOn: isOn, label: title, run)], width: Self.inner)
    }
}
