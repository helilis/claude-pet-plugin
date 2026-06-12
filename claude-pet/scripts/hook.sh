#!/bin/bash
# 各生命周期事件调用:把状态写给宠物。$1 = 状态名(thinking/working/waiting/done/idle/gone)
# hook 的 JSON 通过 stdin 透传给 pet。容错:宠物没编译好也不报错,不影响 Claude。
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
"$ROOT/bin/pet" hook "$1" 2>/dev/null || true
