# claude-pet 🐱 桌面宠物插件

> 这是独立的 macOS 分发包，其 Swift/AppKit 实现与原项目保持一致。本地安装时，请将 marketplace 路径指向仓库中的 `macos` 目录，例如 `/plugin marketplace add /path/to/claude-pet-plugin/macos`。

一个常驻桌面的浮动宠物,实时显示你的 Claude Code 会话状态——干活、思考、**等待你确认**、完成——一眼就知道该不该回到终端,解决"看不到 Claude 进度"的问题。

- 多窗口聚合:同时开多个 Claude,宠物显示最紧急的状态;同一 Shell 窗口内的会话自动合并,下方每个终端窗口只显示一项。
- **等待确认**时:那行红色高亮 + 提示音,不会被其他干活的会话淹没。
- 点击列表某行 → 把对应 Shell 窗口拉到前台。
- 自带一套宠物图片,可随意替换成你自己的。

## 前提

- **仅 macOS**(原生 Swift + AppKit)。
- 需要 **Xcode Command Line Tools**(提供 `swiftc`)。没有就先装:`xcode-select --install`。
- 首次使用或 `pet.swift` 更新后会自动编译可执行文件。

## 安装

**A. 本地目录安装**(把这个文件夹拷到对方机器后):
```
/plugin marketplace add /路径/到/claude-pet-plugin
/plugin install claude-pet
```

**B. 从 Git 仓库安装**(把本目录推到 GitHub 后):
```
/plugin marketplace add 你的用户名/仓库名
/plugin install claude-pet
```

装好后**新开一个会话**:`SessionStart` 会自动编译并启动宠物,桌面右下角出现宠物。之后随每个会话自动上报状态,无需任何手动操作。

## 状态

| 状态 | 触发 | 兜底 emoji |
|---|---|---|
| 空闲 idle | 会话开始 / 空闲 | 😌 |
| 思考 thinking | 你提交任务 | 🤔 |
| 干活 working | 调用工具 | 🤹🏻‍♂️ |
| 等待确认 waiting | 权限确认 / 提问 | ❗ |
| 完成 done | 任务结束 | ✅ |

每个状态从 `sprites/<状态>/` 里**随机抽一张**透明 PNG 显示;该文件夹没图时回退上面的 emoji。

## 换成你自己的宠物图

直接替换 `sprites/` 下对应中文文件夹里的 png(透明背景最佳,正方形):

```
sprites/
├── 空闲/      *.png
├── 思考/      *.png
├── 干活/      *.png
├── 等待确认/  *.png
└── 完成/      *.png
```

每个文件夹可放多张,进入该状态时随机选一张。换完重启宠物:`pkill -x pet`(下次会话或手动重启会重新加载)。

## 常用操作

- 拖动宠物:直接拖,位置会保留(状态变化不会跳回原位)。
- 退出宠物:右键 → 退出,或 `pkill -x pet`。
- 换图目录:设环境变量 `CLAUDE_PET_MOJI=/你的/图目录`。

## 工作原理

- `hooks/hooks.json` 在会话各生命周期节点调用 `scripts/hook.sh <状态>`,后者把状态和终端窗口标识按 `session_id` 写到 `~/.claude/pet/sessions/<id>.json`。
- `scripts/launch.sh`(SessionStart)负责在首次安装或源码更新后编译 `pet.swift → bin/pet` 并启动宠物 UI;UI 每 0.5s 扫描状态目录,按终端窗口聚合显示。
- 全部本地、零网络、零第三方依赖。

## 已知限制

- 确认权限后若紧接一个**长时间运行的命令**,在该命令跑完前宠物会短暂停留在"等待确认"——这是 hook 机制在命令执行期间没有中间事件的固有空档,命令结束即恢复。
- 点击聚焦终端:Terminal.app / iTerm2 会尝试精确切换窗口或标签;部分终端(如 Ghostty)只能把 App 拉到前台。
