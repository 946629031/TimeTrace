import Foundation
import SQLite3
import TimeTraceCore

/// 导出给 AI 的数据包、以及把 AI 结果导回来的解析与写库。
func runAnalysisTests(_ t: TestHarness) {
    let zone = TimeZone(identifier: "Asia/Shanghai")!
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = zone
    let dayStart = calendar.date(from: DateComponents(year: 2026, month: 12, day: 13))!
    let range = DateInterval(start: dayStart, duration: 24 * 3600)

    func segment(_ app: String, _ bundle: String?, from: Double, to: Double) -> UsageSegmentRow {
        UsageSegmentRow(id: Int64(from), appName: app, bundleID: bundle,
                        startedAt: dayStart.addingTimeInterval(from),
                        endedAt: dayStart.addingTimeInterval(to),
                        durationSeconds: Int(to - from), isOpen: false)
    }

    func page(_ domain: String, from: Double, to: Double, category: PageCategory = .unknown) -> PageUsageRow {
        PageUsageRow(id: Int64(from), appUsageID: 1, url: "https://\(domain)/a",
                     title: "\(domain) 的标题", domain: domain,
                     startedAt: dayStart.addingTimeInterval(from),
                     endedAt: dayStart.addingTimeInterval(to),
                     durationSeconds: Int(to - from), isOpen: false, category: category)
    }

    // MARK: 导出

    t.test("导出: 片段/页面/自记按本地时刻写出, 跨日间隙裁到当天") {
        let gap = PageGapRecord(id: 1, appUsageID: 1,
                                startedAt: dayStart.addingTimeInterval(-600),
                                endedAt: dayStart.addingTimeInterval(600),
                                durationSeconds: 1200, reason: "unsupported-url",
                                createdAt: dayStart)
        let diary = DiaryEntryRecord(id: 1, startAt: dayStart.addingTimeInterval(3600),
                                     endAt: dayStart.addingTimeInterval(5400),
                                     label: "学习", createdAt: dayStart)
        let payload = AnalysisExportBuilder.build(
            day: dayStart,
            range: range,
            segments: [segment("Cursor", "com.todesktop.230313mzl4w4u92", from: 3600, to: 9000)],
            pages: [page("youtube.com", from: 3700, to: 4000, category: .entertainment)],
            gaps: [gap],
            diary: [diary],
            pageCategories: [:],
            appCategories: [:],
            now: dayStart.addingTimeInterval(24 * 3600),
            timeZone: zone
        )

        t.equal(payload.day, "2026-12-13", "本地日期")
        t.equal(payload.data.appUsage.count, 1)
        t.equal(payload.data.appUsage[0].start, "01:00:00", "本地时刻")
        t.equal(payload.data.appUsage[0].end, "02:30:00")
        t.equal(payload.data.appUsage[0].seconds, 5400)
        t.equal(payload.data.pageUsage.first?.start, "01:01:40")
        t.equal(payload.data.diary.first?.label, "学习")
        t.equal(payload.data.pageGap.count, 1)
        t.equal(payload.data.pageGap[0].start, "00:00:00", "跨日间隙从当天 0 点算起")
        t.equal(payload.data.pageGap[0].seconds, 600, "只算当天那 10 分钟")
        t.equal(payload.totals.recordedSeconds, 5400)
        t.equal(payload.timezone.contains("UTC+08:00"), true, "时区写在包里")
    }

    t.test("导出: 页面太多时只保留占时最久的, 并报出省略条数") {
        let pages = [page("a.com", from: 0, to: 10),
                     page("b.com", from: 10, to: 300),
                     page("c.com", from: 300, to: 320),
                     page("d.com", from: 320, to: 1400)]
        let payload = AnalysisExportBuilder.build(
            day: dayStart, range: range, segments: [], pages: pages, gaps: [], diary: [],
            pageCategories: [:], appCategories: [:], now: dayStart.addingTimeInterval(86400),
            timeZone: zone, pageLimit: 2
        )
        t.equal(payload.data.pageUsage.count, 2)
        t.equal(payload.totals.omittedPages, 2)
        t.equal(payload.data.pageUsage.map { $0.domain }, ["b.com", "d.com"], "留下占时最久的两条")
        t.equal(payload.data.pageUsage[0].start < payload.data.pageUsage[1].start, true, "仍按时间排序")
    }

    t.test("导出: 提示词里说清每张表和返回格式") {
        let prompt = AnalysisPrompt.text(day: "2026-12-13")
        for keyword in ["app_usage", "page_usage", "page_gap", "diary", "intervals",
                        "HH:mm", "category", "24:00", "confidence", "2026-12-13"] {
            t.expect(prompt.contains(keyword), "提示词缺 \(keyword)")
        }
        t.expect(prompt.contains("不要解释文字"), "要明确说只输出 JSON")
        t.expect(prompt.contains("不等于「没在用电脑」"), "要说清 page_gap 的含义")
    }

    t.test("导出 JSON: 键名是约定的 snake_case, 能被再解析") {
        let payload = AnalysisExportBuilder.build(
            day: dayStart, range: range,
            segments: [segment("Chrome", "com.google.Chrome", from: 0, to: 60)],
            pages: [], gaps: [], diary: [],
            pageCategories: [:], appCategories: [:],
            now: dayStart.addingTimeInterval(86400), timeZone: zone
        )
        let data = try payload.jsonData()
        let object = try JSONSerialization.jsonObject(with: data)
        let root = try t.unwrap(object as? [String: Any], "根节点不是对象")
        t.equal(root["format"] as? String, "timetrace-day-export")
        t.equal(root["format_version"] as? Int, 1)
        t.equal(root["day"] as? String, "2026-12-13")
        let dataBlock = try t.unwrap(root["data"] as? [String: Any], "缺 data")
        let apps = try t.unwrap(dataBlock["app_usage"] as? [[String: Any]], "缺 app_usage")
        t.equal(apps.first?["bundle_id"] as? String, "com.google.Chrome")
        t.equal(apps.first?["start"] as? String, "00:00:00")
        t.expect(root["prompt"] is String, "prompt 在文件里")
        t.expect(root["expected_output"] != nil, "expected_output 在文件里")
        t.equal(payload.suggestedFileName, "timetrace-2026-12-13.json")
    }

    // MARK: 导入解析

    t.test("导入: 四种时间写法都能认（HH:mm / HH:mm:ss / 24:00 / RFC3339）") {
        let json = """
        {"day":"2026-12-13","summary":"测试","intervals":[
          {"start":"01:00","end":"02:00","label":"A","category":"work"},
          {"start":"02:00:30","end":"03:00:00","label":"B","category":"study"},
          {"start":"23:00","end":"24:00","label":"C","category":"unknown"}
        ]}
        """
        let preview = try AnalysisImportParser.parse(text: json, timeZone: zone, calendar: calendar)
        t.equal(preview.intervals.count, 3)
        t.equal(preview.intervals[1].startAt, dayStart.addingTimeInterval(2 * 3600 + 30), "带秒")
        t.equal(preview.intervals[2].endAt, dayStart.addingTimeInterval(24 * 3600), "24:00 是当天结束")
        t.equal(preview.summary, "测试")
        t.equal(preview.intervals[0].category, .work)

        let iso = """
        {"day":"2026-12-13","intervals":[{"start":"2026-12-13T04:00:00+08:00","end":"2026-12-13T05:00:00+08:00","label":"D"}]}
        """
        let isoPreview = try AnalysisImportParser.parse(text: iso, timeZone: zone, calendar: calendar)
        t.equal(isoPreview.intervals[0].startAt, dayStart.addingTimeInterval(4 * 3600), "RFC3339 换算正确")
    }

    t.test("导入: 代码围栏、缺失 summary、中英文分类都能容忍") {
        let fenced = """
        ```json
        {"day":"2026-12-13","intervals":[
          {"start":"09:00","end":"10:00","label":"写代码","category":"工作"},
          {"start":"10:00","end":"11:00","label":"看视频","category":"entertainment"}
        ]}
        ```
        """
        let preview = try AnalysisImportParser.parse(text: fenced, timeZone: zone, calendar: calendar)
        t.equal(preview.intervals.count, 2, "围栏被剥掉")
        t.equal(preview.intervals[0].category, .work, "中文分类")
        t.equal(preview.summary, "", "summary 缺失不报错")
        t.equal(preview.warnings.isEmpty, true)
    }

    t.test("导入: 分类写错降级为未分类并给出警告; confidence 越界夹回") {
        let json = """
        {"day":"2026-12-13","intervals":[
          {"start":"09:00","end":"10:00","label":"A","category":"游戏","confidence":1.5},
          {"start":"10:00","end":"11:00","label":"B","category":"study","confidence":0.4}
        ]}
        """
        let preview = try AnalysisImportParser.parse(text: json, timeZone: zone, calendar: calendar)
        t.equal(preview.intervals[0].category, .unknown, "不认识的分类 → 未分类")
        t.equal(preview.intervals[0].confidence, 1.0, "1.5 夹到 1")
        t.equal(preview.intervals[1].confidence, 0.4)
        t.equal(preview.warnings.count, 2, "分类与置信度各一条警告")
    }

    t.test("导入: 重叠/超出当天/缺 day 都拒绝") {
        let overlap = """
        {"day":"2026-12-13","intervals":[
          {"start":"01:00","end":"03:00","label":"A"},
          {"start":"02:00","end":"04:00","label":"B"}
        ]}
        """
        do {
            _ = try AnalysisImportParser.parse(text: overlap, timeZone: zone, calendar: calendar)
            t.expect(false, "重叠应当被拒绝")
        } catch let error as AnalysisImportError {
            if case .overlap = error {} else { t.expect(false, "错误类型不对：\(error)") }
        }

        let beyond = """
        {"day":"2026-12-13","intervals":[{"start":"23:00","end":"2026-12-14T01:00:00+08:00","label":"A"}]}
        """
        do {
            _ = try AnalysisImportParser.parse(text: beyond, timeZone: zone, calendar: calendar)
            t.expect(false, "超出当天应当被拒绝")
        } catch let error as AnalysisImportError {
            if case .outOfDay = error {} else { t.expect(false, "错误类型不对：\(error)") }
        }

        do {
            _ = try AnalysisImportParser.parse(text: #"{"intervals":[{"start":"01:00","end":"02:00","label":"A"}]}"#,
                                               timeZone: zone, calendar: calendar)
            t.expect(false, "缺 day 应当被拒绝")
        } catch let error as AnalysisImportError {
            t.equal(error, .missingDay)
        }

        do {
            _ = try AnalysisImportParser.parse(text: "这不是 JSON", timeZone: zone, calendar: calendar)
            t.expect(false, "非 JSON 应当被拒绝")
        } catch let error as AnalysisImportError {
            t.equal(error, .notJSON)
        }
    }

    // MARK: 写库

    t.test("导入写库: 批次与时间段落库, 重复导入保留旧批次") {
        let db = try TimeTraceDatabase(path: ":memory:")
        let preview = try AnalysisImportParser.parse(text: """
        {"day":"2026-12-13","summary":"一天在写代码","highlights":["下午最专注"],
         "intervals":[
          {"start":"01:00","end":"02:00","label":"写导出功能","category":"work","confidence":0.9,"note":"Cursor"},
          {"start":"02:00","end":"02:30","label":"休息","category":"unknown"}
        ]}
        """, timeZone: zone, calendar: calendar)

        let firstRun = try db.insertAnalysisRun(day: preview.day, importedAt: dayStart.addingTimeInterval(7200),
                                                source: "粘贴", summary: preview.summary,
                                                highlights: preview.highlights, rawJSON: "{}",
                                                intervals: preview.intervals)
        var runs = try db.analysisRuns(day: "2026-12-13")
        t.equal(runs.count, 1)
        t.equal(runs[0].intervalCount, 2)
        t.equal(runs[0].summary, "一天在写代码")
        t.equal(runs[0].highlights, ["下午最专注"])

        let intervals = try db.analysisIntervals(runID: firstRun)
        t.equal(intervals.count, 2, "两段都写进去了")
        t.equal(intervals[0].label, "写导出功能")
        t.equal(intervals[0].category, .work)
        t.equal(intervals[0].confidence, 0.9)
        t.equal(intervals[0].note, "Cursor")
        t.equal(intervals[1].confidence, nil, "没给置信度就是空")
        t.equal(intervals[0].startAt, dayStart.addingTimeInterval(3600), "时间存成绝对时刻")

        _ = try db.insertAnalysisRun(day: preview.day, source: "第二次", summary: "",
                                     highlights: [], rawJSON: "{}", intervals: preview.intervals)
        runs = try db.analysisRuns(day: preview.day)
        t.equal(runs.count, 2, "同一天第二次导入是新批次")
        t.equal(try db.analysisIntervals(runID: firstRun).count, 2, "旧批次不受影响")
        t.equal(try db.analysisRuns(day: "2026-12-14").isEmpty, true, "别的日期查不到")
    }

    t.test("老库 v5 → v6: 自记不丢, 分析结果表可用") {
        let path = NSTemporaryDirectory() + "tt-v5-\(UUID().uuidString).sqlite3"
        var raw: OpaquePointer?
        t.equal(sqlite3_open(path, &raw), SQLITE_OK)
        let legacySQL = """
        CREATE TABLE app_usage (
          id INTEGER PRIMARY KEY AUTOINCREMENT, app_name TEXT NOT NULL, bundle_id TEXT,
          started_at TEXT NOT NULL, ended_at TEXT, duration_seconds INTEGER NOT NULL DEFAULT 0,
          created_at TEXT NOT NULL
        );
        CREATE TABLE page_usage (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          app_usage_id INTEGER, url TEXT NOT NULL, title TEXT, domain TEXT NOT NULL, host TEXT,
          started_at TEXT NOT NULL, ended_at TEXT, duration_seconds INTEGER NOT NULL DEFAULT 0,
          created_at TEXT NOT NULL, url_key TEXT
        );
        CREATE TABLE diary_entry (
          id INTEGER PRIMARY KEY AUTOINCREMENT, start_at TEXT NOT NULL, end_at TEXT NOT NULL,
          label TEXT NOT NULL, created_at TEXT NOT NULL
        );
        INSERT INTO diary_entry (start_at, end_at, label, created_at)
        VALUES ('2026-12-13T01:00:00.000Z', '2026-12-13T02:00:00.000Z', '老自记', '2026-12-13T01:00:00.000Z');
        PRAGMA user_version = 5;
        """
        t.equal(sqlite3_exec(raw, legacySQL, nil, nil, nil), SQLITE_OK)
        sqlite3_close(raw)

        let db = try TimeTraceDatabase(path: path)
        t.equal(try db.userVersion(), 6, "升到 v6")
        let diary = try db.diaryEntries(overlapping: DateInterval(start: dayStart, duration: 86400))
        t.equal(diary.count, 1, "v5 的自记不能丢")
        t.equal(diary.first?.label, "老自记")

        _ = try db.insertAnalysisRun(day: "2026-12-13", source: "迁移后", summary: "",
                                     highlights: [], rawJSON: "{}",
                                     intervals: [ParsedAnalysisInterval(
                                        startAt: dayStart, endAt: dayStart.addingTimeInterval(1800),
                                        label: "冒烟", category: .unknown, confidence: nil, note: nil)])
        t.equal(try db.analysisIntervals(runID: db.analysisRuns(day: "2026-12-13")[0].id).count, 1)
        try? FileManager.default.removeItem(atPath: path)
    }
}
