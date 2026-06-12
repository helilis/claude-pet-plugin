#!/bin/bash
# SessionStart 调用:首次把 pet.swift 编译成 bin/pet,并确保宠物在运行。
# 用脚本自身位置定位插件根,不依赖环境变量。
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BIN="$ROOT/bin/pet"

# 首次编译(需要 macOS 的 swiftc;没有则静默退出,不影响 Claude)
if [ ! -x "$BIN" ]; then
  command -v swiftc >/dev/null 2>&1 || exit 0
  mkdir -p "$ROOT/bin"
  swiftc "$ROOT/pet.swift" -o "$BIN" 2>/dev/null || exit 0
fi

# 已在运行则不重复启动
pgrep -x pet >/dev/null 2>&1 && exit 0

# 启动宠物,告诉它去插件自带的 sprites 找图
CLAUDE_PET_MOJI="$ROOT/sprites" nohup "$BIN" >/dev/null 2>&1 &
exit 0
