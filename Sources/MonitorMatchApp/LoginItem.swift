import AppKit
import ServiceManagement

/// 「Mac を起動したら自動で始める」。
@MainActor
protocol LoginItem: AnyObject {
    var state: LoginItemState { get }
    /// 登録する、または外す。うまくいかなければ、`state` は変わらない。
    func set(_ on: Bool)
}

enum LoginItemState: Sendable {
    case off, on
    /// 登録はしたが、「システム設定」で止められている。
    case needsApproval
}

final class MacLoginItem: LoginItem {
    var state: LoginItemState {
        switch SMAppService.mainApp.status {
        case .enabled: return .on
        case .requiresApproval: return .needsApproval
        default: return .off
        }
    }

    func set(_ on: Bool) {
        if on { try? SMAppService.mainApp.register() } else { try? SMAppService.mainApp.unregister() }
    }

    /// ログインのときに Mac が開いたのか。人が開いたときだけ、線の画面を出す。
    static var openedAtLogin: Bool {
        guard let event = NSAppleEventManager.shared().currentAppleEvent, event.eventID == kAEOpenApplication else { return false }
        return event.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
    }
}

/// 登録しない偽物。`--demo` と `--check` とテストで使う。
final class PretendLoginItem: LoginItem {
    var state: LoginItemState
    init(_ state: LoginItemState = .off) { self.state = state }
    func set(_ on: Bool) { state = on ? .on : .off }
}
