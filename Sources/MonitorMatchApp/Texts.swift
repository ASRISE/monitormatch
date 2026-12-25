import Foundation
import MonitorMatchCore

/// 画面に出す言葉。日本語と英語を、それぞれ初めからその言葉として書く。
/// 画面の表示に使う文字列は、必ずここに置く（テストが、使わない言葉が混ざっていないかを調べる）。
public struct Texts: Sendable, Equatable {
    public let language: Language
    public init(_ language: Language) { self.language = language }

    private func t(_ ja: String, _ en: String) -> String { language == .ja ? ja : en }

    var appName: String { "Monitor Match" }

    func name(_ display: Display, in arrangement: Arrangement) -> String {
        // Mac の言う「内蔵ディスプレイ」では、どれのことか伝わりにくい。
        let base = display.isLaptop ? "MacBook" : display.name.isEmpty ? t("名前のない画面", "Unnamed display") : display.name
        guard let mark = arrangement.nameMarks[display.id] else { return base }
        switch mark {
        case .left: return base + t("（左）", " (left)")
        case .right: return base + t("（右）", " (right)")
        case .top: return base + t("（上）", " (top)")
        case .bottom: return base + t("（下）", " (bottom)")
        case .number(let n): return base + t("（\(n)台目）", " (\(n))")
        }
    }

    // MARK: 窓と板

    var align: String { t("線で合わせる", "Line Up") }
    var undo: String { t("元に戻す", "Undo") }
    var done: String { t("完了", "Done") }
    var correction: String { t("カーソルの補正", "Pointer correction") }
    var openAtLogin: String { t("Mac を起動したら自動で始める", "Start when I log in to my Mac") }
    var connect: String { t("2本の線がまっすぐつながるように動かしてください", "Move the two lines until they join up straight") }
    /// 1本目を合わせた後にだけ出す。手前や奥にある画面、傾けた画面のためのもの。
    var connectEnds: String { t("端の短い線がずれて見えたら、そこの丸を動かしてください", "If the short lines at the ends don’t meet, move the dots there") }

    /// 3台以上のとき、いま合わせている2台。
    func between(_ a: String, _ b: String) -> String { t("\(a) と \(b) の境目", "Between \(a) and \(b)") }

    func line(_ name: String) -> String { t("線（\(name)）", "Line on \(name)") }
    func lineValue(_ position: Int, of length: Int) -> String {
        let percent = length > 0 ? Int((Double(position) / Double(length) * 100).rounded()) : 0
        return t("端から\(percent)%の位置", "\(percent)% along the edge")
    }

    // MARK: 図の読み上げ

    func mapLabel(_ names: [String], _ status: String) -> String {
        t("画面の並びの図。\(names.joined(separator: "、"))。\(status)", "Diagram of your displays: \(names.joined(separator: ", ")). \(status)")
    }
    /// 合わせる境目 `all` か所のうち、合っているのが `done` か所。
    func status(_ done: Int, of all: Int) -> String {
        if all > 0, done == all { return t("合わせ済みです", "Lined up") }
        if done == 0 { return t("まだ合わせていません", "Not lined up yet") }
        return t("あと\(all - done)か所です", all - done == 1 ? "1 edge to go" : "\(all - done) edges to go")
    }
    /// 角だけで触れているなど、辺でつながっていない画面があるとき。
    var noWay: String { t("カーソルが通れません。図の画面を動かして、辺を付けてください", "The pointer can’t get across. Drag a display so the edges touch.") }
    var correctionStopped: String { t("カーソルの補正を止めています", "Pointer correction is off") }
    func screenTip(_ name: String) -> String {
        t("\(name)：つかんで動かすと並べ替え、ダブルクリックで大きさの入力", "\(name): drag to rearrange, double-click to set its size")
    }
    var arrangeHelp: String { t("矢印キーで置く所を選び、Return で決めます。Esc でやめます。", "Use the arrow keys to choose a place, then press Return. Press Esc to cancel.") }
    var moveLeft: String { t("左へ動かす", "Move left") }
    var moveRight: String { t("右へ動かす", "Move right") }
    var moveUp: String { t("上へ動かす", "Move up") }
    var moveDown: String { t("下へ動かす", "Move down") }
    var enterSize: String { t("大きさを入れる", "Set size") }
    var arrangeUnchanged: String { t("元の場所", "Original position") }
    var listComma: String { t("、", ", ") }
    /// `before` は、相手の左（または上）に置くとき true。
    func beside(_ name: String, _ d: SeamDirection, before: Bool) -> String {
        switch (d, before) {
        case (.sideBySide, true): return t("\(name) の左", "Left of \(name)")
        case (.sideBySide, false): return t("\(name) の右", "Right of \(name)")
        case (.stacked, true): return t("\(name) の上", "Above \(name)")
        case (.stacked, false): return t("\(name) の下", "Below \(name)")
        }
    }

    // MARK: うまくいかないとき

    enum Notice: Equatable, CaseIterable, Sendable {
        case interrupted, refused, undoFailed, cannotRestore, noEdge, correctionFailed, loginFailed, loginApproval
    }

    func notice(_ n: Notice) -> String {
        switch n {
        case .interrupted: return t("途中で画面の並びが変わったので、やめました。", "Your displays changed, so this was stopped.")
        case .refused: return t("Mac が受け付けませんでした。画面の並びは変わっていません。", "macOS didn’t accept it. Your arrangement hasn’t changed.")
        case .undoFailed: return t("元に戻せませんでした。もう一度押すか、「システム設定」の「ディスプレイ」で直してください。", "Couldn’t undo. Try again, or fix it in System Settings > Displays.")
        case .cannotRestore: return t("つないでいる画面か解像度が前と違うので、元に戻せません。", "Your displays or resolutions are different now, so this can’t be undone.")
        case .noEdge: return t("画面の辺どうしが付くように、図の画面を動かしてください。", "Drag the displays above so their edges touch.")
        case .correctionFailed: return t("カーソルを動かせなかったので、補正を止めました。", "Correction stopped because the pointer couldn’t be moved.")
        case .loginFailed: return t("自動で始める設定を変えられませんでした。もう一度押してください。", "The login setting couldn’t be changed. Please try again.")
        case .loginApproval: return t("自動で始めるには、「システム設定」の「ログイン項目」で Monitor Match を入れてください。", "To start at login, turn on Monitor Match in System Settings > Login Items.")
        }
    }

    func blockedTitle(_ reason: BlockReason) -> String {
        switch reason {
        case .noDisplay: return t("画面が見つかりません", "No displays found")
        case .onlyOne: return t("画面が1台だけです", "Only one display")
        case .mirrored: return t("画面が同じ内容を映しています", "Your displays are mirrored")
        }
    }

    func blockedBody(_ reason: BlockReason) -> String {
        switch reason {
        case .noDisplay: return t("画面をつないでください。", "Please connect a display.")
        case .onlyOne: return t("2台目の画面をつなぐと使えます。", "Connect a second display to begin.")
        case .mirrored: return t("「システム設定」の「ディスプレイ」でミラーリングをやめると使えます。", "Turn mirroring off in System Settings > Displays.")
        }
    }

    // MARK: 画面の大きさ

    func askSize(_ name: String) -> String { t("\(name) は何インチですか？", "How many inches is \(name)?") }
    var sizeHint: String { t("画面の対角線の長さです。箱や製品名に書いてあります。", "It’s the diagonal size, usually on the box or in the product name.") }
    var sizeHintReported: String { t("画面の対角線の長さです。空欄なら、画面から読んだ値を使います。", "It’s the diagonal size. Leave it empty to use the size the display reports.") }
    var inchUnit: String { t("インチ", "inches") }
    var ok: String { "OK" }
    var cancel: String { t("キャンセル", "Cancel") }

    // MARK: 窓を閉じるとき

    var closingTitle: String { t("窓を閉じても、カーソルの補正は続きます", "Pointer correction keeps running after you close this window") }
    var closingBody: String {
        t("アプリをもう一度開くと、窓が出ます。⌘Q で終了すると、補正も止まります。", "Open the app again to bring the window back. Quitting with ⌘Q also stops correction.")
    }

    // MARK: メニュー

    var menuQuit: String { t("Monitor Match を終了", "Quit Monitor Match") }
    var menuEdit: String { t("編集", "Edit") }
    var menuCut: String { t("カット", "Cut") }
    var menuCopy: String { t("コピー", "Copy") }
    var menuPaste: String { t("ペースト", "Paste") }
    var menuSelectAll: String { t("すべてを選択", "Select All") }
    var menuWindow: String { t("ウインドウ", "Window") }
    var menuClose: String { t("閉じる", "Close") }
}
