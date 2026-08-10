# Desktop Pet plugin packages

项目现在按平台分为两个完全独立的包：

```text
macos/
├── .claude-plugin/       # 原 marketplace 配置
├── claude-pet/          # 原 Swift/AppKit 插件包
└── README.md            # 原 macOS 使用说明

windows/
├── .agents/plugins/     # Codex marketplace 配置
├── plugins/
│   └── codex-pet-windows/ # PowerShell/WinForms Codex 插件
└── README.md            # Windows 安装与使用说明
```

- macOS 包保留原有 Swift、AppKit、AppleScript 和 Bash 实现，未改动其支持逻辑。
- Windows 包使用 Codex Hooks + Windows PowerShell 5.1 + WinForms，无第三方依赖。

请根据平台进入对应目录阅读安装说明：

- [macOS 包](./macos/README.md)
- [Windows + Codex 包](./windows/README.md)

> 仓库根目录中的旧 macOS 文件暂时保留，便于现有安装方式继续工作；新的分发包以 `macos/` 和 `windows/` 为准。
