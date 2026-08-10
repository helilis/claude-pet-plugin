#!/bin/bash
# SessionStart 调用:首次把 pet.swift 编译成 bin/pet,并确保宠物在运行。
# 用脚本自身位置定位插件根,不依赖环境变量。
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BIN="$ROOT/bin/pet"
SOURCE="$ROOT/pet.swift"
STAMP="$BIN.source-sha256"

SOURCE_HASH="$(shasum -a 256 "$SOURCE" 2>/dev/null | awk '{print $1}')"
INSTALLED_HASH="$(cat "$STAMP" 2>/dev/null || true)"
NEEDS_BUILD=0
if [ ! -x "$BIN" ]; then
  NEEDS_BUILD=1
elif [ -n "$SOURCE_HASH" ] && [ "$SOURCE_HASH" != "$INSTALLED_HASH" ]; then
  NEEDS_BUILD=1
elif [ -z "$SOURCE_HASH" ] && [ "$SOURCE" -nt "$BIN" ]; then
  NEEDS_BUILD=1
fi

# 首次安装或 Swift 源码哈希更新后重新编译(需要 macOS 的 swiftc)。
if [ "$NEEDS_BUILD" -eq 1 ]; then
  command -v swiftc >/dev/null 2>&1 || exit 0
  mkdir -p "$ROOT/bin"
  TMP="$BIN.tmp.$$"
  if swiftc "$SOURCE" -o "$TMP" 2>/dev/null; then
    chmod +x "$TMP"
    mv -f "$TMP" "$BIN"
    if [ -n "$SOURCE_HASH" ]; then
      printf '%s\n' "$SOURCE_HASH" > "$STAMP.tmp.$$"
      mv -f "$STAMP.tmp.$$" "$STAMP"
    fi
  else
    rm -f "$TMP"
    [ -x "$BIN" ] || exit 0
  fi
fi

# 已在运行则不重复启动
pgrep -x pet >/dev/null 2>&1 && exit 0

# 启动宠物,告诉它去插件自带的 sprites 找图
CLAUDE_PET_MOJI="$ROOT/sprites" nohup "$BIN" >/dev/null 2>&1 &
exit 0
