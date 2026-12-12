import Foundation
import TimeTraceCore

/// 日志与支撑工具的用例。
/// 背景：单实例守卫会让第二个进程在退出前也写一行日志，两个进程各自的 FileHandle
/// 会按自己的偏移写同一个文件，出现半行乱码。改用 O_APPEND 后追加写是原子的。
func runSupportTests(_ h: TestHarness) {
    h.test("FileLogger：同一文件多实例交替写入，行不互相覆盖") {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("timetrace-log-test-\(UUID().uuidString)", isDirectory: true)
        let url = dir.appendingPathComponent("timetrace.log")
        defer { try? FileManager.default.removeItem(at: dir) }

        let first = try h.unwrap(FileLogger(fileURL: url), "第一个 logger 创建失败")
        let second = try h.unwrap(FileLogger(fileURL: url), "第二个 logger 创建失败")

        var expected: Set<String> = []
        for index in 0..<4 {
            first.log("first-\(index)")
            second.log("second-\(index)")
            expected.insert("first-\(index)")
            expected.insert("second-\(index)")
        }
        first.close()
        second.close()

        let text = try h.unwrap(
            try? String(contentsOf: url, encoding: .utf8),
            "读取日志失败"
        )
        let messages = text.split(separator: "\n").compactMap { line -> String? in
            guard let range = line.range(of: "] ", options: .backwards) else { return nil }
            return String(line[range.upperBound...])
        }
        h.equal(messages.count, 8, "完整行数")
        h.equal(Set(messages), expected, "日志内容")
    }

    h.test("记录策略: Finder 不再记录, 中英文名称也能挡住") {
        h.expect(!AppPolicy.shouldRecord(AppIdentity(name: "访达", bundleID: "com.apple.finder")),
                 "带 bundle id 的 Finder 应被忽略")
        h.expect(!AppPolicy.shouldRecord(AppIdentity(name: "访达", bundleID: nil)),
                 "中文名称回退也应忽略")
        h.expect(!AppPolicy.shouldRecord(AppIdentity(name: "Finder", bundleID: nil)),
                 "英文名称回退也应忽略")
        h.expect(AppPolicy.shouldRecord(safari), "普通应用照常记录")
        h.expect(!AppPolicy.shouldRecord(selfApp), "时迹自身仍不记录")
        h.expect(!AppPolicy.shouldRecord(AppIdentity(name: "Dock", bundleID: "com.apple.dock")),
                 "系统 UI 仍不记录")
    }
}
