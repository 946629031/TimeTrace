import Foundation
import SQLite3
import TimeTraceCore

// MARK: - 测试辅助

private final class TabGate {
    var chromeForeground = true
    var segmentEnd: Date?
    var appUsageID: Int64? = 42
}

private func makeTabMonitor(_ t: TestHarness) throws -> (TabMonitor, TimeTraceDatabase, FakeClock, TabGate) {
    let db = try TimeTraceDatabase(path: ":memory:")
    let clock = FakeClock()
    let gate = TabGate()
    let monitor = TabMonitor(database: db, clock: clock)
    monitor.isChromeForeground = { gate.chromeForeground }
    monitor.chromeSegmentEnd = { gate.segmentEnd }
    monitor.currentAppUsageID = { gate.appUsageID }
    return (monitor, db, clock, gate)
}

private func tabEvent(_ kind: TabEvent.Kind,
                      tabId: Int,
                      windowId: Int = 1,
                      url: String,
                      title: String? = "标题",
                      at date: Date) -> TabEvent {
    TabEvent(type: kind, tabId: tabId, windowId: windowId,
             url: url, title: title, domain: "", ts: date)
}

func runChromeProtocolTests(_ t: TestHarness) {
    t.test("固定扩展 ID 与 origin 校验") {
        t.equal(ChromeIntegration.extensionID.count, 32)
        t.expect(ChromeIntegration.isAllowedOrigin(ChromeIntegration.extensionOrigin), "标准 origin 应通过")
        t.expect(ChromeIntegration.isAllowedOrigin("chrome-extension://\(ChromeIntegration.extensionID)"), "无末尾斜杠应通过")
        t.expect(!ChromeIntegration.isAllowedOrigin("chrome-extension://aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa/"), "其他扩展应拒绝")
        t.expect(!ChromeIntegration.isAllowedOrigin(""), "空 origin 应拒绝")
        t.expect(!ChromeIntegration.isAllowedOrigin(ChromeIntegration.extensionOrigin + "extra"), "带多余路径应拒绝")
    }

    t.test("Native Messaging 长度头为 4 字节 little-endian") {
        t.equal([UInt8](NativeMessaging.lengthHeader(258)), [0x02, 0x01, 0x00, 0x00])
        t.equal([UInt8](NativeMessaging.lengthHeader(1)), [0x01, 0x00, 0x00, 0x00])
        let parsed = try NativeMessaging.parseLength(NativeMessaging.lengthHeader(258))
        t.equal(parsed, 258)
    }

    t.test("Native Messaging 编码/解码往返与边界") {
        let event = tabEvent(.tabActivated, tabId: 7, url: "https://www.example.com/a", at: Date(timeIntervalSince1970: 1_700_000_000.123))
        let payload = try JSONEncoder().encode(event)
        let frame = try NativeMessaging.encode(payload, maxBytes: NativeMessaging.maxChromeToHostBytes)
        t.equal(frame.count, payload.count + 4)
        let decodedPayload = try NativeMessaging.payload(fromFrame: frame)
        let decoded = try TabEvent.decode(from: decodedPayload)
        t.equal(decoded, event)

        // 0 长度
        do {
            _ = try NativeMessaging.parseLength(Data([0, 0, 0, 0]))
            t.expect(false, "0 长度应被拒绝")
        } catch {
            t.expect(error is NativeMessagingError, "0 长度应抛 NativeMessagingError")
        }

        // 超过 Chrome → host 64MB
        do {
            _ = try NativeMessaging.parseLength(Data([0x01, 0x00, 0x00, 0x04]))
            t.expect(false, ">64MB 应被拒绝")
        } catch {
            t.equal(error as? NativeMessagingError, .invalidLength(0x0400_0001))
        }

        // 头部不足
        do {
            _ = try NativeMessaging.parseLength(Data([1, 2]))
            t.expect(false, "短头部应被拒绝")
        } catch {
            t.equal(error as? NativeMessagingError, .headerTooShort(2))
        }

        // 消息体截断
        do {
            var truncated = NativeMessaging.lengthHeader(10)
            truncated.append(Data([1, 2, 3]))
            _ = try NativeMessaging.payload(fromFrame: truncated)
            t.expect(false, "截断消息体应被拒绝")
        } catch {
            t.equal(error as? NativeMessagingError, .truncatedPayload(expected: 10, actual: 3))
        }

        // host → Chrome 上限 1MB
        do {
            _ = try NativeMessaging.encode(Data(repeating: 0x41, count: NativeMessaging.maxHostToChromeBytes + 1))
            t.expect(false, "host→Chrome 超过 1MB 应被拒绝")
        } catch {
            t.equal(error as? NativeMessagingError, .payloadTooLarge(NativeMessaging.maxHostToChromeBytes + 1))
        }
    }

    t.test("TabEvent JSON 字段与非法输入") {
        let json = """
        {"type":"tab-activated","tabId":3,"windowId":2,"url":"https://www.example.com/x","title":"示例","domain":"example.com","ts":"2026-12-12T10:00:00.123Z"}
        """
        let event = try TabEvent.decode(from: Data(json.utf8))
        t.equal(event.type, .tabActivated)
        t.equal(event.tabId, 3)
        t.equal(event.windowId, 2)
        t.equal(event.url, "https://www.example.com/x")
        t.equal(event.title, "示例")
        t.equal(event.domain, "example.com")

        // 未知类型
        let unknown = """
        {"type":"bogus","tabId":3,"windowId":2,"url":"https://example.com","ts":"2026-12-12T10:00:00Z"}
        """
        do {
            _ = try TabEvent.decode(from: Data(unknown.utf8))
            t.expect(false, "未知 type 应解码失败")
        } catch {}

        // 缺少 ts
        let noTS = """
        {"type":"tab-activated","tabId":3,"windowId":2,"url":"https://example.com"}
        """
        do {
            _ = try TabEvent.decode(from: Data(noTS.utf8))
            t.expect(false, "缺少 ts 应解码失败")
        } catch {}

        // 超长 URL
        let longURL = "https://example.com/" + String(repeating: "a", count: TabEvent.maxURLLength)
        let overlong = """
        {"type":"tab-activated","tabId":3,"windowId":2,"url":"\(longURL)","ts":"2026-12-12T10:00:00Z"}
        """
        do {
            _ = try TabEvent.decode(from: Data(overlong.utf8))
            t.expect(false, "超长 URL 应校验失败")
        } catch {}

        // 窗口失焦允许 tabId = -1（Chrome 的 WINDOW_ID_NONE）
        let blur = """
        {"type":"window-blur","tabId":-1,"windowId":-1,"ts":"2026-12-12T10:00:00Z"}
        """
        let blurEvent = try TabEvent.decode(from: Data(blur.utf8))
        t.equal(blurEvent.type, .windowBlur)
    }

    t.test("域名归一：小写、去末尾点、去 www、只接受 http/https") {
        let url = try t.unwrap(URL(string: "https://WWW.Example.COM./Path"))
        let page = try t.unwrap(DomainNormalizer.page(from: url))
        t.equal(page.host, "www.example.com")
        t.equal(page.domain, "example.com")

        let sub = try t.unwrap(DomainNormalizer.page(from: URL(string: "https://sub.www.example.com/a")!))
        t.equal(sub.domain, "sub.www.example.com", "只去掉最前面的 www.")

        t.expect(DomainNormalizer.page(from: URL(string: "chrome://settings")!) == nil, "chrome:// 不应进入网站排行")
        t.expect(DomainNormalizer.page(from: URL(string: "file:///tmp/a.html")!) == nil, "file:// 不应进入网站排行")
        t.expect(DomainNormalizer.page(from: URL(string: "https:///nohost")!) == nil, "无 host 不应进入网站排行")

        let event = tabEvent(.tabUpdated, tabId: 1, url: "https://www.example.com/a", at: Date())
        t.equal(event.page().page?.domain, "example.com")
        t.equal(event.page().unsupportedReason, nil)

        let unsupported = tabEvent(.tabUpdated, tabId: 1, url: "chrome://extensions", at: Date())
        t.equal(unsupported.page().unsupportedReason, PageGapReason.unsupportedURL.rawValue)
    }
}

func runTabMonitorTests(_ t: TestHarness) {
    t.test("标签页去重：同一页面重复上报不拆段，标题更新不算新段") {
        let (monitor, db, clock, _) = try makeTabMonitor(t)
        let start = clock.now
        monitor.handle(tabEvent(.startup, tabId: 1, url: "https://www.example.com/a", title: "旧标题", at: start))
        clock.advance(5)
        monitor.handle(tabEvent(.tabUpdated, tabId: 1, url: "https://www.example.com/a", title: "新标题", at: clock.now))
        clock.advance(5)
        monitor.shutdown()

        let pages = try db.pages(overlapping: recentRange(now: clock.now))
        t.equal(pages.count, 1)
        t.equal(pages.first?.title, "新标题")
        t.equal(pages.first?.durationSeconds, 10)
        t.equal(pages.first?.appUsageID, 42)
        t.equal(pages.first?.domain, "example.com")
    }

    t.test("切换标签页：上一段按事件时间封口，新段开始") {
        let (monitor, db, clock, _) = try makeTabMonitor(t)
        monitor.handle(tabEvent(.startup, tabId: 1, url: "https://a.example.com/1", at: clock.now))
        clock.advance(3)
        monitor.handle(tabEvent(.tabActivated, tabId: 2, url: "https://b.example.org/2", at: clock.now))
        clock.advance(2)
        monitor.handle(tabEvent(.tabActivated, tabId: 3, url: "https://c.example.net/3", at: clock.now))
        clock.advance(2)
        monitor.shutdown()

        let pages = try db.pages(overlapping: recentRange(now: clock.now))
        t.equal(pages.count, 3)
        t.equal(pages.map(\.domain), ["a.example.com", "b.example.org", "c.example.net"])
        t.equal(pages.map(\.durationSeconds), [3, 2, 2])
        t.expect(pages[0].endedAt != nil && pages[1].endedAt != nil, "前两段应封口")
    }

    t.test("Chrome 非前台不计时，回到前台后从当前时刻继续") {
        let (monitor, db, clock, gate) = try makeTabMonitor(t)
        gate.chromeForeground = false
        monitor.handle(tabEvent(.tabActivated, tabId: 1, url: "https://www.example.com/a", at: clock.now))
        clock.advance(10)
        monitor.contextDidChange()
        t.equal(try db.pageCount(), 0, "非前台期间不得写页面")

        gate.chromeForeground = true
        gate.segmentEnd = nil
        monitor.contextDidChange()
        clock.advance(4)
        monitor.shutdown()
        let pages = try db.pages(overlapping: recentRange(now: clock.now))
        t.equal(pages.count, 1)
        t.equal(pages.first?.durationSeconds, 4)
    }

    t.test("进入闲置：标签页按引擎给出的回溯时间封口") {
        let (monitor, db, clock, gate) = try makeTabMonitor(t)
        monitor.handle(tabEvent(.startup, tabId: 1, url: "https://www.example.com/a", at: clock.now))
        clock.advance(230)
        // 引擎在 now - 200 处封口 Chrome，标签页必须对齐同一结束点。
        gate.chromeForeground = false
        gate.segmentEnd = clock.now.addingTimeInterval(-200)
        monitor.contextDidChange()

        let pages = try db.pages(overlapping: recentRange(now: clock.now))
        t.equal(pages.count, 1)
        t.equal(pages.first?.endedAt, clock.now.addingTimeInterval(-200))
        t.equal(pages.first?.durationSeconds, 30)
        monitor.shutdown()
    }

    t.test("Chrome 窗口失焦再聚焦：同 URL 接续成一段，空隙计入") {
        let (monitor, db, clock, _) = try makeTabMonitor(t)
        monitor.handle(tabEvent(.startup, tabId: 1, url: "https://www.example.com/a", at: clock.now))
        clock.advance(3)
        monitor.handle(tabEvent(.windowBlur, tabId: 1, url: "https://www.example.com/a", at: clock.now))
        clock.advance(5)
        monitor.contextDidChange()
        t.equal(try db.openPages().count, 0, "失焦期间不应有进行中页面")

        monitor.handle(tabEvent(.windowFocus, tabId: 1, url: "https://www.example.com/a", at: clock.now))
        clock.advance(2)
        monitor.shutdown()
        let pages = try db.pages(overlapping: recentRange(now: clock.now))
        t.equal(pages.count, 1, "5 秒空隙 + 同 URL，应接续而不是新开一段")
        t.equal(pages.map(\.durationSeconds), [10], "3 + 5 秒空隙 + 2")
    }

    t.test("非网页页面记为间隙，切回网页后间隙封口") {
        let (monitor, db, clock, _) = try makeTabMonitor(t)
        monitor.handle(tabEvent(.startup, tabId: 1, url: "chrome://settings", at: clock.now))
        clock.advance(4)
        monitor.handle(tabEvent(.tabUpdated, tabId: 1, url: "https://www.example.com/a", at: clock.now))
        clock.advance(3)
        monitor.shutdown()

        let pages = try db.pages(overlapping: recentRange(now: clock.now))
        let gaps = try db.gaps(overlapping: recentRange(now: clock.now))
        t.equal(pages.count, 1)
        t.equal(pages.first?.durationSeconds, 3)
        t.equal(gaps.count, 1)
        t.equal(gaps.first?.reason, PageGapReason.unsupportedURL.rawValue)
        t.equal(gaps.first?.durationSeconds, 4)
        t.equal(gaps.first?.appUsageID, 42)
    }

    t.test("扩展未上报：Chrome 前台但没有标签页事件时记间隙") {
        let (monitor, db, clock, _) = try makeTabMonitor(t)
        monitor.contextDidChange()
        clock.advance(6)
        monitor.handle(tabEvent(.startup, tabId: 1, url: "https://www.example.com/a", at: clock.now))
        clock.advance(2)
        monitor.shutdown()

        let gaps = try db.gaps(overlapping: recentRange(now: clock.now))
        t.equal(gaps.count, 1)
        t.equal(gaps.first?.reason, PageGapReason.noTabEvent.rawValue)
        t.equal(gaps.first?.durationSeconds, 6)
    }

    t.test("快速切标签页产生的 <1 秒页面不落库") {
        let (monitor, db, clock, _) = try makeTabMonitor(t)
        monitor.handle(tabEvent(.startup, tabId: 1, url: "https://a.example.com/1", at: clock.now))
        clock.advance(0.3)
        monitor.handle(tabEvent(.tabActivated, tabId: 2, url: "https://b.example.com/2", at: clock.now))
        clock.advance(3)
        monitor.shutdown()

        let pages = try db.pages(overlapping: recentRange(now: clock.now))
        t.equal(pages.count, 1)
        t.equal(pages.first?.domain, "b.example.com")
        t.equal(pages.first?.durationSeconds, 3)
    }

    t.test("启动时按心跳封口未结束的页面与间隙") {
        let db = try TimeTraceDatabase(path: ":memory:")
        let clock = FakeClock()
        let start = clock.now
        _ = try db.insertOpenPage(appUsageID: nil, url: "https://a.example.com/1",
                                  title: "A", domain: "a.example.com", host: "a.example.com", startedAt: start)
        _ = try db.insertOpenGap(appUsageID: nil, startedAt: start.addingTimeInterval(1),
                                 reason: PageGapReason.noTabEvent.rawValue)
        try db.setMeta("heartbeat_at", Timestamp.string(from: start.addingTimeInterval(5)))

        let monitor = TabMonitor(database: db, clock: clock)
        monitor.sealOrphanedSegments(now: start.addingTimeInterval(100))

        let pages = try db.pages(overlapping: recentRange(now: clock.now))
        let gaps = try db.gaps(overlapping: recentRange(now: clock.now))
        t.equal(pages.first?.endedAt, start.addingTimeInterval(5))
        t.equal(pages.first?.durationSeconds, 5)
        t.equal(gaps.first?.endedAt, start.addingTimeInterval(5))
        t.equal(gaps.first?.durationSeconds, 4)
    }

    t.test("引擎上下文变化回调与最后封口信息") {
        let db = try TimeTraceDatabase(path: ":memory:")
        let clock = FakeClock()
        let engine = MonitorEngine(database: db, clock: clock)
        let chrome = AppIdentity(name: "Google Chrome", bundleID: "com.google.Chrome")
        var changes = 0
        engine.onContextChange = { changes += 1 }
        engine.bootstrap(frontmost: chrome, idleSeconds: 0)
        t.expect(changes > 0, "bootstrap 应触发上下文变化")
        t.expect(engine.isRecordingChrome, "Chrome 前台应允许记录")
        t.equal(engine.currentSegmentID, try db.openSegments().first?.id)

        clock.advance(230)
        engine.tick(idleSeconds: 200)
        t.equal(engine.status, .idle)
        let last = try t.unwrap(engine.lastClosedSegment)
        t.expect(ChromeIntegration.isChrome(last.app), "最后封口应是 Chrome")
        t.equal(last.endedAt, clock.now.addingTimeInterval(-200))
        t.equal(last.durationSeconds, 30)
        engine.shutdown()
    }

    // MARK: 写入时接续（相邻同 URL 标签页段合并）

    t.test("接续：同 URL 标签页短暂中断后只留一行，空隙计入") {
        let (monitor, db, clock, gate) = try makeTabMonitor(t)
        let url = "https://example.com/a"
        monitor.handle(tabEvent(.tabActivated, tabId: 1, url: url, at: clock.now))
        let firstID = try t.unwrap(try db.openPages().first?.id)

        clock.advance(10)
        gate.chromeForeground = false
        monitor.contextDidChange()           // 切走 Chrome，标签页封口
        clock.advance(4)
        gate.chromeForeground = true
        monitor.handle(tabEvent(.tabActivated, tabId: 1, url: url, at: clock.now))

        t.equal(try db.pageCount(), 1, "同 URL 应接续")
        t.equal(try db.openPages().first?.id, firstID, "应沿用同一行")
        clock.advance(3)
        monitor.shutdown()

        let pages = try db.pages(overlapping: recentRange(now: clock.now))
        t.equal(pages.count, 1)
        t.equal(pages.first?.durationSeconds, 17, "10 + 4 秒空隙 + 3 秒")
    }

    t.test("不接续：回来时已是另一个 URL") {
        let (monitor, db, clock, gate) = try makeTabMonitor(t)
        monitor.handle(tabEvent(.tabActivated, tabId: 1, url: "https://example.com/a", at: clock.now))
        clock.advance(10)
        gate.chromeForeground = false
        monitor.contextDidChange()
        clock.advance(4)
        gate.chromeForeground = true
        monitor.handle(tabEvent(.tabActivated, tabId: 2, url: "https://example.com/b", at: clock.now))
        clock.advance(2)                     // 新段要活过 <1s 噪声过滤
        monitor.shutdown()

        t.equal(try db.pageCount(), 2, "URL 不同不应合并")
    }

    t.test("不接续：中间出现过 page_gap") {
        let (monitor, db, clock, gate) = try makeTabMonitor(t)
        let url = "https://example.com/a"
        monitor.handle(tabEvent(.tabActivated, tabId: 1, url: url, at: clock.now))
        clock.advance(10)
        gate.chromeForeground = false
        monitor.contextDidChange()

        // 回到 Chrome 但先落到不支持统计的页面（chrome://），产生 page_gap。
        clock.advance(4)
        gate.chromeForeground = true
        monitor.handle(tabEvent(.tabActivated, tabId: 2, url: "chrome://settings", at: clock.now))
        t.expect(try db.gaps(overlapping: recentRange(now: clock.now)).count > 0, "应有 page_gap")
        clock.advance(3)
        monitor.handle(tabEvent(.tabActivated, tabId: 1, url: url, at: clock.now))
        clock.advance(2)                     // 新段要活过 <1s 噪声过滤
        monitor.shutdown()

        t.equal(try db.pageCount(), 2, "跨过 page_gap 不能接续，否则时间重复计数")
    }
}

func runPageDatabaseTests(_ t: TestHarness) {
    t.test("page_usage 插入/封口/标题更新/重叠查询") {
        let db = try TimeTraceDatabase(path: ":memory:")
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let id = try db.insertOpenPage(appUsageID: nil, url: "https://www.example.com/a", title: "A",
                                       domain: "example.com", host: "www.example.com", startedAt: start)
        t.equal(try db.openPages().count, 1)
        try db.closePage(id: id, endedAt: start.addingTimeInterval(12), durationSeconds: 12)

        let rows = try db.pages(overlapping: DateInterval(start: start.addingTimeInterval(-1), duration: 60))
        t.equal(rows.count, 1)
        t.equal(rows.first?.durationSeconds, 12)
        t.equal(rows.first?.host, "www.example.com")

        try db.updatePageTitle(id: id, title: "B")
        t.equal(try db.pages(overlapping: DateInterval(start: start.addingTimeInterval(-1), duration: 60)).first?.title, "B")

        // 区间外不返回
        t.equal(try db.pages(overlapping: DateInterval(start: start.addingTimeInterval(100), duration: 60)).count, 0)

        try db.deletePage(id: id)
        t.equal(try db.pageCount(), 0)
    }

    t.test("page_gap 插入/封口/查询") {
        let db = try TimeTraceDatabase(path: ":memory:")
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let id = try db.insertOpenGap(appUsageID: 9, startedAt: start, reason: PageGapReason.noTabEvent.rawValue)
        try db.closeGap(id: id, endedAt: start.addingTimeInterval(8), durationSeconds: 8)
        let gaps = try db.gaps(overlapping: DateInterval(start: start.addingTimeInterval(-1), duration: 60))
        t.equal(gaps.count, 1)
        t.equal(gaps.first?.durationSeconds, 8)
        t.equal(gaps.first?.appUsageID, 9)
        t.equal(gaps.first?.reason, PageGapReason.noTabEvent.rawValue)
    }

    t.test("老库（user_version=1）升级到 v2：旧记录仍在，新表可用") {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("timetrace-migrate-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let path = directory.appendingPathComponent("timetrace.sqlite3").path

        // 手工造一个 Phase 1 库（user_version=1，只有三张旧表）。
        var raw: OpaquePointer?
        t.equal(sqlite3_open(path, &raw), SQLITE_OK)
        let legacySQL = """
        CREATE TABLE app_usage (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          app_name TEXT NOT NULL,
          bundle_id TEXT,
          started_at TEXT NOT NULL,
          ended_at TEXT,
          duration_seconds INTEGER NOT NULL DEFAULT 0,
          created_at TEXT NOT NULL
        );
        CREATE INDEX idx_app_usage_started_at ON app_usage(started_at);
        CREATE TABLE monitor_session (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          started_at TEXT NOT NULL,
          ended_at TEXT,
          paused_seconds INTEGER NOT NULL DEFAULT 0,
          note TEXT
        );
        CREATE TABLE meta (key TEXT PRIMARY KEY, value TEXT NOT NULL);
        INSERT INTO app_usage (app_name, bundle_id, started_at, ended_at, duration_seconds, created_at)
        VALUES ('Safari', 'com.apple.Safari', '2026-12-11T10:00:00.000Z', '2026-12-11T10:05:00.000Z', 300, '2026-12-11T10:05:00.000Z');
        PRAGMA user_version = 1;
        """
        t.equal(sqlite3_exec(raw, legacySQL, nil, nil, nil), SQLITE_OK)
        sqlite3_close(raw)

        let db = try TimeTraceDatabase(path: path)
        t.equal(try db.userVersion(), TimeTraceDatabase.schemaVersion)
        let legacyStart = try t.unwrap(Timestamp.date(from: "2026-12-11T09:00:00.000Z"))
        let records = try db.records(overlapping: DateInterval(
            start: legacyStart,
            duration: 2 * 24 * 3600
        ))
        t.equal(records.count, 1, "老记录不得丢失")
        t.equal(records.first?.appName, "Safari")
        t.equal(records.first?.durationSeconds, 300)

        // 新表可写
        _ = try db.insertOpenPage(appUsageID: records.first?.id, url: "https://example.com/",
                                  title: "Example", domain: "example.com", host: "example.com", startedAt: Date())
        t.equal(try db.pageCount(), 1)
        t.equal(try db.insertOpenGap(appUsageID: nil, startedAt: Date(), reason: PageGapReason.noTabEvent.rawValue) > 0, true)
    }

    t.test("全新库直接到最新 schema 版本，且重复打开不重复迁移") {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("timetrace-fresh-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let path = directory.appendingPathComponent("timetrace.sqlite3").path

        do {
            let db = try TimeTraceDatabase(path: path)
            t.equal(try db.userVersion(), TimeTraceDatabase.schemaVersion)
        }
        let reopened = try TimeTraceDatabase(path: path)
        t.equal(try reopened.userVersion(), TimeTraceDatabase.schemaVersion)
        t.equal(try reopened.pageCount(), 0)
    }
}

func runPageStatisticsTests(_ t: TestHarness) {
    func page(id: Int64, domain: String, url: String, title: String, start: Date, end: Date) -> PageUsageRecord {
        PageUsageRecord(id: id, appUsageID: 1, url: url, title: title, domain: domain,
                        host: domain, startedAt: start, endedAt: end,
                        durationSeconds: Int(end.timeIntervalSince(start)), createdAt: start)
    }
    func gap(id: Int64, start: Date, end: Date, reason: PageGapReason) -> PageGapRecord {
        PageGapRecord(id: id, appUsageID: 1, startedAt: start, endedAt: end,
                      durationSeconds: Int(end.timeIntervalSince(start)),
                      reason: reason.rawValue, createdAt: start)
    }
    func chromeRecord(id: Int64, start: Date, end: Date) -> AppUsageRecord {
        AppUsageRecord(id: id, appName: "Google Chrome", bundleID: "com.google.Chrome",
                       startedAt: start, endedAt: end,
                       durationSeconds: Int(end.timeIntervalSince(start)), createdAt: start)
    }

    t.test("按 domain 聚合并按 Chrome 总时长算占比") {
        let base = Date(timeIntervalSince1970: 1_700_000_000)
        let pages = [
            page(id: 1, domain: "example.com", url: "https://example.com/a", title: "A",
                 start: base, end: base.addingTimeInterval(100)),
            page(id: 2, domain: "example.com", url: "https://example.com/b", title: "B",
                 start: base.addingTimeInterval(100), end: base.addingTimeInterval(150)),
            page(id: 3, domain: "other.org", url: "https://other.org/c", title: "C",
                 start: base.addingTimeInterval(150), end: base.addingTimeInterval(180))
        ]
        let gaps = [gap(id: 1, start: base.addingTimeInterval(180), end: base.addingTimeInterval(200),
                        reason: .noTabEvent)]
        let chrome = [chromeRecord(id: 1, start: base, end: base.addingTimeInterval(200))]
        let range = DateInterval(start: base.addingTimeInterval(-10), duration: 400)
        let summary = PageStatistics.summary(pages: pages, gaps: gaps, chromeRecords: chrome,
                                             range: range, now: base.addingTimeInterval(200))

        t.equal(summary.chromeSeconds, 200)
        t.equal(summary.pageSeconds, 180)
        t.equal(summary.gapSeconds, 20)
        t.equal(summary.unclassifiedSeconds, 0)
        t.equal(summary.domains.count, 2)
        t.equal(summary.domains[0].domain, "example.com")
        t.equal(summary.domains[0].seconds, 150)
        t.close(summary.domains[0].fraction, 0.75, accuracy: 0.0001)
        t.equal(summary.domains[0].topTitle, "A")
        t.close(summary.domains[1].fraction, 0.15, accuracy: 0.0001)
        t.equal(summary.topPages.first?.title, "A")
        // displayName 随界面语言走, 这里钉住中文再断言 (ADR-034)。
        L10n.language = .zh
        t.equal(summary.gaps.first?.displayName, "扩展未上报")
    }

    t.test("Chrome 总时长与页面之和的差额可解释为未归类") {
        let base = Date(timeIntervalSince1970: 1_700_000_000)
        let pages = [page(id: 1, domain: "example.com", url: "https://example.com/a", title: "A",
                          start: base, end: base.addingTimeInterval(100))]
        let gaps = [gap(id: 1, start: base.addingTimeInterval(100), end: base.addingTimeInterval(120),
                        reason: .unsupportedURL)]
        let chrome = [chromeRecord(id: 1, start: base, end: base.addingTimeInterval(300))]
        let range = DateInterval(start: base, duration: 1000)
        let summary = PageStatistics.summary(pages: pages, gaps: gaps, chromeRecords: chrome,
                                             range: range, now: base.addingTimeInterval(300))
        t.equal(summary.chromeSeconds, 300)
        t.equal(summary.pageSeconds, 100)
        t.equal(summary.gapSeconds, 20)
        t.equal(summary.unclassifiedSeconds, 180)
        t.equal(summary.pageSeconds + summary.gapSeconds + summary.unclassifiedSeconds, summary.chromeSeconds)
    }

    t.test("页面记录按本地日界裁剪") {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        let day1 = calendar.date(from: DateComponents(year: 2026, month: 12, day: 11, hour: 23, minute: 59))!
        let day2 = calendar.date(from: DateComponents(year: 2026, month: 12, day: 12, hour: 0, minute: 1))!
        let pages = [page(id: 1, domain: "example.com", url: "https://example.com/a", title: "A",
                          start: day1, end: day2)]
        let range1 = UsageStatistics.dayRange(containing: day1, calendar: calendar)
        let range2 = UsageStatistics.dayRange(containing: day2, calendar: calendar)
        let summary1 = PageStatistics.summary(pages: pages, gaps: [], chromeRecords: [],
                                              range: range1, now: day2)
        let summary2 = PageStatistics.summary(pages: pages, gaps: [], chromeRecords: [],
                                              range: range2, now: day2)
        // 每个日界裁剪 60 秒，两日之和等于原记录 120 秒。
        t.equal(summary1.pageSeconds, 60)
        t.equal(summary2.pageSeconds, 60)
        t.equal(summary1.pageSeconds + summary2.pageSeconds, 120)
        t.equal(summary1.pages.first?.startedAt, range1.end.addingTimeInterval(-60))
    }

    t.test("分类按 URL 聚合: 四个分类之和 == 页面时长, 域名取占时最久那类") {
        let base = Date(timeIntervalSince1970: 1_700_000_000)
        let pages = [
            page(id: 1, domain: "youtube.com", url: "https://youtube.com/watch?v=study", title: "课程",
                 start: base, end: base.addingTimeInterval(60)),
            page(id: 2, domain: "youtube.com", url: "https://youtube.com/watch?v=fun", title: "综艺",
                 start: base.addingTimeInterval(60), end: base.addingTimeInterval(80)),
            page(id: 3, domain: "github.com", url: "https://github.com/a/b", title: "PR",
                 start: base.addingTimeInterval(80), end: base.addingTimeInterval(130))
        ]
        let categories: [String: PageCategoryEntry] = [
            PageURLKey.normalize("https://youtube.com/watch?v=study"):
                PageCategoryEntry(category: .study, source: CategorySource.agent, updatedAt: base),
            PageURLKey.normalize("https://youtube.com/watch?v=fun"):
                PageCategoryEntry(category: .entertainment, source: CategorySource.user, updatedAt: base),
            PageURLKey.normalize("https://github.com/a/b"):
                PageCategoryEntry(category: .work, source: CategorySource.agent, updatedAt: base)
        ]
        let range = DateInterval(start: base, duration: 1000)
        let summary = PageStatistics.summary(pages: pages, gaps: [], chromeRecords: [],
                                             categories: categories, range: range,
                                             now: base.addingTimeInterval(130))

        t.equal(summary.pageSeconds, 130)
        t.equal(summary.seconds(in: .study), 60)
        t.equal(summary.seconds(in: .work), 50)
        t.equal(summary.seconds(in: .entertainment), 20)
        t.equal(summary.seconds(in: .unknown), 0)
        t.equal(summary.classifiedSeconds, 130)
        // 同一域名下学习 60s > 娱乐 20s, 域名标签取学习。
        t.equal(summary.domains.first { $0.domain == "youtube.com" }?.category, .study)
        t.equal(summary.pages.first { $0.id == 3 }?.category, .work)
    }

    t.test("没打标的页面算未分类, 分类之和仍等于页面时长") {
        let base = Date(timeIntervalSince1970: 1_700_000_000)
        let pages = [page(id: 1, domain: "example.com", url: "https://example.com/a", title: "A",
                          start: base, end: base.addingTimeInterval(40))]
        let range = DateInterval(start: base, duration: 1000)
        let summary = PageStatistics.summary(pages: pages, gaps: [], chromeRecords: [],
                                             range: range, now: base.addingTimeInterval(40))

        t.equal(summary.seconds(in: .unknown), 40)
        t.equal(summary.classifiedSeconds, 0)
        t.equal(PageCategory.allCases.reduce(0) { $0 + summary.seconds(in: $1) }, summary.pageSeconds)
        t.equal(summary.domains.first?.category, .unknown)
    }
}

// MARK: - 页面分类（URL 归一 / 存取 / v3 迁移）

func runPageCategoryTests(_ t: TestHarness) {
    t.test("URL 归一: 去 fragment、去 www、抹跟踪参数、保留页面身份参数") {
        t.equal(PageURLKey.normalize("https://WWW.Example.com/A?utm_source=x&id=7#frag"),
                "https://example.com/A?id=7")
        t.equal(PageURLKey.normalize("https://youtube.com/watch?v=abc&t=120"),
                "https://youtube.com/watch?v=abc&t=120")
        t.equal(PageURLKey.normalize("https://www.bilibili.com/video/BV1?spm_id_from=333.999&vd_source=abc"),
                "https://bilibili.com/video/BV1")
        // 只有跟踪参数时, 问号一起被抹掉。
        t.equal(PageURLKey.normalize("https://example.com/p?utm_medium=share"), "https://example.com/p")
        // 域名末尾点。
        t.equal(PageURLKey.normalize("https://example.com./p"), "https://example.com/p")
        // 解析不了的原样返回, 不制造空 key。
        t.equal(PageURLKey.normalize("  not a url  "), "not a url")
        t.equal(PageURLKey.normalize(""), "")
    }

    t.test("分类写库: 用户覆盖 agent, 设未分类等于删行") {
        let db = try TimeTraceDatabase(path: ":memory:")
        let key = PageURLKey.normalize("https://example.com/a")
        try db.setPageCategory(urlKey: key, category: .study, source: CategorySource.agent)
        var all = try db.pageCategories()
        t.equal(all[key]?.category, .study)
        t.equal(all[key]?.isUserOverride, false)

        try db.setPageCategory(urlKey: key, category: .work, source: CategorySource.user)
        all = try db.pageCategories()
        t.equal(all[key]?.category, .work)
        t.equal(all[key]?.isUserOverride, true)

        try db.setPageCategory(urlKey: key, category: .unknown)
        t.equal(try db.pageCategories().isEmpty, true)
    }

    t.test("待打标清单: 排除已分类与用户改过的 URL") {
        let db = try TimeTraceDatabase(path: ":memory:")
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let study = "https://example.com/study"
        let fun = "https://example.com/fun"
        try db.insertOpenPage(appUsageID: nil, url: study, title: "S", domain: "example.com",
                              host: "example.com", startedAt: start)
        try db.insertOpenPage(appUsageID: nil, url: fun, title: "F", domain: "example.com",
                              host: "example.com", startedAt: start)
        _ = try db.insertOpenPage(appUsageID: nil, url: "https://unlabeled.org/x", title: "U",
                                  domain: "unlabeled.org", host: "unlabeled.org", startedAt: start)

        try db.setPageCategory(urlKey: study, category: .study, source: CategorySource.agent)
        try db.setPageCategory(urlKey: fun, category: .entertainment, source: CategorySource.user)

        let pending = try db.unclassifiedURLs()
        t.equal(pending.count, 1)
        t.equal(pending.first?.domain, "unlabeled.org")
    }

    t.test("v2 老库升到 v3: 页面记录保留, url_key 自动回填") {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("timetrace-v2-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let path = directory.appendingPathComponent("timetrace.sqlite3").path

        var raw: OpaquePointer?
        t.equal(sqlite3_open(path, &raw), SQLITE_OK)
        let legacySQL = """
        CREATE TABLE app_usage (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          app_name TEXT NOT NULL,
          bundle_id TEXT,
          started_at TEXT NOT NULL,
          ended_at TEXT,
          duration_seconds INTEGER NOT NULL DEFAULT 0,
          created_at TEXT NOT NULL
        );
        CREATE TABLE page_usage (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          app_usage_id INTEGER,
          url TEXT NOT NULL,
          title TEXT,
          domain TEXT NOT NULL,
          host TEXT,
          started_at TEXT NOT NULL,
          ended_at TEXT,
          duration_seconds INTEGER NOT NULL DEFAULT 0,
          created_at TEXT NOT NULL
        );
        INSERT INTO page_usage (app_usage_id, url, title, domain, host, started_at, ended_at, duration_seconds, created_at)
        VALUES (NULL, 'https://WWW.Example.com/a?utm_source=x', 'A', 'example.com', 'www.example.com',
                '2026-12-12T01:00:00.000Z', '2026-12-12T01:01:00.000Z', 60, '2026-12-12T01:01:00.000Z');
        PRAGMA user_version = 2;
        """
        t.equal(sqlite3_exec(raw, legacySQL, nil, nil, nil), SQLITE_OK)
        sqlite3_close(raw)

        let db = try TimeTraceDatabase(path: path)
        t.equal(try db.userVersion(), TimeTraceDatabase.schemaVersion)
        t.equal(try db.pageCount(), 1, "老页面记录不得丢失")
        let lowerBound = try t.unwrap(Timestamp.date(from: "2026-12-12T00:00:00.000Z"))
        let pages = try db.pages(overlapping: DateInterval(start: lowerBound, duration: 24 * 3600))
        t.equal(pages.count, 1)
        t.equal(pages.first?.urlKey, "https://example.com/a", "老行的 url_key 应被回填")
        t.equal(pages.first?.title, "A")
    }
}
