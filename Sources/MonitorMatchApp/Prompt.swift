import AppKit
import MonitorMatchCore

/// 窓に重ねて出す、Mac の標準の確認。画面の大きさを聞くときと、初めて窓を閉じるときに使う。
@MainActor
final class Prompt: NSObject, NSTextFieldDelegate {
    let alert = NSAlert()
    private(set) var field: NSTextField?
    private let done: (Bool) -> Void
    /// 片付いたとき。答えを使う前に呼ぶ。
    var onEnd: () -> Void = {}
    private let allowsEmpty: Bool

    /// 画面の大きさ（インチ）を聞く。使える値が入るまで「OK」は押せない。
    /// `reported` は、画面から読んだ大きさ。あれば、空欄でもよい。
    init(sizeOf name: String, inches: Double?, reported: SizeMM?, texts: Texts, answer: @escaping (Double?) -> Void) {
        let field = NSTextField(string: inches.map(Self.number) ?? "")
        self.field = field
        allowsEmpty = reported != nil
        done = { ok in
            guard ok, case .some(.some(let value)) = PhysicalSize.parseInches(field.stringValue) else { return ok ? answer(nil) : () }
            answer(value)
        }
        super.init()
        alert.messageText = texts.askSize(name)
        alert.informativeText = reported == nil ? texts.sizeHint : texts.sizeHintReported
        field.placeholderString = reported.map { Self.number(($0.diagonalInches * 10).rounded() / 10) }
        field.alignment = .right
        field.setAccessibilityLabel(texts.askSize(name))
        field.delegate = self
        field.widthAnchor.constraint(equalToConstant: 72).isActive = true
        let row = Parts.row([field, Parts.text(texts.inchUnit)])
        Parts.settle(row)
        alert.accessoryView = row
        alert.window.initialFirstResponder = field
        alert.addButton(withTitle: texts.ok)
        alert.addButton(withTitle: texts.cancel)
        check()
    }

    /// 窓を閉じても補正が続くことを伝える。
    init(closing texts: Texts, _ answer: @escaping () -> Void) {
        allowsEmpty = true
        done = { _ in answer() }
        super.init()
        alert.messageText = texts.closingTitle
        alert.informativeText = texts.closingBody
        alert.addButton(withTitle: texts.ok)
    }

    var canAccept: Bool { alert.buttons[0].isEnabled }

    func show(on window: NSWindow) {
        alert.beginSheetModal(for: window) { [self] answer in
            alert.window.orderOut(nil) // 続けて窓をしまうことがあるので、先に消す
            finish(answer == .alertFirstButtonReturn)
        }
    }

    func finish(_ ok: Bool) {
        onEnd()
        done(ok)
    }

    func enter(_ text: String) {
        field?.stringValue = text
        check()
    }

    func controlTextDidChange(_ notification: Notification) { check() }

    private func check() {
        guard let field else { return }
        switch PhysicalSize.parseInches(field.stringValue) {
        case .none: alert.buttons[0].isEnabled = false
        case .some(let value): alert.buttons[0].isEnabled = value != nil || allowsEmpty
        }
    }

    private static func number(_ v: Double) -> String { v == v.rounded() ? String(Int(v)) : String(v) }
}

extension PhysicalSize {
    /// 空欄は「読んだ値を使う」。全角の数字と、小数点のカンマも受け付ける。読めなければ外側が nil。
    static func parseInches(_ text: String) -> Double?? {
        let half = (text.applyingTransform(.fullwidthToHalfwidth, reverse: false) ?? text)
            .trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: ".")
        if half.isEmpty { return .some(nil) }
        guard let v = Double(half), inchRange.contains(v) else { return nil }
        return .some(v)
    }
}
