#!/usr/bin/env bash
# 运行自测。本机 CLT 未附带 XCTest，因此不用 swift test，改用自测执行器。
set -euo pipefail
cd "$(dirname "$0")"
swift run -c debug TimeTraceSelfTest
