// swift-tools-version:5.10
import PackageDescription

// 说明：本机只装了 Command Line Tools，没有 Xcode，因此不能用 xcodebuild。
// 工程用 SPM 构建命令行可执行文件，再由 build.sh 组装成 TimeTrace.app。
// 详见 DECISIONS.md ADR-001。
let package = Package(
    name: "TimeTrace",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "TimeTrace", targets: ["TimeTrace"]),
        .executable(name: "TimeTraceNativeHost", targets: ["TimeTraceNativeHost"]),
        .library(name: "TimeTraceCore", targets: ["TimeTraceCore"])
    ],
    targets: [
        // 纯逻辑 + 持久化层，不依赖 AppKit，便于 swift test 直接测试。
        .target(
            name: "TimeTraceCore",
            path: "Sources/TimeTraceCore"
        ),
        // AppKit + SwiftUI 外壳。
        .executableTarget(
            name: "TimeTrace",
            dependencies: ["TimeTraceCore"],
            path: "Sources/TimeTrace"
        ),
        // Chrome Native Messaging host：由 Chrome 启动，转发标签页事件。
        .executableTarget(
            name: "TimeTraceNativeHost",
            dependencies: ["TimeTraceCore"],
            path: "Sources/TimeTraceNativeHost"
        ),
        // 自测执行器。本机 Command Line Tools 不带 XCTest（swift test 不可用），
        // 因此用普通可执行文件跑断言。见 AGENTS.md「测试」。
        .executableTarget(
            name: "TimeTraceSelfTest",
            dependencies: ["TimeTraceCore"],
            path: "Sources/TimeTraceSelfTest"
        )
    ]
)
