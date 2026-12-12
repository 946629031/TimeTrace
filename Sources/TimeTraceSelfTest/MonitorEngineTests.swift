import Foundation
import TimeTraceCore

func runMonitorEngineTests(_ t: TestHarness) {
    func makeEngine(idle: Double = 180, heartbeat: Double = 15) throws -> (MonitorEngine, TimeTraceDatabase, FakeClock) {
        let db = try TimeTraceDatabase(path: ":memory:")
        let clock = FakeClock()
        let engine = MonitorEngine(database: db, clock: clock, idleThreshold: idle, heartbeatInterval: heartbeat)
        return (engine, db, clock)
    }

    t.test("启动时记录当前前台应用") {
        let (engine, db, clock) = try makeEngine()
        engine.bootstrap(frontmost: safari, idleSeconds: 0)

        let open = try db.openSegments()
        t.equal(open.count, 1)
        t.equal(open.first?.appName, "Safari")
        t.equal(engine.status, .running)
        t.equal(engine.currentApp, safari)

        clock.advance(3)
        t.equal(engine.liveSeconds, 3)
        engine.shutdown()
    }

    t.test("切换应用：上一条结束、新一条开始") {
        let (engine, db, clock) = try makeEngine()
        engine.bootstrap(frontmost: safari, idleSeconds: 0)
        clock.advance(10)
        engine.noteFrontmost(chrome)
        clock.advance(5)

        let records = try db.records(overlapping: recentRange(now: clock.now))
        t.equal(records.count, 2)
        let safariRow = try t.unwrap(records.first { $0.appName == "Safari" })
        t.equal(safariRow.durationSeconds, 10)
        t.expect(safariRow.endedAt != nil, "Safari 应已结束")
        let chromeRow = try t.unwrap(records.first { $0.appName == "Google Chrome" })
        t.expect(chromeRow.isOpen, "Chrome 应为进行中")
        t.equal(chromeRow.durationSeconds, 0)
        engine.shutdown()
    }

    t.test("同一应用连续激活不产生重复行") {
        let (engine, db, clock) = try makeEngine()
        engine.bootstrap(frontmost: safari, idleSeconds: 0)
        clock.advance(2)
        engine.noteFrontmost(safari)
        engine.noteFrontmost(safari)
        clock.advance(3)

        t.equal(try db.segmentCount(), 1)
        t.equal(try db.openSegments().count, 1)
        t.equal(engine.liveSeconds, 5)
        engine.shutdown()
    }

    t.test("快速切换产生的 <1 秒片段不落库") {
        let (engine, db, clock) = try makeEngine()
        engine.bootstrap(frontmost: safari, idleSeconds: 0)
        clock.advance(0.2)
        engine.noteFrontmost(chrome)
        clock.advance(5)

        t.equal(try db.segmentCount(), 1)
        t.equal(try db.openSegments().first?.appName, "Google Chrome")
        engine.shutdown()
    }

    t.test("闲置：在闲置起点封口，闲置时间不计入") {
        let (engine, db, clock) = try makeEngine()
        engine.bootstrap(frontmost: safari, idleSeconds: 0)
        clock.advance(230)                    // 使用 30 秒后离开 200 秒
        engine.tick(idleSeconds: 200)

        t.equal(engine.status, .idle)
        let records = try db.records(overlapping: recentRange(now: clock.now))
        t.equal(records.count, 1)
        let row = try t.unwrap(records.first)
        t.expect(!row.isOpen, "闲置后片段应结束")
        t.equal(row.durationSeconds, 30)
        t.equal(row.endedAt, clock.now.addingTimeInterval(-200))
        engine.shutdown()
    }

    t.test("闲置后恢复：重新记录，并采用最新前台应用") {
        let (engine, db, clock) = try makeEngine()
        engine.bootstrap(frontmost: safari, idleSeconds: 0)
        clock.advance(230)
        engine.tick(idleSeconds: 200)
        t.equal(engine.status, .idle)

        engine.noteFrontmost(chrome)          // 闲置期间切应用：不写库
        t.equal(engine.status, .idle)
        engine.tick(idleSeconds: 1)           // 用户回来了

        t.equal(engine.status, .running)
        t.equal(engine.currentApp, chrome)
        clock.advance(7)
        engine.noteFrontmost(terminal)

        let rows = try db.records(overlapping: recentRange(now: clock.now))
        let chromeRows = rows.filter { $0.appName == "Google Chrome" }
        t.equal(chromeRows.count, 1)
        t.equal(chromeRows.first?.durationSeconds, 7)
        engine.shutdown()
    }

    t.test("暂停：立即停止写库，恢复后继续") {
        let (engine, db, clock) = try makeEngine()
        engine.bootstrap(frontmost: safari, idleSeconds: 0)
        clock.advance(10)
        engine.setPaused(true)

        t.equal(engine.status, .paused)
        t.equal(try db.openSegments().count, 0)
        t.equal(try db.segmentCount(), 1)

        clock.advance(300)
        engine.noteFrontmost(chrome)
        t.equal(try db.segmentCount(), 1, "暂停期间切换应用不得写库")

        engine.setPaused(false)
        clock.advance(4)
        engine.noteFrontmost(terminal)

        let rows = try db.records(overlapping: recentRange(now: clock.now))
        t.equal(rows.count, 3)
        t.equal(rows.first { $0.appName == "Google Chrome" }?.durationSeconds, 4)
        engine.shutdown()
    }

    t.test("睡眠/唤醒：睡眠封口，唤醒后等待输入") {
        let (engine, db, clock) = try makeEngine()
        engine.bootstrap(frontmost: safari, idleSeconds: 0)
        clock.advance(10)
        engine.beginSleep()

        t.equal(engine.status, .asleep)
        t.equal(try db.openSegments().count, 0)

        clock.advance(3600)
        engine.noteFrontmost(chrome)
        t.equal(try db.segmentCount(), 1, "睡眠期间不得写库")

        engine.endSleep()
        t.equal(engine.status, .idle)

        engine.tick(idleSeconds: 1)
        t.equal(engine.status, .running)
        t.equal(engine.currentApp, chrome)

        clock.advance(5)
        engine.beginSleep()
        let rows = try db.records(overlapping: recentRange(now: clock.now, seconds: 14400))
        t.equal(rows.first { $0.appName == "Google Chrome" }?.durationSeconds, 5)
        engine.shutdown()
    }

    t.test("锁屏/解锁：锁屏封口，解锁后等待输入") {
        let (engine, db, clock) = try makeEngine()
        engine.bootstrap(frontmost: safari, idleSeconds: 0)
        clock.advance(12)
        engine.lockScreen()
        t.equal(engine.status, .locked)
        t.equal(try db.openSegments().count, 0)

        clock.advance(60)
        engine.unlockScreen()
        t.equal(engine.status, .idle)
        engine.tick(idleSeconds: 0)
        t.equal(engine.status, .running)
        t.equal(engine.currentApp, safari)
        engine.shutdown()
    }

    t.test("自身/系统 UI 不记录，且会结束上一条") {
        let (engine, db, clock) = try makeEngine()
        engine.bootstrap(frontmost: selfApp, idleSeconds: 0)
        t.equal(try db.segmentCount(), 0)

        engine.noteFrontmost(safari)
        clock.advance(5)
        engine.noteFrontmost(selfApp)
        t.equal(try db.openSegments().count, 0)

        let rows = try db.records(overlapping: recentRange(now: clock.now))
        t.equal(rows.first?.durationSeconds, 5)
        engine.shutdown()
    }

    t.test("崩溃恢复：按最后心跳封口") {
        let (engine, db, clock) = try makeEngine()
        engine.bootstrap(frontmost: safari, idleSeconds: 0)
        clock.advance(20)
        engine.tick(idleSeconds: 0)          // 触发心跳（间隔 15s）
        let heartbeat = try t.unwrap(try db.metaDate("heartbeat_at"))

        clock.advance(100)
        let secondEngine = MonitorEngine(database: db, clock: clock)
        secondEngine.bootstrap(frontmost: nil, idleSeconds: 0)

        let rows = try db.records(overlapping: recentRange(now: clock.now, seconds: 14400))
        let sealed = try t.unwrap(rows.first { $0.appName == "Safari" })
        t.expect(!sealed.isOpen, "孤儿记录应被封闭")
        t.equal(sealed.endedAt, heartbeat)
        t.equal(sealed.durationSeconds, 20)
        secondEngine.shutdown()
    }

    t.test("崩溃且无心跳：0 秒孤儿记录被删除") {
        let (engine, db, clock) = try makeEngine()
        _ = try db.insertOpenSegment(appName: "Safari", bundleID: "com.apple.Safari", startedAt: clock.now)
        clock.advance(5)
        engine.bootstrap(frontmost: nil, idleSeconds: 0)
        t.equal(try db.segmentCount(), 0)
        engine.shutdown()
    }

    t.test("正常退出：封口、结束会话并记录暂停秒数") {
        let (engine, db, clock) = try makeEngine()
        engine.bootstrap(frontmost: safari, idleSeconds: 0)
        clock.advance(9)
        engine.setPaused(true)
        clock.advance(30)
        engine.shutdown()

        t.equal(try db.openSegments().count, 0)
        t.equal(try db.openSessions().count, 0)
        let sessions = try db.allSessions()
        t.equal(sessions.count, 1)
        t.equal(sessions.first?.pausedSeconds, 30)
        t.equal(sessions.first?.note, "正常退出")
    }

    t.test("闲置中暂停再恢复：仍等待输入") {
        let (engine, db, clock) = try makeEngine()
        engine.bootstrap(frontmost: safari, idleSeconds: 0)
        clock.advance(200)
        engine.tick(idleSeconds: 200)
        t.equal(engine.status, .idle)

        engine.setPaused(true)
        t.equal(engine.status, .paused)
        engine.setPaused(false)
        t.equal(engine.status, .idle, "仍闲置，不应立即计时")
        t.equal(try db.openSegments().count, 0)

        engine.tick(idleSeconds: 2)
        t.equal(engine.status, .running)
        t.equal(try db.openSegments().count, 1)
        engine.shutdown()
    }

    t.test("墙钟回拨不产生负数时长") {
        let (engine, db, clock) = try makeEngine()
        engine.bootstrap(frontmost: safari, idleSeconds: 0)
        clock.advance(10)
        clock.shiftWallClock(-3600)          // 系统时间回拨 1 小时
        engine.noteFrontmost(chrome)

        let rows = try db.records(overlapping: recentRange(now: clock.now, seconds: 14400))
        let safariRow = try t.unwrap(rows.first { $0.appName == "Safari" })
        t.equal(safariRow.durationSeconds, 10)
        engine.shutdown()
    }
}
