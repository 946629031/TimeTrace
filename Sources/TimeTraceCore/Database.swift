import Foundation
import SQLite3

// MARK: - 模型

public struct AppUsageRecord: Identifiable, Equatable, Sendable {
    public let id: Int64
    public let appName: String
    public let bundleID: String?
    public let startedAt: Date
    public let endedAt: Date?
    public let durationSeconds: Int
    public let createdAt: Date

    public init(id: Int64, appName: String, bundleID: String?, startedAt: Date,
                endedAt: Date?, durationSeconds: Int, createdAt: Date) {
        self.id = id
        self.appName = appName
        self.bundleID = bundleID
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.durationSeconds = durationSeconds
        self.createdAt = createdAt
    }

    public var isOpen: Bool { endedAt == nil }
}

/// 用户自己记的一段时间：`13:00-15:18 学习`。与自动采集的 app_usage 完全独立，
/// 只用来对照"我以为自己在干什么"和"实际在干什么"。
public struct DiaryEntryRecord: Identifiable, Equatable, Sendable {
    public let id: Int64
    public let startAt: Date
    public let endAt: Date
    public let label: String
    public let createdAt: Date

    public init(id: Int64, startAt: Date, endAt: Date, label: String, createdAt: Date) {
        self.id = id
        self.startAt = startAt
        self.endAt = endAt
        self.label = label
        self.createdAt = createdAt
    }

    public var durationSeconds: Int { max(0, Int(endAt.timeIntervalSince(startAt))) }
}

public struct MonitorSessionRecord: Identifiable, Equatable, Sendable {
    public let id: Int64
    public let startedAt: Date
    public let endedAt: Date?
    public let pausedSeconds: Int
    public let note: String?
}

/// 一次「导入 agent 分析结果」的批次。原始 JSON 整份留着，方便回溯当时模型看到了什么。
public struct AnalysisRunRecord: Identifiable, Equatable, Sendable {
    public let id: Int64
    /// 本地日期 `yyyy-MM-dd`，与导出包里的 `day` 一致。
    public let day: String
    public let importedAt: Date
    /// 来源说明：文件名，或者「粘贴」。
    public let source: String
    public let intervalCount: Int
    public let summary: String
    public let highlights: [String]
    public let rawJSON: String

    public init(id: Int64, day: String, importedAt: Date, source: String, intervalCount: Int,
                summary: String, highlights: [String], rawJSON: String) {
        self.id = id
        self.day = day
        self.importedAt = importedAt
        self.source = source
        self.intervalCount = intervalCount
        self.summary = summary
        self.highlights = highlights
        self.rawJSON = rawJSON
    }
}

/// 分析结果里的一段。存绝对时刻（UTC），展示时再转本地时区。
public struct AnalysisIntervalRecord: Identifiable, Equatable, Sendable {
    public let id: Int64
    public let runID: Int64
    public let startAt: Date
    public let endAt: Date
    public let label: String
    public let category: PageCategory
    public let confidence: Double?
    public let note: String?

    public init(id: Int64, runID: Int64, startAt: Date, endAt: Date, label: String,
                category: PageCategory, confidence: Double?, note: String?) {
        self.id = id
        self.runID = runID
        self.startAt = startAt
        self.endAt = endAt
        self.label = label
        self.category = category
        self.confidence = confidence
        self.note = note
    }

    public var durationSeconds: Int { max(0, Int(endAt.timeIntervalSince(startAt).rounded())) }
}

public enum DatabaseError: Error, CustomStringConvertible {
    case open(String)
    case prepare(String)
    case step(String)
    case exec(String)

    public var description: String {
        switch self {
        case .open(let m): return "SQLite 打开失败: \(m)"
        case .prepare(let m): return "SQLite 语句准备失败: \(m)"
        case .step(let m): return "SQLite 执行失败: \(m)"
        case .exec(let m): return "SQLite 命令失败: \(m)"
        }
    }
}

private let SQLITE_TRANSIENT = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

// MARK: - 数据库

/// 单连接 + 串行队列。所有读写都经过 queue.sync，UI 线程可以安全同步查询（查询很小）。
public final class TimeTraceDatabase {
    public let path: String
    private var db: OpaquePointer?
    private let queue = DispatchQueue(label: "com.timetrace.database")

    public init(path: String) throws {
        self.path = path

        if path != ":memory:" {
            let dir = URL(fileURLWithPath: path).deletingLastPathComponent()
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }

        var handle: OpaquePointer?
        let flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX
        let result = sqlite3_open_v2(path, &handle, flags, nil)
        guard result == SQLITE_OK, let handle else {
            let message = handle.map { String(cString: sqlite3_errmsg($0)) } ?? "code \(result)"
            sqlite3_close(handle)
            throw DatabaseError.open(message)
        }
        self.db = handle
        sqlite3_busy_timeout(handle, 3000)
        try exec("PRAGMA journal_mode=WAL;")
        try exec("PRAGMA synchronous=NORMAL;")
        try migrate()
    }

    deinit {
        sqlite3_close(db)
    }

    // MARK: Schema

    /// 当前 schema 版本。v1 = Phase 1（app_usage/monitor_session/meta），
    /// v2 = Phase 2（page_usage/page_gap），v3 = 页面分类（page_category + page_usage.url_key），
    /// v4 = 应用分类（app_category），v5 = 自记（diary_entry），
    /// v6 = 导入 AI 分析结果（analysis_run/analysis_interval）。
    /// 迁移只增不改，老用户数据不得丢失。
    public static let schemaVersion = 6

    private func migrate() throws {
        let version = try userVersion()
        if version < 1 {
            try createSchemaV1()
            try setUserVersion(1)
        }
        if version < 2 {
            try createSchemaV2()
            try setUserVersion(2)
        }
        if version < 3 {
            try createSchemaV3()
            try setUserVersion(3)
        }
        if version < 4 {
            try createSchemaV4()
            try setUserVersion(4)
        }
        if version < 5 {
            try createSchemaV5()
            try setUserVersion(5)
        }
        if version < 6 {
            try createSchemaV6()
            try setUserVersion(6)
        }
        // 老库的页面记录没有 url_key, 每次启动补一遍（幂等, 只处理 NULL 行）。
        try backfillURLKeys()
    }

    private func createSchemaV1() throws {
        try exec("""
        CREATE TABLE IF NOT EXISTS app_usage (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          app_name TEXT NOT NULL,
          bundle_id TEXT,
          started_at TEXT NOT NULL,
          ended_at TEXT,
          duration_seconds INTEGER NOT NULL DEFAULT 0,
          created_at TEXT NOT NULL
        );
        CREATE INDEX IF NOT EXISTS idx_app_usage_started_at ON app_usage(started_at);
        CREATE TABLE IF NOT EXISTS monitor_session (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          started_at TEXT NOT NULL,
          ended_at TEXT,
          paused_seconds INTEGER NOT NULL DEFAULT 0,
          note TEXT
        );
        CREATE TABLE IF NOT EXISTS meta (
          key TEXT PRIMARY KEY,
          value TEXT NOT NULL
        );
        """)
    }

    private func createSchemaV2() throws {
        try exec("""
        CREATE TABLE IF NOT EXISTS page_usage (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          app_usage_id INTEGER REFERENCES app_usage(id),
          url TEXT NOT NULL,
          title TEXT,
          domain TEXT NOT NULL,
          host TEXT,
          started_at TEXT NOT NULL,
          ended_at TEXT,
          duration_seconds INTEGER NOT NULL DEFAULT 0,
          created_at TEXT NOT NULL
        );
        CREATE INDEX IF NOT EXISTS idx_page_usage_started ON page_usage(started_at);
        CREATE INDEX IF NOT EXISTS idx_page_usage_domain ON page_usage(domain);

        CREATE TABLE IF NOT EXISTS page_gap (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          app_usage_id INTEGER REFERENCES app_usage(id),
          started_at TEXT NOT NULL,
          ended_at TEXT,
          duration_seconds INTEGER NOT NULL DEFAULT 0,
          reason TEXT NOT NULL,
          created_at TEXT NOT NULL
        );
        CREATE INDEX IF NOT EXISTS idx_page_gap_started ON page_gap(started_at);
        """)
    }

    /// v3: 页面分类。分类挂在「归一后的页面 URL」上, 一页一行;
    /// `page_usage` 只多一列 `url_key`（归一后的 URL），旧列不动。
    private func createSchemaV3() throws {
        if try !columnExists(table: "page_usage", column: "url_key") {
            try exec("ALTER TABLE page_usage ADD COLUMN url_key TEXT;")
        }
        try exec("""
        CREATE INDEX IF NOT EXISTS idx_page_usage_url_key ON page_usage(url_key);

        CREATE TABLE IF NOT EXISTS page_category (
          url TEXT PRIMARY KEY,
          category TEXT NOT NULL,
          source TEXT NOT NULL,
          updated_at TEXT NOT NULL
        );
        """)
    }

    /// v4: 应用分类。一个应用一行（bundle id，或没有 bundle id 时的 `name:<小写名>`）。
    /// Chrome 不写这张表（同浏览器里学习/娱乐混在一起，走 page_category）。
    private func createSchemaV4() throws {
        try exec("""
        CREATE TABLE IF NOT EXISTS app_category (
          app_key TEXT PRIMARY KEY,
          category TEXT NOT NULL,
          source TEXT NOT NULL,
          updated_at TEXT NOT NULL
        );
        """)
    }

    /// v5: 自记。用户手动敲进去的时间段，纯文本标签，不参与分类统计。
    /// 时间存绝对时刻（UTC 字符串），跨零点的事件也能正确表达。
    private func createSchemaV5() throws {
        try exec("""
        CREATE TABLE IF NOT EXISTS diary_entry (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          start_at TEXT NOT NULL,
          end_at TEXT NOT NULL,
          label TEXT NOT NULL,
          created_at TEXT NOT NULL
        );
        CREATE INDEX IF NOT EXISTS idx_diary_entry_start ON diary_entry(start_at);
        """)
    }

    private func createSchemaV6() throws {
        try exec("""
        CREATE TABLE IF NOT EXISTS analysis_run (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          day TEXT NOT NULL,
          imported_at TEXT NOT NULL,
          source TEXT NOT NULL,
          interval_count INTEGER NOT NULL,
          summary TEXT NOT NULL DEFAULT '',
          highlights TEXT,
          raw_json TEXT NOT NULL
        );
        CREATE INDEX IF NOT EXISTS idx_analysis_run_day ON analysis_run(day);

        CREATE TABLE IF NOT EXISTS analysis_interval (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          run_id INTEGER NOT NULL,
          start_at TEXT NOT NULL,
          end_at TEXT NOT NULL,
          label TEXT NOT NULL,
          category TEXT NOT NULL,
          confidence REAL,
          note TEXT
        );
        CREATE INDEX IF NOT EXISTS idx_analysis_interval_run ON analysis_interval(run_id);
        """)
    }

    private func columnExists(table: String, column: String) throws -> Bool {
        let stmt = try prepare("PRAGMA table_info(\(table));")
        defer { sqlite3_finalize(stmt) }
        while sqlite3_step(stmt) == SQLITE_ROW {
            if columnText(stmt, 1) == column { return true }
        }
        return false
    }

    /// 给老页面记录补 `url_key`。幂等: 只处理 `url_key IS NULL` 的行。
    private func backfillURLKeys() throws {
        let select = try prepare("SELECT id, url FROM page_usage WHERE url_key IS NULL;")
        var pending: [(Int64, String)] = []
        while sqlite3_step(select) == SQLITE_ROW {
            pending.append((sqlite3_column_int64(select, 0), columnText(select, 1) ?? ""))
        }
        sqlite3_finalize(select)
        guard !pending.isEmpty else { return }

        let update = try prepare("UPDATE page_usage SET url_key = ? WHERE id = ?;")
        defer { sqlite3_finalize(update) }
        try exec("BEGIN IMMEDIATE;")
        for (id, url) in pending {
            sqlite3_reset(update)
            text(update, 1, PageURLKey.normalize(url))
            sqlite3_bind_int64(update, 2, id)
            guard sqlite3_step(update) == SQLITE_DONE else {
                throw DatabaseError.step(String(cString: sqlite3_errmsg(db)))
            }
        }
        try exec("COMMIT;")
    }

    public func userVersion() throws -> Int {        try queue.sync {
            let stmt = try prepare("PRAGMA user_version;")
            defer { sqlite3_finalize(stmt) }
            guard sqlite3_step(stmt) == SQLITE_ROW else { return 0 }
            return Int(sqlite3_column_int64(stmt, 0))
        }
    }

    private func setUserVersion(_ version: Int) throws {
        try exec("PRAGMA user_version = \(max(0, version));")
    }

    private func exec(_ sql: String) throws {
        guard let db else { throw DatabaseError.exec("数据库已关闭") }
        var errorMessage: UnsafeMutablePointer<CChar>?
        let result = sqlite3_exec(db, sql, nil, nil, &errorMessage)
        if result != SQLITE_OK {
            let message = errorMessage.map { String(cString: $0) } ?? "code \(result)"
            sqlite3_free(errorMessage)
            throw DatabaseError.exec(message)
        }
    }

    // MARK: 绑定辅助

    private func text(_ stmt: OpaquePointer?, _ index: Int32, _ value: String?) {
        if let value {
            sqlite3_bind_text(stmt, index, value, -1, SQLITE_TRANSIENT)
        } else {
            sqlite3_bind_null(stmt, index)
        }
    }

    private func columnText(_ stmt: OpaquePointer?, _ index: Int32) -> String? {
        guard let cString = sqlite3_column_text(stmt, index) else { return nil }
        return String(cString: cString)
    }

    private func bindID(_ stmt: OpaquePointer?, _ index: Int32, _ value: Int64?) {
        if let value {
            sqlite3_bind_int64(stmt, index, value)
        } else {
            sqlite3_bind_null(stmt, index)
        }
    }

    private func columnID(_ stmt: OpaquePointer?, _ index: Int32) -> Int64? {
        guard sqlite3_column_type(stmt, index) != SQLITE_NULL else { return nil }
        return sqlite3_column_int64(stmt, index)
    }

    // MARK: 写入：app_usage

    @discardableResult
    public func insertOpenSegment(appName: String,
                                  bundleID: String?,
                                  startedAt: Date,
                                  createdAt: Date = Date()) throws -> Int64 {
        try queue.sync {
            let sql = """
            INSERT INTO app_usage (app_name, bundle_id, started_at, ended_at, duration_seconds, created_at)
            VALUES (?, ?, ?, NULL, 0, ?);
            """
            let stmt = try prepare(sql)
            defer { sqlite3_finalize(stmt) }
            text(stmt, 1, appName)
            text(stmt, 2, bundleID)
            text(stmt, 3, Timestamp.string(from: startedAt))
            text(stmt, 4, Timestamp.string(from: createdAt))
            try stepDone(stmt)
            return sqlite3_last_insert_rowid(db)
        }
    }

    public func closeSegment(id: Int64, endedAt: Date, durationSeconds: Int) throws {
        try queue.sync {
            let sql = "UPDATE app_usage SET ended_at = ?, duration_seconds = ? WHERE id = ?;"
            let stmt = try prepare(sql)
            defer { sqlite3_finalize(stmt) }
            text(stmt, 1, Timestamp.string(from: endedAt))
            sqlite3_bind_int64(stmt, 2, Int64(max(0, durationSeconds)))
            sqlite3_bind_int64(stmt, 3, id)
            try stepDone(stmt)
        }
    }

    public func deleteSegment(id: Int64) throws {
        try queue.sync {
            let stmt = try prepare("DELETE FROM app_usage WHERE id = ?;")
            defer { sqlite3_finalize(stmt) }
            sqlite3_bind_int64(stmt, 1, id)
            try stepDone(stmt)
        }
    }

    // MARK: 查询：app_usage

    public func openSegments() throws -> [AppUsageRecord] {
        try queue.sync {
            try querySegments(whereClause: "ended_at IS NULL", bind: { _ in }, order: "started_at ASC, id ASC")
        }
    }

    /// 与 [range) 有交集的记录。用 UTC 字符串比较 + 传入区间（由本地日界换算而来），
    /// 不做字符串截断，跨时区/跨日都正确。
    public func records(overlapping range: DateInterval) throws -> [AppUsageRecord] {
        let rangeStart = Timestamp.string(from: range.start)
        let rangeEnd = Timestamp.string(from: range.end)
        return try queue.sync {
            try querySegments(
                whereClause: "started_at < ? AND (ended_at IS NULL OR ended_at > ?)",
                bind: { stmt in
                    self.text(stmt, 1, rangeEnd)
                    self.text(stmt, 2, rangeStart)
                },
                order: "started_at ASC, id ASC"
            )
        }
    }

    private func querySegments(whereClause: String,
                               bind: (OpaquePointer?) -> Void,
                               order: String) throws -> [AppUsageRecord] {
        let sql = """
        SELECT id, app_name, bundle_id, started_at, ended_at, duration_seconds, created_at
        FROM app_usage
        WHERE \(whereClause)
        ORDER BY \(order);
        """
        let stmt = try prepare(sql)
        defer { sqlite3_finalize(stmt) }
        bind(stmt)

        var records: [AppUsageRecord] = []
        while true {
            let result = sqlite3_step(stmt)
            if result == SQLITE_DONE { break }
            guard result == SQLITE_ROW else {
                throw DatabaseError.step(String(cString: sqlite3_errmsg(db)))
            }
            if let record = decodeSegment(stmt) { records.append(record) }
        }
        return records
    }

    /// 解析 app_usage 一行。列序与 `querySegments` / `lastClosedSegment` 的 SELECT 一致：
    /// 0 id, 1 app_name, 2 bundle_id, 3 started_at, 4 ended_at, 5 duration_seconds, 6 created_at。
    private func decodeSegment(_ stmt: OpaquePointer?) -> AppUsageRecord? {
        guard
            let startedText = columnText(stmt, 3),
            let startedAt = Timestamp.date(from: startedText),
            let createdText = columnText(stmt, 6),
            let createdAt = Timestamp.date(from: createdText)
        else { return nil }

        return AppUsageRecord(
            id: sqlite3_column_int64(stmt, 0),
            appName: columnText(stmt, 1) ?? "未知应用",
            bundleID: columnText(stmt, 2),
            startedAt: startedAt,
            endedAt: columnText(stmt, 4).flatMap(Timestamp.date(from:)),
            durationSeconds: Int(sqlite3_column_int64(stmt, 5)),
            createdAt: createdAt
        )
    }

    /// 最近一条**已闭合**的 app 段。
    ///
    /// 写入新段前用它判断能否「接续」上一条：同应用（Chrome 还要求同 URL）且空隙
    /// 不超过 `RecordContinuity.maxReuseGap`。历史行本身不参与改写，只有紧邻的
    /// 那一条会被重新打开继续累积。见 docs/design.md「段接续」。
    public func lastClosedSegment() throws -> AppUsageRecord? {
        try queue.sync {
            let stmt = try prepare("""
            SELECT id, app_name, bundle_id, started_at, ended_at, duration_seconds, created_at
            FROM app_usage
            WHERE ended_at IS NOT NULL
            ORDER BY started_at DESC, id DESC
            LIMIT 1;
            """)
            defer { sqlite3_finalize(stmt) }
            guard sqlite3_step(stmt) == SQLITE_ROW else { return nil }
            return decodeSegment(stmt)
        }
    }

    /// 某条 app 段下最后一个页面的 `url_key`。Chrome 判「同一个 URL」用。
    /// 扩展没上报页面时返回 nil（此时不接续，宁可不合并也不错合并）。
    public func lastPageURLKey(appUsageID: Int64) throws -> String? {
        try queue.sync {
            let stmt = try prepare("""
            SELECT url_key FROM page_usage
            WHERE app_usage_id = ? AND url_key IS NOT NULL
            ORDER BY started_at DESC, id DESC
            LIMIT 1;
            """)
            defer { sqlite3_finalize(stmt) }
            sqlite3_bind_int64(stmt, 1, appUsageID)
            guard sqlite3_step(stmt) == SQLITE_ROW else { return nil }
            return columnText(stmt, 0)
        }
    }

    /// 把一条已闭合的段重新打开：清掉结束时间与时长，交回状态机继续累积。
    /// 只由「写入时接续」调用，且仅限紧邻的同应用段。
    public func reopenSegment(id: Int64) throws {
        try queue.sync {
            let stmt = try prepare("UPDATE app_usage SET ended_at = NULL, duration_seconds = 0 WHERE id = ?;")
            defer { sqlite3_finalize(stmt) }
            sqlite3_bind_int64(stmt, 1, id)
            try stepDone(stmt)
        }
    }

    public func segmentCount() throws -> Int {
        try queue.sync {
            let stmt = try prepare("SELECT COUNT(*) FROM app_usage;")
            defer { sqlite3_finalize(stmt) }
            guard sqlite3_step(stmt) == SQLITE_ROW else { return 0 }
            return Int(sqlite3_column_int64(stmt, 0))
        }
    }

    // MARK: 写入：page_usage

    @discardableResult
    public func insertOpenPage(appUsageID: Int64?,
                               url: String,
                               title: String?,
                               domain: String,
                               host: String?,
                               startedAt: Date,
                               createdAt: Date = Date()) throws -> Int64 {
        try queue.sync {
            let sql = """
            INSERT INTO page_usage (app_usage_id, url, title, domain, host, started_at, ended_at, duration_seconds, created_at, url_key)
            VALUES (?, ?, ?, ?, ?, ?, NULL, 0, ?, ?);
            """
            let stmt = try prepare(sql)
            defer { sqlite3_finalize(stmt) }
            bindID(stmt, 1, appUsageID)
            text(stmt, 2, url)
            text(stmt, 3, title)
            text(stmt, 4, domain)
            text(stmt, 5, host)
            text(stmt, 6, Timestamp.string(from: startedAt))
            text(stmt, 7, Timestamp.string(from: createdAt))
            text(stmt, 8, PageURLKey.normalize(url))
            try stepDone(stmt)
            return sqlite3_last_insert_rowid(db)
        }
    }

    public func closePage(id: Int64, endedAt: Date, durationSeconds: Int) throws {
        try queue.sync {
            let stmt = try prepare("UPDATE page_usage SET ended_at = ?, duration_seconds = ? WHERE id = ?;")
            defer { sqlite3_finalize(stmt) }
            text(stmt, 1, Timestamp.string(from: endedAt))
            sqlite3_bind_int64(stmt, 2, Int64(max(0, durationSeconds)))
            sqlite3_bind_int64(stmt, 3, id)
            try stepDone(stmt)
        }
    }

    public func deletePage(id: Int64) throws {
        try queue.sync {
            let stmt = try prepare("DELETE FROM page_usage WHERE id = ?;")
            defer { sqlite3_finalize(stmt) }
            sqlite3_bind_int64(stmt, 1, id)
            try stepDone(stmt)
        }
    }

    /// 把一条已闭合的页面段重新打开。与 `reopenSegment` 同理，只由「写入时接续」调用。
    public func reopenPage(id: Int64) throws {
        try queue.sync {
            let stmt = try prepare("UPDATE page_usage SET ended_at = NULL, duration_seconds = 0 WHERE id = ?;")
            defer { sqlite3_finalize(stmt) }
            sqlite3_bind_int64(stmt, 1, id)
            try stepDone(stmt)
        }
    }

    /// 同一个页面只改标题（SPA/加载完成后标题会补全），不拆新片段。
    public func updatePageTitle(id: Int64, title: String?) throws {
        try queue.sync {
            let stmt = try prepare("UPDATE page_usage SET title = ? WHERE id = ?;")
            defer { sqlite3_finalize(stmt) }
            text(stmt, 1, title)
            sqlite3_bind_int64(stmt, 2, id)
            try stepDone(stmt)
        }
    }

    // MARK: 查询：page_usage

    public func openPages() throws -> [PageUsageRecord] {
        try queue.sync {
            try queryPages(whereClause: "ended_at IS NULL", bind: { _ in })
        }
    }

    public func pages(overlapping range: DateInterval) throws -> [PageUsageRecord] {
        let rangeStart = Timestamp.string(from: range.start)
        let rangeEnd = Timestamp.string(from: range.end)
        return try queue.sync {
            try queryPages(
                whereClause: "started_at < ? AND (ended_at IS NULL OR ended_at > ?)",
                bind: { stmt in
                    self.text(stmt, 1, rangeEnd)
                    self.text(stmt, 2, rangeStart)
                }
            )
        }
    }

    public func pageCount() throws -> Int {
        try queue.sync {
            let stmt = try prepare("SELECT COUNT(*) FROM page_usage;")
            defer { sqlite3_finalize(stmt) }
            guard sqlite3_step(stmt) == SQLITE_ROW else { return 0 }
            return Int(sqlite3_column_int64(stmt, 0))
        }
    }

    private func queryPages(whereClause: String,
                            bind: (OpaquePointer?) -> Void) throws -> [PageUsageRecord] {
        let sql = """
        SELECT id, app_usage_id, url, title, domain, host, started_at, ended_at, duration_seconds, created_at, url_key
        FROM page_usage
        WHERE \(whereClause)
        ORDER BY started_at ASC, id ASC;
        """
        let stmt = try prepare(sql)
        defer { sqlite3_finalize(stmt) }
        bind(stmt)

        var records: [PageUsageRecord] = []
        while true {
            let result = sqlite3_step(stmt)
            if result == SQLITE_DONE { break }
            guard result == SQLITE_ROW else {
                throw DatabaseError.step(String(cString: sqlite3_errmsg(db)))
            }
            guard
                let startedText = columnText(stmt, 6),
                let startedAt = Timestamp.date(from: startedText),
                let createdText = columnText(stmt, 9),
                let createdAt = Timestamp.date(from: createdText)
            else { continue }

            records.append(PageUsageRecord(
                id: sqlite3_column_int64(stmt, 0),
                appUsageID: columnID(stmt, 1),
                url: columnText(stmt, 2) ?? "",
                title: columnText(stmt, 3),
                domain: columnText(stmt, 4) ?? "",
                host: columnText(stmt, 5),
                startedAt: startedAt,
                endedAt: columnText(stmt, 7).flatMap(Timestamp.date(from:)),
                durationSeconds: Int(sqlite3_column_int64(stmt, 8)),
                createdAt: createdAt,
                urlKey: columnText(stmt, 10)
            ))
        }
        return records
    }

    // MARK: 写入：page_gap

    @discardableResult
    public func insertOpenGap(appUsageID: Int64?,
                              startedAt: Date,
                              reason: String,
                              createdAt: Date = Date()) throws -> Int64 {
        try queue.sync {
            let sql = """
            INSERT INTO page_gap (app_usage_id, started_at, ended_at, duration_seconds, reason, created_at)
            VALUES (?, ?, NULL, 0, ?, ?);
            """
            let stmt = try prepare(sql)
            defer { sqlite3_finalize(stmt) }
            bindID(stmt, 1, appUsageID)
            text(stmt, 2, Timestamp.string(from: startedAt))
            text(stmt, 3, reason)
            text(stmt, 4, Timestamp.string(from: createdAt))
            try stepDone(stmt)
            return sqlite3_last_insert_rowid(db)
        }
    }

    public func closeGap(id: Int64, endedAt: Date, durationSeconds: Int) throws {
        try queue.sync {
            let stmt = try prepare("UPDATE page_gap SET ended_at = ?, duration_seconds = ? WHERE id = ?;")
            defer { sqlite3_finalize(stmt) }
            text(stmt, 1, Timestamp.string(from: endedAt))
            sqlite3_bind_int64(stmt, 2, Int64(max(0, durationSeconds)))
            sqlite3_bind_int64(stmt, 3, id)
            try stepDone(stmt)
        }
    }

    public func deleteGap(id: Int64) throws {
        try queue.sync {
            let stmt = try prepare("DELETE FROM page_gap WHERE id = ?;")
            defer { sqlite3_finalize(stmt) }
            sqlite3_bind_int64(stmt, 1, id)
            try stepDone(stmt)
        }
    }

    // MARK: 查询：page_gap

    public func openGaps() throws -> [PageGapRecord] {
        try queue.sync {
            try queryGaps(whereClause: "ended_at IS NULL", bind: { _ in })
        }
    }

    public func gaps(overlapping range: DateInterval) throws -> [PageGapRecord] {
        let rangeStart = Timestamp.string(from: range.start)
        let rangeEnd = Timestamp.string(from: range.end)
        return try queue.sync {
            try queryGaps(
                whereClause: "started_at < ? AND (ended_at IS NULL OR ended_at > ?)",
                bind: { stmt in
                    self.text(stmt, 1, rangeEnd)
                    self.text(stmt, 2, rangeStart)
                }
            )
        }
    }

    private func queryGaps(whereClause: String,
                           bind: (OpaquePointer?) -> Void) throws -> [PageGapRecord] {
        let sql = """
        SELECT id, app_usage_id, started_at, ended_at, duration_seconds, reason, created_at
        FROM page_gap
        WHERE \(whereClause)
        ORDER BY started_at ASC, id ASC;
        """
        let stmt = try prepare(sql)
        defer { sqlite3_finalize(stmt) }
        bind(stmt)

        var records: [PageGapRecord] = []
        while true {
            let result = sqlite3_step(stmt)
            if result == SQLITE_DONE { break }
            guard result == SQLITE_ROW else {
                throw DatabaseError.step(String(cString: sqlite3_errmsg(db)))
            }
            guard
                let startedText = columnText(stmt, 2),
                let startedAt = Timestamp.date(from: startedText),
                let createdText = columnText(stmt, 6),
                let createdAt = Timestamp.date(from: createdText)
            else { continue }
            records.append(PageGapRecord(
                id: sqlite3_column_int64(stmt, 0),
                appUsageID: columnID(stmt, 1),
                startedAt: startedAt,
                endedAt: columnText(stmt, 3).flatMap(Timestamp.date(from:)),
                durationSeconds: Int(sqlite3_column_int64(stmt, 4)),
                reason: columnText(stmt, 5) ?? PageGapReason.missingData.rawValue,
                createdAt: createdAt
            ))
        }
        return records
    }

    // MARK: 页面分类（v3）

    /// 读出全部页面分类：`归一后的 URL → 分类`。表很小（几百行），每次刷新全量读即可。
    public func pageCategories() throws -> [String: PageCategoryEntry] {
        try queue.sync {
            let stmt = try prepare("SELECT url, category, source, updated_at FROM page_category;")
            defer { sqlite3_finalize(stmt) }
            var result: [String: PageCategoryEntry] = [:]
            while sqlite3_step(stmt) == SQLITE_ROW {
                guard let key = columnText(stmt, 0),
                      let raw = columnText(stmt, 1),
                      let source = columnText(stmt, 2),
                      let updatedText = columnText(stmt, 3),
                      let updatedAt = Timestamp.date(from: updatedText)
                else { continue }
                result[key] = PageCategoryEntry(
                    category: PageCategory(rawValue: raw) ?? .unknown,
                    source: source,
                    updatedAt: updatedAt
                )
            }
            return result
        }
    }

    /// 写入（或覆盖）一条页面分类。
    ///
    /// `source = user` 表示用户在界面里手改的结论，打标的 agent 不得覆盖这类行
    /// （约束写在 `docs/classify.md`，SQL 侧不做强制）。
    /// 设成 `.unknown` 等价于「没结论」，直接删行，方便以后重新打标。
    public func setPageCategory(urlKey: String,
                                category: PageCategory,
                                source: String = CategorySource.user,
                                at date: Date = Date()) throws {
        try queue.sync {
            if category == .unknown {
                let delete = try prepare("DELETE FROM page_category WHERE url = ?;")
                defer { sqlite3_finalize(delete) }
                text(delete, 1, urlKey)
                try stepDone(delete)
                return
            }
            let stmt = try prepare("""
            INSERT INTO page_category (url, category, source, updated_at)
            VALUES (?, ?, ?, ?)
            ON CONFLICT(url) DO UPDATE SET
              category = excluded.category,
              source = excluded.source,
              updated_at = excluded.updated_at;
            """)
            defer { sqlite3_finalize(stmt) }
            text(stmt, 1, urlKey)
            text(stmt, 2, category.rawValue)
            text(stmt, 3, source)
            text(stmt, 4, Timestamp.string(from: date))
            try stepDone(stmt)
        }
    }

    /// 尚未打标的页面（按累计时长降序），给离线打标用。排除用户在界面里改过的 URL。
    public func unclassifiedURLs() throws -> [(urlKey: String, title: String?, domain: String, seconds: Int)] {
        try queue.sync {
            let sql = """
            SELECT p.url_key, MAX(p.title), p.domain, CAST(SUM(p.duration_seconds) AS INTEGER)
            FROM page_usage p
            LEFT JOIN page_category c ON c.url = p.url_key
            WHERE p.url_key IS NOT NULL AND c.url IS NULL
            GROUP BY p.url_key
            ORDER BY SUM(p.duration_seconds) DESC;
            """
            let stmt = try prepare(sql)
            defer { sqlite3_finalize(stmt) }
            var rows: [(String, String?, String, Int)] = []
            while sqlite3_step(stmt) == SQLITE_ROW {
                guard let key = columnText(stmt, 0) else { continue }
                rows.append((key, columnText(stmt, 1), columnText(stmt, 2) ?? "", Int(sqlite3_column_int64(stmt, 3))))
            }
            return rows.map { (urlKey: $0.0, title: $0.1, domain: $0.2, seconds: $0.3) }
        }
    }

    // MARK: 应用分类（v4）

    /// 读出全部应用分类：`bundle id / name:xxx → 分类`。表很小，每次刷新全量读即可。
    public func appCategories() throws -> [String: AppCategoryEntry] {
        try queue.sync {
            let stmt = try prepare("SELECT app_key, category, source, updated_at FROM app_category;")
            defer { sqlite3_finalize(stmt) }
            var result: [String: AppCategoryEntry] = [:]
            while sqlite3_step(stmt) == SQLITE_ROW {
                guard let key = columnText(stmt, 0),
                      let raw = columnText(stmt, 1),
                      let source = columnText(stmt, 2),
                      let updatedText = columnText(stmt, 3),
                      let updatedAt = Timestamp.date(from: updatedText)
                else { continue }
                result[key] = AppCategoryEntry(
                    category: PageCategory(rawValue: raw) ?? .unknown,
                    source: source,
                    updatedAt: updatedAt
                )
            }
            return result
        }
    }

    /// 写入（或覆盖）一条应用分类。设成 `.unknown` 等价于「没结论」，直接删行。
    public func setAppCategory(appKey: String,
                               category: PageCategory,
                               source: String = CategorySource.user,
                               at date: Date = Date()) throws {
        try queue.sync {
            if category == .unknown {
                let delete = try prepare("DELETE FROM app_category WHERE app_key = ?;")
                defer { sqlite3_finalize(delete) }
                text(delete, 1, appKey)
                try stepDone(delete)
                return
            }
            let stmt = try prepare("""
            INSERT INTO app_category (app_key, category, source, updated_at)
            VALUES (?, ?, ?, ?)
            ON CONFLICT(app_key) DO UPDATE SET
              category = excluded.category,
              source = excluded.source,
              updated_at = excluded.updated_at;
            """)
            defer { sqlite3_finalize(stmt) }
            text(stmt, 1, appKey)
            text(stmt, 2, category.rawValue)
            text(stmt, 3, source)
            text(stmt, 4, Timestamp.string(from: date))
            try stepDone(stmt)
        }
    }

    /// 还没打标的应用（按累计时长降序），给离线打标用。Chrome 不在其中（走页面分类）。
    public func unclassifiedApps() throws -> [(appKey: String, appName: String, seconds: Int)] {
        try queue.sync {
            let sql = """
            SELECT CASE WHEN bundle_id IS NOT NULL AND bundle_id <> '' THEN bundle_id
                        ELSE 'name:' || lower(app_name) END AS app_key,
                   MAX(app_name),
                   CAST(SUM(duration_seconds) AS INTEGER)
            FROM app_usage
            GROUP BY app_key
            ORDER BY SUM(duration_seconds) DESC;
            """
            let stmt = try prepare(sql)
            defer { sqlite3_finalize(stmt) }
            let known = try readAppCategoryKeys()
            var rows: [(String, String, Int)] = []
            while sqlite3_step(stmt) == SQLITE_ROW {
                guard let key = columnText(stmt, 0) else { continue }
                if known.contains(key) { continue }
                if AppCategoryKey.isChrome(bundleID: key) { continue }
                rows.append((key, columnText(stmt, 1) ?? "", Int(sqlite3_column_int64(stmt, 2))))
            }
            return rows.map { (appKey: $0.0, appName: $0.1, seconds: $0.2) }
        }
    }

    private func readAppCategoryKeys() throws -> Set<String> {
        let stmt = try prepare("SELECT app_key FROM app_category;")
        defer { sqlite3_finalize(stmt) }
        var keys: Set<String> = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            if let key = columnText(stmt, 0) { keys.insert(key) }
        }
        return keys
    }

    // MARK: 自记（v5）

    /// 与 [range) 有交集的自记，按开始时间升序。
    public func diaryEntries(overlapping range: DateInterval) throws -> [DiaryEntryRecord] {
        try queue.sync {
            let stmt = try prepare("""
            SELECT id, start_at, end_at, label, created_at
            FROM diary_entry
            WHERE start_at < ? AND end_at > ?
            ORDER BY start_at ASC, id ASC;
            """)
            defer { sqlite3_finalize(stmt) }
            text(stmt, 1, Timestamp.string(from: range.end))
            text(stmt, 2, Timestamp.string(from: range.start))

            var rows: [DiaryEntryRecord] = []
            while true {
                let result = sqlite3_step(stmt)
                if result == SQLITE_DONE { break }
                guard result == SQLITE_ROW else {
                    throw DatabaseError.step(String(cString: sqlite3_errmsg(db)))
                }
                guard let startText = columnText(stmt, 1),
                      let startAt = Timestamp.date(from: startText),
                      let endText = columnText(stmt, 2),
                      let endAt = Timestamp.date(from: endText),
                      let createdText = columnText(stmt, 4),
                      let createdAt = Timestamp.date(from: createdText)
                else { continue }
                rows.append(DiaryEntryRecord(
                    id: sqlite3_column_int64(stmt, 0),
                    startAt: startAt,
                    endAt: endAt,
                    label: columnText(stmt, 3) ?? "",
                    createdAt: createdAt
                ))
            }
            return rows
        }
    }

    @discardableResult
    public func insertDiaryEntry(startAt: Date, endAt: Date, label: String,
                                 createdAt: Date = Date()) throws -> Int64 {
        try queue.sync {
            let stmt = try prepare("""
            INSERT INTO diary_entry (start_at, end_at, label, created_at)
            VALUES (?, ?, ?, ?);
            """)
            defer { sqlite3_finalize(stmt) }
            text(stmt, 1, Timestamp.string(from: startAt))
            text(stmt, 2, Timestamp.string(from: endAt))
            text(stmt, 3, label)
            text(stmt, 4, Timestamp.string(from: createdAt))
            try stepDone(stmt)
            return sqlite3_last_insert_rowid(db)
        }
    }

    /// 改一条自记的时间与内容。只动 `diary_entry`, `created_at` 保持首次写入的时刻。
    public func updateDiaryEntry(id: Int64, startAt: Date, endAt: Date, label: String) throws {
        try queue.sync {
            let stmt = try prepare("""
            UPDATE diary_entry SET start_at = ?, end_at = ?, label = ? WHERE id = ?;
            """)
            defer { sqlite3_finalize(stmt) }
            text(stmt, 1, Timestamp.string(from: startAt))
            text(stmt, 2, Timestamp.string(from: endAt))
            text(stmt, 3, label)
            sqlite3_bind_int64(stmt, 4, id)
            try stepDone(stmt)
        }
    }

    public func deleteDiaryEntry(id: Int64) throws {
        try queue.sync {
            let stmt = try prepare("DELETE FROM diary_entry WHERE id = ?;")
            defer { sqlite3_finalize(stmt) }
            sqlite3_bind_int64(stmt, 1, id)
            try stepDone(stmt)
        }
    }

    // MARK: 导入的 AI 分析结果

    /// 写入一次导入：一个批次 + 它的全部时间段，同一个事务。
    /// 同一天可以导入多次（重新分析、换个模型问），旧的批次不删——以后要对比改了什么还找得到。
    @discardableResult
    public func insertAnalysisRun(day: String,
                                  importedAt: Date = Date(),
                                  source: String,
                                  summary: String,
                                  highlights: [String],
                                  rawJSON: String,
                                  intervals: [ParsedAnalysisInterval]) throws -> Int64 {
        try queue.sync {
            let highlightsText: String?
            if highlights.isEmpty {
                highlightsText = nil
            } else if let data = try? JSONEncoder().encode(highlights) {
                highlightsText = String(data: data, encoding: .utf8)
            } else {
                highlightsText = nil
            }

            try exec("BEGIN IMMEDIATE;")
            do {
                let run = try prepare("""
                INSERT INTO analysis_run (day, imported_at, source, interval_count, summary, highlights, raw_json)
                VALUES (?, ?, ?, ?, ?, ?, ?);
                """)
                defer { sqlite3_finalize(run) }
                text(run, 1, day)
                text(run, 2, Timestamp.string(from: importedAt))
                text(run, 3, source)
                sqlite3_bind_int(run, 4, Int32(intervals.count))
                text(run, 5, summary)
                if let highlightsText {
                    text(run, 6, highlightsText)
                } else {
                    sqlite3_bind_null(run, 6)
                }
                text(run, 7, rawJSON)
                try stepDone(run)

                let runID = sqlite3_last_insert_rowid(db)

                let item = try prepare("""
                INSERT INTO analysis_interval (run_id, start_at, end_at, label, category, confidence, note)
                VALUES (?, ?, ?, ?, ?, ?, ?);
                """)
                defer { sqlite3_finalize(item) }
                for interval in intervals {
                    sqlite3_reset(item)
                    sqlite3_bind_int64(item, 1, runID)
                    text(item, 2, Timestamp.string(from: interval.startAt))
                    text(item, 3, Timestamp.string(from: interval.endAt))
                    text(item, 4, interval.label)
                    text(item, 5, interval.category.rawValue)
                    if let confidence = interval.confidence {
                        sqlite3_bind_double(item, 6, confidence)
                    } else {
                        sqlite3_bind_null(item, 6)
                    }
                    if let note = interval.note {
                        text(item, 7, note)
                    } else {
                        sqlite3_bind_null(item, 7)
                    }
                    try stepDone(item)
                }

                try exec("COMMIT;")
                return runID
            } catch {
                try? exec("ROLLBACK;")
                throw error
            }
        }
    }

    /// 某一天的全部导入批次，按导入时间倒序（最新的在前）。
    public func analysisRuns(day: String) throws -> [AnalysisRunRecord] {
        try queue.sync {
            let stmt = try prepare("""
            SELECT id, day, imported_at, source, interval_count, summary, highlights, raw_json
            FROM analysis_run WHERE day = ?
            ORDER BY imported_at DESC, id DESC;
            """)
            defer { sqlite3_finalize(stmt) }
            text(stmt, 1, day)

            var rows: [AnalysisRunRecord] = []
            while true {
                let result = sqlite3_step(stmt)
                if result == SQLITE_DONE { break }
                guard result == SQLITE_ROW else {
                    throw DatabaseError.step(String(cString: sqlite3_errmsg(db)))
                }
                guard let importedText = columnText(stmt, 2),
                      let importedAt = Timestamp.date(from: importedText)
                else { continue }
                let highlights: [String]
                if let text = columnText(stmt, 6), let data = text.data(using: .utf8),
                   let decoded = try? JSONDecoder().decode([String].self, from: data) {
                    highlights = decoded
                } else {
                    highlights = []
                }
                rows.append(AnalysisRunRecord(
                    id: sqlite3_column_int64(stmt, 0),
                    day: columnText(stmt, 1) ?? day,
                    importedAt: importedAt,
                    source: columnText(stmt, 3) ?? "",
                    intervalCount: Int(sqlite3_column_int(stmt, 4)),
                    summary: columnText(stmt, 5) ?? "",
                    highlights: highlights,
                    rawJSON: columnText(stmt, 7) ?? ""
                ))
            }
            return rows
        }
    }

    /// 某一批次的时间段，按开始时间升序。
    public func analysisIntervals(runID: Int64) throws -> [AnalysisIntervalRecord] {
        try queue.sync {
            let stmt = try prepare("""
            SELECT id, run_id, start_at, end_at, label, category, confidence, note
            FROM analysis_interval WHERE run_id = ?
            ORDER BY start_at ASC, id ASC;
            """)
            defer { sqlite3_finalize(stmt) }
            sqlite3_bind_int64(stmt, 1, runID)

            var rows: [AnalysisIntervalRecord] = []
            while true {
                let result = sqlite3_step(stmt)
                if result == SQLITE_DONE { break }
                guard result == SQLITE_ROW else {
                    throw DatabaseError.step(String(cString: sqlite3_errmsg(db)))
                }
                guard let startText = columnText(stmt, 2),
                      let startAt = Timestamp.date(from: startText),
                      let endText = columnText(stmt, 3),
                      let endAt = Timestamp.date(from: endText)
                else { continue }
                let confidence: Double? = sqlite3_column_type(stmt, 6) == SQLITE_NULL
                    ? nil : sqlite3_column_double(stmt, 6)
                rows.append(AnalysisIntervalRecord(
                    id: sqlite3_column_int64(stmt, 0),
                    runID: sqlite3_column_int64(stmt, 1),
                    startAt: startAt,
                    endAt: endAt,
                    label: columnText(stmt, 4) ?? "",
                    category: PageCategory(rawValue: columnText(stmt, 5) ?? "") ?? .unknown,
                    confidence: confidence,
                    note: columnText(stmt, 7)
                ))
            }
            return rows
        }
    }

    // MARK: meta（心跳/游标）

    public func setMeta(_ key: String, _ value: String) throws {
        try queue.sync {
            let stmt = try prepare("""
            INSERT INTO meta (key, value) VALUES (?, ?)
            ON CONFLICT(key) DO UPDATE SET value = excluded.value;
            """)
            defer { sqlite3_finalize(stmt) }
            text(stmt, 1, key)
            text(stmt, 2, value)
            try stepDone(stmt)
        }
    }

    public func meta(_ key: String) throws -> String? {
        try queue.sync {
            let stmt = try prepare("SELECT value FROM meta WHERE key = ?;")
            defer { sqlite3_finalize(stmt) }
            text(stmt, 1, key)
            guard sqlite3_step(stmt) == SQLITE_ROW else { return nil }
            return columnText(stmt, 0)
        }
    }

    public func metaDate(_ key: String) throws -> Date? {
        guard let raw = try meta(key) else { return nil }
        return Timestamp.date(from: raw)
    }

    // MARK: monitor_session

    @discardableResult
    public func startMonitorSession(at date: Date) throws -> Int64 {
        try queue.sync {
            let stmt = try prepare("INSERT INTO monitor_session (started_at, ended_at, paused_seconds, note) VALUES (?, NULL, 0, NULL);")
            defer { sqlite3_finalize(stmt) }
            text(stmt, 1, Timestamp.string(from: date))
            try stepDone(stmt)
            return sqlite3_last_insert_rowid(db)
        }
    }

    public func finishMonitorSession(id: Int64, at date: Date, pausedSeconds: Int, note: String?) throws {
        try queue.sync {
            let stmt = try prepare("UPDATE monitor_session SET ended_at = ?, paused_seconds = ?, note = ? WHERE id = ?;")
            defer { sqlite3_finalize(stmt) }
            text(stmt, 1, Timestamp.string(from: date))
            sqlite3_bind_int64(stmt, 2, Int64(max(0, pausedSeconds)))
            text(stmt, 3, note)
            sqlite3_bind_int64(stmt, 4, id)
            try stepDone(stmt)
        }
    }

    public func closeOrphanSessions(at date: Date, note: String) throws {
        try queue.sync {
            let stmt = try prepare("UPDATE monitor_session SET ended_at = ?, note = ? WHERE ended_at IS NULL;")
            defer { sqlite3_finalize(stmt) }
            text(stmt, 1, Timestamp.string(from: date))
            text(stmt, 2, note)
            try stepDone(stmt)
        }
    }

    public func openSessions() throws -> [MonitorSessionRecord] {
        try sessions(whereClause: "ended_at IS NULL")
    }

    /// 全部会话（Phase 2 统计会用；测试用于校验暂停秒数）。
    public func allSessions() throws -> [MonitorSessionRecord] {
        try sessions(whereClause: "1 = 1")
    }

    private func sessions(whereClause: String) throws -> [MonitorSessionRecord] {
        try queue.sync {
            let stmt = try prepare("SELECT id, started_at, ended_at, paused_seconds, note FROM monitor_session WHERE \(whereClause) ORDER BY id ASC;")
            defer { sqlite3_finalize(stmt) }
            var rows: [MonitorSessionRecord] = []
            while sqlite3_step(stmt) == SQLITE_ROW {
                guard let startText = columnText(stmt, 1),
                      let started = Timestamp.date(from: startText) else { continue }
                rows.append(MonitorSessionRecord(
                    id: sqlite3_column_int64(stmt, 0),
                    startedAt: started,
                    endedAt: columnText(stmt, 2).flatMap(Timestamp.date(from:)),
                    pausedSeconds: Int(sqlite3_column_int64(stmt, 3)),
                    note: columnText(stmt, 4)
                ))
            }
            return rows
        }
    }

    // MARK: 维护

    public func checkpoint() {
        queue.sync {
            _ = try? exec("PRAGMA wal_checkpoint(TRUNCATE);")
        }
    }

    private func prepare(_ sql: String) throws -> OpaquePointer? {
        guard let db else { throw DatabaseError.prepare("数据库已关闭") }
        var stmt: OpaquePointer?
        let result = sqlite3_prepare_v2(db, sql, -1, &stmt, nil)
        guard result == SQLITE_OK else {
            throw DatabaseError.prepare(String(cString: sqlite3_errmsg(db)))
        }
        return stmt
    }

    private func stepDone(_ stmt: OpaquePointer?) throws {
        guard sqlite3_step(stmt) == SQLITE_DONE else {
            let message = db.map { String(cString: sqlite3_errmsg($0)) } ?? "unknown"
            throw DatabaseError.step(message)
        }
    }
}
