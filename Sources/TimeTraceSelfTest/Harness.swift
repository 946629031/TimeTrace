import Foundation
import TimeTraceCore

struct TestFailure: Error {
    let message: String
    let line: UInt
}

/// 极简断言执行器：不依赖 XCTest（本机 CLT 未附带）。
final class TestHarness {
    private(set) var passed = 0
    private(set) var failed = 0
    private var currentFailures = 0

    func test(_ name: String, _ body: () throws -> Void) {
        currentFailures = 0
        print("▶︎ \(name)")
        do {
            try body()
        } catch let failure as TestFailure {
            record(failure.message, line: failure.line)
        } catch {
            record("抛出未预期异常：\(error)", line: 0)
        }
        if currentFailures == 0 {
            passed += 1
            print("  PASS")
        } else {
            failed += 1
            print("  FAIL (\(currentFailures) 处断言失败)")
        }
    }

    func expect(_ condition: Bool, _ message: String = "断言失败", line: UInt = #line) {
        if !condition { record(message, line: line) }
    }

    func equal<T: Equatable>(_ actual: T, _ expected: T, _ message: String = "", line: UInt = #line) {
        if actual != expected {
            let prefix = message.isEmpty ? "" : "\(message) — "
            record("\(prefix)期望 \(expected)，实际 \(actual)", line: line)
        }
    }

    func close(_ actual: Double, _ expected: Double, accuracy: Double, _ message: String = "", line: UInt = #line) {
        if abs(actual - expected) > accuracy {
            let prefix = message.isEmpty ? "" : "\(message) — "
            record("\(prefix)期望 \(expected) ± \(accuracy)，实际 \(actual)", line: line)
        }
    }

    func unwrap<T>(_ value: T?, _ message: String = "解包失败", line: UInt = #line) throws -> T {
        guard let value else { throw TestFailure(message: message, line: line) }
        return value
    }

    func finish() -> Int32 {
        print("")
        print("总计：\(passed + failed) 个用例，通过 \(passed)，失败 \(failed)")
        return failed == 0 ? 0 : 1
    }

    private func record(_ message: String, line: UInt) {
        currentFailures += 1
        print("      ✗ \(message)\(line > 0 ? " (line \(line))" : "")")
    }
}

/// 可手动推进的假时钟：墙钟与单调时钟同步前进。
final class FakeClock: TimeSource {
    private(set) var now: Date
    private(set) var uptimeNanoseconds: UInt64

    init(now: Date = Date(timeIntervalSince1970: 1_700_000_000), uptime: UInt64 = 1_000_000_000) {
        self.now = now
        self.uptimeNanoseconds = uptime
    }

    func advance(_ seconds: TimeInterval) {
        now = now.addingTimeInterval(seconds)
        uptimeNanoseconds &+= UInt64(max(0, seconds) * 1_000_000_000)
    }

    /// 仅改墙钟，用于模拟系统时间被回拨（单调时钟不受影响）。
    func shiftWallClock(_ seconds: TimeInterval) {
        now = now.addingTimeInterval(seconds)
    }
}

let safari = AppIdentity(name: "Safari", bundleID: "com.apple.Safari")
let chrome = AppIdentity(name: "Google Chrome", bundleID: "com.google.Chrome")
let terminal = AppIdentity(name: "Terminal", bundleID: "com.apple.Terminal")
let selfApp = AppIdentity(name: "时迹", bundleID: "com.timetrace.TimeTrace")

func recentRange(now: Date, seconds: TimeInterval = 7200) -> DateInterval {
    DateInterval(start: now.addingTimeInterval(-seconds), duration: seconds * 2)
}

