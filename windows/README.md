# Codex Pet for Windows

Windows 原生桌面宠物，通过 Codex Hooks 实时显示当前会话状态。它与 `macos/` 中的原 Swift 版完全独立，不会覆盖或修改 macOS 实现。

## 功能

- 显示空闲、思考、干活、等待确认和完成五种状态。
- 聚合多个 Codex 会话，宠物显示优先级最高的状态。
- 等待权限确认时红色高亮并播放系统提示音。
- 点击会话行可将对应终端窗口切到前台。
- 状态变化时从对应精灵图文件夹中随机选图；无图时回退到 emoji。
- 透明、置顶、可拖动窗口，右键可退出。

## 前提

- Windows 10 或更高版本。
- Windows PowerShell 5.1（Windows 自带）。
- 支持插件 Hook 的 Codex CLI。本包已在 `codex-cli 0.147.0` 上验证配置。

## 安装

在此 `windows` 目录中执行：

```powershell
codex plugin marketplace add .
codex plugin add codex-pet-windows@personal
```

安装后新建一个 Codex 会话。Codex 首次启用本地 Hook 时如果显示信任确认，请检查命令后允许它运行。

## 状态映射

| Codex Hook | 宠物状态 |
|---|---|
| `SessionStart` | 空闲 `idle` |
| `UserPromptSubmit` | 思考 `thinking` |
| `PreToolUse` / `PostToolUse` | 干活 `working` |
| `PermissionRequest` | 等待确认 `waiting` |
| `Stop` | 完成 `done` |
| `SessionEnd` | 移除会话 |

## 更换精灵图

直接替换 `plugins/codex-pet-windows/sprites/` 下对应文件夹里的 PNG：

```text
sprites/
├── 空闲/
├── 思考/
├── 干活/
├── 等待确认/
└── 完成/
```

也可设置 `CODEX_PET_SPRITES` 环境变量指向自定义图片根目录。更换后右键退出宠物，再新建一个 Codex 会话即可重新加载。

## 工作原理

- `plugins/codex-pet-windows/hooks/hooks.json` 将 Codex 生命周期事件转为宠物状态。
- `scripts/hook.ps1` 把各会话的状态原子写入 `%USERPROFILE%\.codex\pet\sessions\`，并记录对应终端窗口。
- `scripts/pet-ui.ps1` 使用 WinForms 显示透明浮动 UI，每 0.5 秒聚合一次会话状态。
- 全部数据仅保存在本机，无网络请求，无第三方运行时。

## 已知限制

- Windows Terminal 的多标签页共用同一个顶层窗口。点击会话可精确聚焦该窗口，但 Windows 没有公开 API 可供本插件无侵入地切换到其中的特定标签页。
- 如果会话超过 30 分钟没有任何 Hook 更新，会被当作僵尸会话清理。
