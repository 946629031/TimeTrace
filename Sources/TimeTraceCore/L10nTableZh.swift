import Foundation

/// 中文文案表。所有 key 必须在这里齐全 —— zh 是回落语言, 缺了别处也兜不住。
///
/// 维护规则 (自测 runLocalizationTests 会拦):
/// - zh 与 en 的 key 集合必须完全一致, 增删 key 两边同步;
/// - 值不能是空串;
/// - 带参数的 key 用 printf 占位符 (%@ / %d / %02d), 中英文参数顺序不一致时
///   在 en 里用 %1$@ 这种带序号的写法重排。
public enum L10nTable {

    public static let zh: [String: String] = [
        // MARK: 通用
        "app.name": "时迹",
        "app.unknown": "未知应用",
        "common.today": "今天",
        "common.app": "应用",
        "common.recorded": "已记录",
        "common.classified": "已归类",
        "common.cancel": "取消",
        "common.close": "关闭",
        "common.save": "保存",
        "common.copy": "复制",
        "common.copied": "已复制",
        "common.open": "打开",
        "common.settings": "设置",
        "common.deleteEntry": "删除这条自记",
        "common.updateToNow": "更新到当前时间",
        "common.editTimes": "修改开始 / 结束时间…",
        "common.copyAddress": "复制地址",
        "common.openInBrowser": "在浏览器中打开",
        "common.openBrowserHelp": "在默认浏览器里打开这个地址",

        // MARK: 页签
        "tab.board": "看板",
        "tab.detail": "明细",
        "tab.diary": "自记",
        "tab.help": "看板看整体, 明细逐条对账, 自记记自己说的这段时间在做什么",

        // MARK: 状态
        "status.running": "运行中",
        "status.paused": "已暂停",
        "status.idle": "闲置中",
        "status.asleep": "睡眠中",
        "status.locked": "锁屏中",

        // MARK: 时长
        "dur.sec": "%d 秒",
        "dur.min": "%d 分",
        "dur.min.sec": "%d 分 %d 秒",
        "dur.hour.min": "%d 小时 %02d 分",

        // MARK: 分类
        "cat.study": "学习",
        "cat.work": "工作",
        "cat.entertainment": "娱乐",
        "cat.unknown": "未分类",

        // MARK: 间隙原因
        "gap.noTabEvent": "扩展未上报",
        "gap.unsupportedURL": "非网页页面",
        "gap.missingData": "页面信息缺失",

        // MARK: 顶栏
        "header.recording": "正在记录 %@",
        "header.idlePaused": "闲置超过阈值, 暂停计入",
        "header.resume": "恢复记录",
        "header.pause": "暂停记录",
        "header.resumeHelp": "恢复记录前台应用使用时长",
        "header.pauseHelp": "暂停记录, 所有计时立即停止",

        // MARK: 日期工具条
        "toolbar.prevDay": "前一天",
        "toolbar.nextDay": "后一天",
        "toolbar.backToToday": "回到今天",
        "toolbar.export": "导出",
        "toolbar.exportHelp": "把这一天的数据导出成 JSON, 附带交给 AI 的提示词",
        "toolbar.import": "导入",
        "toolbar.importHelp": "导入 AI 分析好的 JSON (只写库, 暂不显示)",
        "toolbar.privacyNote": "仅统计前台应用 · 闲置不计入 · 数据只保存在本机",

        // MARK: 排行
        "ranking.apps": "应用",
        "ranking.sites": "网站",
        "ranking.help": "左栏一次只看一个排行; 想上下一起看, 可在设置里换成「上下堆叠」",

        // MARK: 汇总栏
        "summary.effectiveToday": "今日有效时长",
        "summary.effectiveDay": "当日有效时长",
        "summary.appsCount": "%d 个应用",
        "summary.categoryToday": "今日分类",
        "summary.categoryDay": "当日分类",
        "summary.classifiedNote": "%@ 已归类",
        "summary.byApp": "按应用",
        "summary.sitesRanking": "网站排行",
        "summary.sitesEmpty": "没有网站明细 (扩展未上报或只访问了非网页页面)",
        "summary.sitesEmptyDay": "这一天还没有标签页记录",
        "summary.chromeShare": "占 Chrome 时长",
        "summary.topPages": "页面 Top",
        "summary.reconcile": "Chrome %@ = 网站 %@ + 间隙 %@ + 未归类 %@",
        "summary.gapBreakdown": "间隙构成: ",
        "summary.unclassifiedNote": "未归类来自标签页切换瞬间、<1 秒噪声过滤和窗口失焦。",
        "summary.noRecordsToday": "今天还没有记录",
        "summary.noRecordsDay": "这一天没有记录",

        // MARK: 明细栏
        "detail.records": "明细记录",
        "detail.empty": "暂无记录",
        "detail.col.app": "应用",
        "detail.col.start": "开始",
        "detail.col.end": "结束",
        "detail.col.duration": "时长",
        "detail.ongoing": "进行中",
        "detail.chromeHint": "选中一条 Chrome 记录, 可在下方查看其标签页",
        "detail.chromeTabs": "Chrome 标签页",
        "detail.pageCount": "%d 段",
        "detail.emptyBeforeFirstPage": "这一段在当天最早的标签页记录 (%@) 之前, 那时扩展还没开始上报, 所以没有 URL / 标题。",
        "detail.emptyNoTabData": "该时段没有标签页数据 (扩展未安装、未唤醒或页面不是 http/https)。",
        "detail.menu.page": "页面: %@",
        "detail.menu.appAll": "应用: %@ (该应用全部记录一起变)",

        // MARK: 右键分类
        "category.unavailable.noTabData": "该段没有标签页数据 (扩展未上报), 分不了类",
        "category.unavailable.chrome": "Chrome 按页面分类, 请在明细记录里右键标签页",

        // MARK: 错误提示
        "error.dbRead": "读取数据库失败: %@",
        "error.diary.writeSomethingAdd": "写点内容再添加",
        "error.diary.writeSomethingSave": "写点内容再保存",
        "error.diary.save": "保存失败: %@",
        "error.diary.delete": "删除自记失败: %@",
        "error.diary.endBeforeStart": "结束时间不能早于开始时间",
        "error.diary.gone": "这条自记已经不在了",
        "error.diary.notYetStart": "现在还没到这条的开始时间 (%@), 没法往后延。",
        "error.diary.alreadyNow": "结束时间已经是现在了",
        "error.categoryWrite": "写入分类失败: %@",
        "error.import.db": "写入数据库失败: %@",

        // MARK: 自记页
        "diary.title": "自记",
        "diary.subtitleToday": "记下今天每一段在做什么",
        "diary.subtitleDay": "记下这一天每一段在做什么",
        "diary.startTime": "开始时间",
        "diary.endTime": "结束时间",
        "diary.markStart": "开始记录",
        "diary.markEnd": "记录结束",
        "diary.content": "事件内容",
        "diary.contentPlaceholder": "学习 / 休息 / 看抖音",
        "diary.add": "添加",
        "diary.privacyNote": "这些记录只存在本机, 和自动采集的应用时长分开存, 互不影响。",
        "diary.markStartHelp": "把此刻填进开始时间",
        "diary.markEndHelp": "把此刻填进结束时间",
        "diary.markStartHelpSet": "开始时间已记为 %@; 再点一次更新为此刻",
        "diary.markEndHelpSet": "结束时间已记为 %@; 再点一次更新为此刻",
        "diary.total": "合计 %@",
        "diary.markEndError": "结束时间不能早于开始时间: 先点「开始记录」, 或把开始时间调早一点。",
        "diary.empty": "这一天还没有自记",
        "diary.emptyHint": "左边填好开始、结束和内容, 点「添加」就会画到这条时间轴上。",
        "diary.list.title": "自记",
        "diary.list.deleteHint": "右键一条可删除",
        "diary.list.empty": "没有记录",
        "diary.list.countZero": "共 0 条",
        "diary.list.count": "%d 条 · 合计 %@",
        "diary.block.stretched": "短事件按最小高度显示",

        // MARK: 自记编辑弹窗
        "diaryEditor.title": "修改自记",
        "diaryEditor.original": "原先 %@ – %@ · %@",

        // MARK: 看板
        "board.total": "总时长",
        "board.segmentCount": "%d 段记录",
        "board.classifiedLeft": "还剩 %@",
        "board.sites": "站点",
        "board.siteCount": "%d 个站点",
        "board.appsNote": "按分类着色",
        "board.sitesNote": "Chrome 内",
        "board.ringHelp": "把鼠标放到某一段上, 看这一类占了多少",
        "board.hours24": "24 小时",
        "board.hours24Note": "按整点活跃时长",
        "board.peakHour": "集中在 %d 点",
        "board.week": "近 7 天",
        "board.weekNote": "以所选日结束",
        "board.weekBest": "最多 %@ %@",
        "board.barHelp": "%@ · %@ · 点击查看",

        // MARK: 导出弹窗
        "export.title": "导出 %@ 的数据",
        "export.subtitle": "文件里已经写好「这些是什么数据、要返回什么格式」, 整份发给 AI 就行。",
        "export.stat.recorded": "记录时长",
        "export.stat.apps": "应用片段",
        "export.stat.pages": "标签页",
        "export.stat.gaps": "间隙",
        "export.stat.diary": "自记",
        "export.omitted": "页面太多, 已省略 %d 条较短的标签页 (保留占时最久的 %d 条)。",
        "export.empty": "这一天还没有记录, 导出的文件只有提示词。",
        "export.prompt": "提示词",
        "export.promptNote": "已写进 JSON 的 prompt 字段",
        "export.savedTo": "已保存到 %@",
        "export.reveal": "在访达中显示",
        "export.saveNote": "存成本地 .json, 不联网、不上传。",
        "export.save": "保存 JSON…",
        "export.saveAgain": "再存一份…",
        "export.panel.title": "保存这一天的时间记录",
        "export.panel.message": "这个文件可以直接发给 AI 分析。",
        "export.error.read": "这一天的数据读不出来: %@",
        "export.error.write": "写文件失败: %@",

        // MARK: 导入弹窗
        "import.title": "导入 AI 分析结果",
        "import.subtitle": "把 agent 按提示词返回的 JSON 粘进来, 或选择文件。只写库, 暂时不在界面上显示。",
        "import.chooseFile": "选择文件…",
        "import.fillSample": "填入示例",
        "import.clear": "清空",
        "import.placeholder": "粘贴 agent 返回的 JSON: 可以带 json 代码块围栏, 也可以直接是纯 JSON。",
        "import.requirements": "要求: day 为 yyyy-MM-dd; intervals 按时间升序、不重叠; start / end 用 HH:mm 或 HH:mm:ss。",
        "import.previewTitle": "准备导入 %@",
        "import.previewCount": "%d 段 · 合计 %@",
        "import.done": "已写入 %@",
        "import.doneCount": "%d 段 · %@ · 第 %d 次导入",
        "import.doneNote": "结果存在数据库里, 暂时不在看板或明细里显示; 同一段数据重复导入会多一个批次, 旧批次不删。",
        "import.footerNote": "写入前会先校验时间是否重叠、是否超出当天。",
        "import.back": "返回修改",
        "import.confirm": "确认导入",
        "import.again": "再导入一份",
        "import.check": "检查",
        "import.panel.title": "选择分析结果 JSON",
        "import.error.parse": "解析失败: %@",
        "import.error.fileRead": "读文件失败: %@",
        "import.source.paste": "粘贴",
        "import.source.sample": "示例",

        // MARK: 导入校验 (core 抛给界面展示)
        "import.err.empty": "内容是空的, 先把 agent 返回的 JSON 粘进来。",
        "import.err.notJSON": "这段内容不是合法的 JSON 对象, 检查一下是不是漏了引号或括号。",
        "import.err.missingDay": "缺少 day 字段 (形如 2026-12-13), 不知道这段分析属于哪一天。",
        "import.err.badDay": "day 字段「%@」不是 yyyy-MM-dd 格式的日期。",
        "import.err.missingIntervals": "缺少 intervals 数组, 没有可导入的时间段。",
        "import.err.emptyIntervals": "intervals 是空的, 没有可导入的时间段。",
        "import.err.badInterval": "第 %d 段有问题: %@",
        "import.err.overlap": "时间段重叠了: 有一段从 %@ 开始, 但上一段到 %@ 才结束。",
        "import.err.outOfDay": "第 %d 段 (%@–%@) 超出了这一天, 跨天的时间请拆成两段。",
        "import.reason.notObject": "不是一个对象。",
        "import.reason.missingStartEnd": "缺 start 或 end。",
        "import.reason.badTime": "时间「%@–%@」看不懂, 请用 HH:mm。",
        "import.reason.endBeforeStart": "结束时间不晚于开始时间。",
        "import.reason.emptyLabel": "label 是空的。",
        "import.reason.badTimeFormat": "时间格式不对",
        "import.reason.badSeconds": "秒数不对",
        "import.reason.onlyMidnight": "24 点只能写成 24:00",
        "import.reason.hourRange": "小时超出范围",
        "import.warn.badCategory": "第 %d 段的分类「%@」不认识, 按未分类存了。",
        "import.warn.confidence": "第 %d 段的 confidence 是 %@, 超出 0~1, 已夹到边界。",

        // MARK: 设置
        "settings.title": "设置",
        "settings.subtitle": "只改这台机器上的显示方式, 不动任何记录。",
        "settings.footer.immediate": "改动立即生效 · 只保存在本机",
        "settings.footer.future": "闲置阈值、开机自启等设置后续加在这里。",
        "settings.section.general": "通用",
        "settings.language.title": "语言",
        "settings.language.desc": "切换整个界面的语言, 立即生效。",
        "settings.section.detail": "明细",
        "settings.ranking.title": "左栏排行",
        "settings.ranking.desc": "「按应用」和「网站排行」在左栏里怎么摆。",
        "layout.tabs": "分段切换",
        "layout.stacked": "上下堆叠",
        "layout.tabs.summary": "左栏顶部加一个切换器, 一次只看「应用」或「网站」, 列表能长一些。",
        "layout.stacked.summary": "应用排行与网站排行上下连着排, 同一次滚动里都能看到。",
        "settings.preview.feishu": "飞书",

        // MARK: 菜单栏
        "menu.summaryToday": "今日 %@",
        "menu.status": "状态: %@",
        "menu.openWindow": "打开主窗口",
        "menu.exportDay": "导出某天数据…",
        "menu.importAnalysis": "导入分析结果…",
        "menu.quit": "退出时迹",
        "menu.accessibility": "时迹",
        "menu.tooltip": "时迹 TimeTrace",
        "menu.tooltipDetail": "时迹 · 今日 %@ · %@",

        // MARK: 窗口标题与弹窗
        "window.main": "时迹 TimeTrace",
        "window.settings": "设置",
        "fatal.db.title": "无法打开数据库",
        "fatal.db.detail": "%@\n\n路径: %@",
        "fatal.quit": "退出",

        // MARK: 日期格式 (给 DateFormatter 的 dateFormat, 不是展示文案)
        "date.format.long": "yyyy 年 M 月 d 日",
        "date.format.weekday": "M 月 d 日 EEEE",

        // MARK: 导入示例 JSON 里的样例内容
        "sample.summary": "示例: 写代码 → 看视频 → 午休",
        "sample.label1": "写时迹的导出功能",
        "sample.note1": "依据 Cursor 与 Chrome 记录",
        "sample.label2": "看 B 站视频",
        "sample.label3": "午休",
        "sample.highlight": "上午最专注",
    ]
}
