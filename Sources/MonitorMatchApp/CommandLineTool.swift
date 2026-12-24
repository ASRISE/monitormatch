import AppKit
import MonitorMatchCore

/// 起動のしかた。引数が無ければ、ふつうのアプリとして動く。
@MainActor
public enum CommandLineTool {
    static let usage = """
    使い方:
      MonitorMatch                                  アプリを開く
      MonitorMatch --demo                           練習用に開く。合わせても、この Mac の配置は変わらない
      MonitorMatch --snapshot <画面名> <出力.png> [--lang ja|en] [--dark]
                                                    窓を出さずに絵を書き出す。--lang が無ければ日本語と英語の2枚。
                                                    --dark は、Mac の外観が「ダーク」のときの絵
      MonitorMatch --snapshot list                  画面名の一覧
      MonitorMatch --trace [出力.png|出力.gif]      作り物のマウスの動きで、またぐ時の補正を確かめる。本物のカーソルは動かない。
                                                    絵は日本語と英語の2枚。.gif なら、合わせる前と後の動く絵
      MonitorMatch --log-report [記録.csv]          試す版が残した記録から、引き戻された量と止まった時間を数える
      MonitorMatch --check                          窓を見せずに、画面の読み取り・窓の位置・ボタンと線の効きを確かめる
    """

    private static var controller: AppController?

    public static func run(_ arguments: [String]) -> Int32 {
        let args = Array(arguments.dropFirst())
        switch args.first {
        case "--help", "-h":
            print(usage)
            return 0
        case "--snapshot":
            return snapshot(Array(args.dropFirst()))
        case "--trace":
            return CrossingTrace.run(args.dropFirst().first)
        case "--log-report":
            return CrossingRecorder.report(args.dropFirst().first)
        case "--check":
            return SelfCheck.run()
        case "--demo":
            let preferences = Preferences(MemoryDefaults())
            launch(port: DemoDisplays(copying: MacDisplays(overrides: preferences)), preferences: preferences,
                   pointer: StillPointer(), eyes: MacPointer(), loginItem: PretendLoginItem())
            return 0
        default:
            // Finder から開くと -psn などの引数が付くことがあるので、知らない引数は無視する。
            let preferences = Preferences()
            launch(port: MacDisplays(overrides: preferences), preferences: preferences, pointer: MacPointer(), eyes: MacPointer(), loginItem: MacLoginItem(),
                   recorder: CrossingRecorder.isEnabledInThisBuild ? CrossingRecorder() : nil)
            return 0
        }
    }

    private static func launch(port: DisplayPort, preferences: Preferences, pointer: PointerPort, eyes: PointerPort, loginItem: LoginItem,
                               recorder: CrossingRecorder? = nil) {
        let app = NSApplication.shared
        let c = AppController(port: port, preferences: preferences, pointer: pointer, eyes: eyes, loginItem: loginItem, recorder: recorder)
        controller = c
        app.delegate = c
        app.run()
    }

    private static func snapshot(_ args: [String]) -> Int32 {
        if args.first == "list" {
            Snapshot.Screen.allCases.forEach { print($0.rawValue) }
            return 0
        }
        guard args.count >= 2, let screen = Snapshot.Screen(rawValue: args[0]) else {
            print(usage)
            return 2
        }
        var languages = Language.allCases
        if let i = args.firstIndex(of: "--lang") {
            guard i + 1 < args.count, let l = Language(rawValue: args[i + 1]) else {
                print(usage)
                return 2
            }
            languages = [l]
        }
        NSApplication.shared.setActivationPolicy(.prohibited)
        let url = URL(fileURLWithPath: args[1])
        do {
            for l in languages {
                let path = languages.count == 1 ? url.path
                    : url.deletingPathExtension().path + "-\(l.rawValue)." + (url.pathExtension.isEmpty ? "png" : url.pathExtension)
                try Snapshot.write(screen, language: l, dark: args.contains("--dark"), to: path)
                print(path)
            }
            return 0
        } catch {
            print("書き出せませんでした: \(error.localizedDescription)")
            return 1
        }
    }
}
