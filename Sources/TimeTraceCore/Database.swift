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

public struct MonitorSessionRecord: Identifiable, Equatable, Sendable {
    public let id: Int64
    public let startedAt: Date
    public let endedAt: Date?
    public let pausedSeconds: Int
    public let note: String?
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
    /// v2 = Phase 2（page_usage/page_gap）。迁移只增不改，老用户数据不得丢失。
    public static let schemaVersion = 2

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

    public func userVersion() throws -> Int {
        try queue.sync {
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
            guard
                let startedText = columnText(stmt, 3),
                let startedAt = Timestamp.date(from: startedText),
                let createdText = columnText(stmt, 6),
                let createdAt = Timestamp.date(from: createdText)
            else { continue }

            let endedText = columnText(stmt, 4)
            records.append(AppUsageRecord(
                id: sqlite3_column_int64(stmt, 0),
                appName: columnText(stmt, 1) ?? "未知应用",
                bundleID: columnText(stmt, 2),
                startedAt: startedAt,
                endedAt: endedText.flatMap(Timestamp.date(from:)),
                durationSeconds: Int(sqlite3_column_int64(stmt, 5)),
                createdAt: createdAt
            ))
        }
        return records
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
            INSERT INTO page_usage (app_usage_id, url, title, domain, host, started_at, ended_at, duration_seconds, created_at)
            VALUES (?, ?, ?, ?, ?, ?, NULL, 0, ?);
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
        SELECT id, app_usage_id, url, title, domain, host, started_at, ended_at, duration_seconds, created_at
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
                createdAt: createdAt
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
