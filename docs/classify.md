# 分类：离线打标契约

时迹**不做自动分类**，也不在运行时联网。分类由人（或人指挥的 coding agent）离线完成：
读库 → 判断 → 写库。App 只负责存、展示、以及让人在界面里右键改。

这份文档就是「离线打标」的唯一契约。改表结构或可选值时必须同步改这里。

## 1. 数据在哪

数据库：`~/Library/Application Support/com.timetrace.TimeTrace/timetrace.sqlite3`（WAL 模式，
App 运行时也能写；只写数据，**不要执行 DDL**）。

分类挂在两处，覆盖的时间不重叠：

```sql
-- 页面分类：Chrome 里能拿到 URL 的时间
CREATE TABLE page_category (
  url        TEXT PRIMARY KEY,   -- 归一后的 URL，必须来自 page_usage.url_key
  category   TEXT NOT NULL,      -- study | work | entertainment | unknown
  source     TEXT NOT NULL,      -- agent | user
  updated_at TEXT NOT NULL
);

-- 应用分类：其它应用的时间（Chrome 除外，同浏览器里学习/娱乐混在一起）
CREATE TABLE app_category (
  app_key    TEXT PRIMARY KEY,   -- bundle id；没有 bundle id 时是 name:<小写应用名>
  category   TEXT NOT NULL,
  source     TEXT NOT NULL,
  updated_at TEXT NOT NULL
);
```

`app_usage` 里每一步都存了 `app_name` 和 `bundle_id`，**app_key 的算法是**
「有 `bundle_id` 就取原值，否则 `'name:' + lower(app_name)`」——自己拼的时候要保持一致，
或者直接用 App 界面里右键写出的那行当模板。

- `page_usage.url_key` 是**程序算好的**归一 URL。分类只认这个值，**不要自己拼 URL**：
  直接把库里 `url_key` 的原字符串抄过去即可（大小写、`www.`、跟踪参数都已经处理过）。
- `page_usage.url` 是原始 URL，`title` 是标签页标题，判断时看这两个，写入时用 `url_key`。

## 2. 可选值（只有四个）

| 值 | 含义 |
| --- | --- |
| `study` | 明确在学习：课程、教材、文档、刷题、技术文章、学习类视频 |
| `work` | 明确在工作：代码、需求、会议、公司内部系统、工作沟通 |
| `entertainment` | 明确在娱乐：影视综艺、游戏、音乐、短视频、消遣类内容 |
| `unknown` | 其余一切：社交、购物、新闻、判断不了、还没打标 |

`unknown` **不需要写入**——表里没有这一行就是未分类。想撤回某个结论就 `DELETE` 那行。

## 3. 四条硬约束

1. **不得覆盖 `source = 'user'` 的行**。用户在界面里手改的结论优先级最高。
2. **只写 `page_category` / `app_category` 两张表**。不要 `ALTER TABLE`、不要动 `page_usage`、
   `app_usage` 的原始记录。
3. **一次只处理「还没有结论」的行**，见下面的清单查询。
4. **Chrome 不要写 `app_category`**。它的时长全部由页面分类拆分，写应用级结论会被统计忽略，
   只会让人误会。

## 4. 待打标清单

```sql
SELECT p.url_key, MAX(p.title) AS title, p.domain,
       CAST(SUM(p.duration_seconds) AS INTEGER) AS seconds
FROM page_usage p
LEFT JOIN page_category c ON c.url = p.url_key
WHERE p.url_key IS NOT NULL AND c.url IS NULL
GROUP BY p.url_key
ORDER BY seconds DESC;
```

只看某一天时加时间条件（时间是 UTC ISO8601）：

```sql
  AND p.started_at >= '2026-12-12T00:00:00.000Z'
  AND p.started_at <  '2026-12-13T00:00:00.000Z'
```

### 待打标应用

```sql
SELECT CASE WHEN bundle_id IS NOT NULL AND bundle_id <> '' THEN bundle_id
            ELSE 'name:' || lower(app_name) END AS app_key,
       MAX(app_name) AS app_name,
       CAST(SUM(duration_seconds) AS INTEGER) AS seconds
FROM app_usage
GROUP BY app_key
ORDER BY seconds DESC;
```

排除已有结论的应用：把上面结果和 `SELECT app_key FROM app_category` 一比。
Chrome 的 bundle id（`com.google.Chrome` 等）直接跳过。

## 5. 写回

用 `INSERT ... ON CONFLICT`，`source = 'agent'`，时间用当前 UTC：

```sql
INSERT INTO page_category (url, category, source, updated_at)
VALUES ('https://example.com/a', 'study', 'agent', '2026-12-12T16:30:00.000Z')
ON CONFLICT(url) DO UPDATE SET
  category = excluded.category,
  source = excluded.source,
  updated_at = excluded.updated_at
WHERE page_category.source = 'agent';   -- 关键: 不动用户手改的行
```

应用分类同理，换成 `app_category` / `app_key`：

```sql
INSERT INTO app_category (app_key, category, source, updated_at)
VALUES ('com.example.editor', 'work', 'agent', '2026-12-12T16:30:00.000Z')
ON CONFLICT(app_key) DO UPDATE SET
  category = excluded.category,
  source = excluded.source,
  updated_at = excluded.updated_at
WHERE app_category.source = 'agent';
```

批量时可以把多条 `VALUES` 写在一起，最后加同一个 `ON CONFLICT ... WHERE`。

## 6. 判据建议

- **先看域名**：`github.com`、`stackoverflow.com`、`developer.mozilla.org` 基本是 `work`/`study`；
  `youtube.com`、`bilibili.com` 必须看标题，不能按域名一刀切。
- **同域名不同页面分开标**：`youtube.com/watch?v=A` 是课程、`?v=B` 是综艺，这正是分类挂在
  URL 而不是域名上的原因。
- **拿不准就留空**（不写行）。宁可显示「未分类」，也不要猜错——错一次会让人不信任整张报表。
- 标题是唯一的内容线索，**不要试图抓页面正文**（破隐私红线，也没必要）。

判应用看的是**应用本身干什么用**，不是看某一刻的具体内容：

- 编辑器 / 终端 / 设计工具 / 笔记 → 多半 `work`（写代码学习也算，交给用户自己判断）
- 聊天工具：工作沟通 `work`，私人闲聊 `entertainment`
- 视频客户端、游戏、音乐 → `entertainment`
- 拿不准就不写，留在「未分类」等用户右键。

## 7. 界面侧

- 「网站排行」每行显示该域名下**占时最久**的那一类标签；四个分类的时长在标题下方一行。
- 「今日分类」给出全天四类时长（Chrome 按页面拆，其它应用按应用拆，其余落「未分类」）。
- **明细记录每一行都能右键**：Chrome 行改的是该段占用最久的那个页面，其它应用改的是应用本身
  （整天该应用的记录一起变）。「按应用」列表同样可以右键。
- 右键选「未分类」= 删行（撤回结论），之后可以被重新打标。
- 界面写入的都带 `source = 'user'`，离线打标不得覆盖。
