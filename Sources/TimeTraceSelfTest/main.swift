import Foundation

// 自测入口：swift run TimeTraceSelfTest（或 ./test.sh）。
// 覆盖：状态机（去重/闲置/睡眠/锁屏/暂停/崩溃封口/时钟回拨）、统计裁剪、SQLite 读写。
let harness = TestHarness()
runMonitorEngineTests(harness)
runStatisticsTests(harness)
runDatabaseTests(harness)
runChromeProtocolTests(harness)
runTabMonitorTests(harness)
runPageDatabaseTests(harness)
runPageStatisticsTests(harness)
runPageCategoryTests(harness)
runCategoryTests(harness)
runBoardTests(harness)
runDiaryTests(harness)
runSupportTests(harness)
runSettingsTests(harness)
runLocalizationTests(harness)
runAnalysisTests(harness)
exit(harness.finish())
