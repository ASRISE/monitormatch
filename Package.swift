// swift-tools-version:5.9
import Foundation
import PackageDescription

// Xcode の無い Mac（Command Line Tools だけ）では、Swift Testing のマクロの場所を
// SwiftPM が自分で見つけられない。場所が有るときだけ渡し、`swift test` をそのまま使えるようにする。
let testingPlugins = "/Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing"
let usesCommandLineTools = FileManager.default.fileExists(atPath: testingPlugins)
    && !FileManager.default.fileExists(atPath: "/Applications/Xcode.app")
let testSettings: [SwiftSetting] = usesCommandLineTools
    ? [.unsafeFlags(["-plugin-path", testingPlugins])]
    : []

let package = Package(
    name: "MonitorMatch",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "MonitorMatch", targets: ["MonitorMatch"]),
    ],
    targets: [
        // 位置の計算だけ。画面にも Core Graphics にも触らない。
        .target(name: "MonitorMatchCore"),
        // 画面の読み書きと見た目（AppKit）。
        .target(name: "MonitorMatchApp", dependencies: ["MonitorMatchCore"]),
        .executableTarget(name: "MonitorMatch", dependencies: ["MonitorMatchApp"]),
        .testTarget(name: "MonitorMatchCoreTests", dependencies: ["MonitorMatchCore"], swiftSettings: testSettings),
        .testTarget(name: "MonitorMatchAppTests", dependencies: ["MonitorMatchApp", "MonitorMatchCore"], swiftSettings: testSettings),
    ]
)
