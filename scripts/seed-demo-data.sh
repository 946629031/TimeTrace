#!/bin/bash
# 给 README 演示截图灌一份虚构数据到独立的临时库 (ADR-031/034)。
# 用法: ./scripts/seed-demo-data.sh /tmp/demo.sqlite3 [YYYY-MM-DD]
#   第二个参数是演示数据所在的本地日期, 默认今天。
# 库文件必须已由 App 建过 schema (先跑一次截图进程即可), 本脚本只 INSERT。
# 全部人名/应用名/域名为虚构 (example 域名), 不含真实使用记录。

set -euo pipefail

DB=${1:?用法: seed-demo-data.sh /path/to/db.sqlite3 [YYYY-MM-DD]}
DAY=${2:-$(date +%F)}

# epoch "HH:MM" [dayOffset] -> 本地时刻的 Unix 秒
epoch() {
  local hm=$1 off=${2:-0}
  local d sign="+"
  [ "$off" -lt 0 ] && sign=""
  d=$(date -j -v${sign}${off}d -f "%Y-%m-%d" "$DAY" +%F)
  date -j -f "%Y-%m-%d %H:%M" "$d $hm" +%s
}

# t "HH:MM" [dayOffset] -> 本地时刻转成库里统一存的 UTC ISO8601 (带毫秒)
t() {
  date -u -r "$(epoch "$1" "$2")" +"%Y-%m-%dT%H:%M:00.000Z"
}

# seg app bundle startLocal endLocal [dayOffset]  -- 插一条 app_usage
seg() {
  local app=$1 bundle=$2 s=$3 e=$4 off=${5:-0}
  local su eu du
  su=$(t "$s" "$off"); eu=$(t "$e" "$off")
  du=$(( $(epoch "$e" "$off") - $(epoch "$s" "$off") ))
  sqlite3 "$DB" "INSERT INTO app_usage(app_name,bundle_id,started_at,ended_at,duration_seconds,created_at)
    VALUES ('$app','$bundle','$su','$eu',$du,'$su');"
}

# page appUsageId url title startLocal endLocal [dayOffset]  -- 插一条 page_usage
page() {
  local aid=$1 url=$2 title=$3 s=$4 e=$5 off=${6:-0}
  local host su eu du
  host=$(echo "$url" | sed -E 's#https?://##; s#/.*##')
  su=$(t "$s" "$off"); eu=$(t "$e" "$off")
  du=$(( $(epoch "$e" "$off") - $(epoch "$s" "$off") ))
  sqlite3 "$DB" "INSERT INTO page_usage(app_usage_id,url,title,domain,host,started_at,ended_at,duration_seconds,created_at,url_key)
    VALUES ($aid,'$url','$title','$host','$host','$su','$eu',$du,'$su','$url');"
}

# diary startLocal endLocal label [dayOffset]
diary() {
  local s=$1 e=$2 label=$3 off=${4:-0}
  local su eu
  su=$(t "$s" "$off"); eu=$(t "$e" "$off")
  sqlite3 "$DB" "INSERT INTO diary_entry(start_at,end_at,label,created_at)
    VALUES ('$su','$eu','$label','$su');"
}

# ---- 应用分类 (Chrome 走页面分类, 不在这张表) ----
seed_categories() {
  sqlite3 "$DB" <<'SQL'
INSERT OR REPLACE INTO app_category(app_key,category,source,updated_at) VALUES
  ('dev.example.codepilot','work','agent','2026-12-13T02:00:00.000Z'),
  ('com.example.inkwriter','work','agent','2026-12-13T02:00:00.000Z'),
  ('com.example.stardraft','work','agent','2026-12-13T02:00:00.000Z'),
  ('com.example.musicbox','entertainment','agent','2026-12-13T02:00:00.000Z');
INSERT OR REPLACE INTO page_category(url,category,source,updated_at) VALUES
  ('https://code.example.dev/','work','agent','2026-12-13T02:00:00.000Z'),
  ('https://docs.example.dev/','study','agent','2026-12-13T02:00:00.000Z'),
  ('https://read.example.org/','study','agent','2026-12-13T02:00:00.000Z'),
  ('https://video.example.com/','entertainment','agent','2026-12-13T02:00:00.000Z');
SQL
}

# ---- 主日 (截图当天): 9h20m, 分类 94% ----
seed_main_day() {
  local off=${1:-0}
  # 应用段: Chrome 3h35 / CodePilot 2h13 / InkWriter 1h30 / StarDraft 1h22 / MusicBox 40m
  seg Chrome    com.google.Chrome        09:00 09:45 $off
  seg CodePilot dev.example.codepilot    09:45 11:30 $off
  seg Chrome    com.google.Chrome        11:30 12:15 $off
  seg Chrome    com.google.Chrome        13:30 14:30 $off
  seg InkWriter com.example.inkwriter    14:30 16:00 $off
  seg CodePilot dev.example.codepilot    16:00 16:28 $off
  seg StarDraft com.example.stardraft    16:28 17:50 $off
  seg Chrome    com.google.Chrome        17:50 18:55 $off
  seg MusicBox  com.example.musicbox     18:55 19:35 $off

  # 标签页段 (按 app_usage 顺序, id 是自增的, 用子查询按时间找)
  local a1 a2 a3 a4 a8
  a1=$(sqlite3 "$DB" "SELECT id FROM app_usage WHERE started_at='$(t 09:00 $off)';")
  a3=$(sqlite3 "$DB" "SELECT id FROM app_usage WHERE started_at='$(t 11:30 $off)';")
  a4=$(sqlite3 "$DB" "SELECT id FROM app_usage WHERE started_at='$(t 13:30 $off)';")
  a8=$(sqlite3 "$DB" "SELECT id FROM app_usage WHERE started_at='$(t 17:50 $off)';")
  page $a1 'https://code.example.dev/'  'Code Notes - Projects'            09:00 09:35 $off
  page $a1 'https://news.example.net/'  'Daily Digest - World News'        09:35 09:45 $off
  page $a3 'https://code.example.dev/'  'Code Notes - Reviews'             11:30 11:45 $off
  page $a3 'https://docs.example.dev/'  'API Handbook - Getting Started'   11:45 12:15 $off
  page $a4 'https://docs.example.dev/'  'API Handbook - Query Patterns'    13:30 13:45 $off
  page $a4 'https://read.example.org/'  'Longform Reading - Essays'        13:45 14:30 $off
  page $a8 'https://video.example.com/' 'Video Course - SwiftUI Deep Dive' 17:50 18:30 $off
  page $a8 'https://news.example.net/'  'Daily Digest - Tech Roundup'      18:30 18:55 $off

  # 自记 (不影响统计)
  diary 09:00 11:30 'Deep work: refactored the export pipeline' $off
  diary 12:15 13:30 'Lunch and a short walk'                    $off
  diary 14:30 16:00 'Drafted chapter 3 of the design doc'       $off
  diary 18:55 19:35 'Evening radio, wrote up today notes'       $off
}

# ---- 往前 6 天: 只给看板「近 7 天」柱子用的日总量, 均低于主日 ----
seed_history() {
  # off appName bundle start end (off 为负 = 往前的天数)
  seg Chrome    com.google.Chrome     09:30 11:30 -1
  seg CodePilot dev.example.codepilot 13:00 15:20 -1
  seg InkWriter com.example.inkwriter 16:00 18:00 -1
  seg Chrome    com.google.Chrome     10:00 11:30 -2
  seg CodePilot dev.example.codepilot 14:00 16:40 -2
  seg StarDraft com.example.stardraft 19:00 20:00 -2
  seg InkWriter com.example.inkwriter 09:30 11:00 -3
  seg Chrome    com.google.Chrome     13:00 15:30 -3
  seg MusicBox  com.example.musicbox  21:00 21:40 -3
  seg Chrome    com.google.Chrome     09:00 10:30 -4
  seg CodePilot dev.example.codepilot 15:00 17:05 -4
  seg MusicBox  com.example.musicbox  20:00 20:20 -4
  seg Chrome    com.google.Chrome     14:00 16:10 -5
  seg StarDraft com.example.stardraft 17:00 17:40 -5
  seg CodePilot dev.example.codepilot 09:30 11:30 -6
  seg Chrome    com.google.Chrome     15:00 16:05 -6
}

mkdir -p "$(dirname "$DB")"
[ -f "$DB" ] || { echo "错误: $DB 不存在, 先用截图进程跑一次建 schema" >&2; exit 1; }

# 清掉建库那次短暂运行留下的真实前台记录
sqlite3 "$DB" "DELETE FROM app_usage;
DELETE FROM page_usage; DELETE FROM page_gap;
DELETE FROM diary_entry; DELETE FROM monitor_session;
DELETE FROM app_category; DELETE FROM page_category;
DELETE FROM analysis_run; DELETE FROM analysis_interval;"

seed_categories
seed_main_day 0
seed_history

echo "演示数据已灌入 $DB (演示日: $DAY)"
sqlite3 "$DB" "SELECT date(started_at,'localtime') d, printf('%.1f h', sum(duration_seconds)/3600.0)
  FROM app_usage GROUP BY d ORDER BY d;"
