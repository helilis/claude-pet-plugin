import SwiftUI
import AppKit
import CoreGraphics

// MARK: - 会话状态目录 (~/.claude/pet/sessions/)
let sessionsDir: URL = {
    let dir = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".claude")
        .appendingPathComponent("pet")
        .appendingPathComponent("sessions")
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir
}()

// 超过这个时长(秒)没更新的会话视为僵尸,不再显示
let staleSeconds: TimeInterval = 30 * 60

// 精灵图目录:环境变量 CLAUDE_PET_SPRITES > 可执行文件旁的 sprites/ > ~/claude-pet/sprites/
let spritesDir: URL = {
    let fm = FileManager.default
    if let env = ProcessInfo.processInfo.environment["CLAUDE_PET_SPRITES"], !env.isEmpty {
        return URL(fileURLWithPath: (env as NSString).expandingTildeInPath)
    }
    let beside = URL(fileURLWithPath: CommandLine.arguments[0])
        .deletingLastPathComponent().appendingPathComponent("sprites")
    if fm.fileExists(atPath: beside.path) { return beside }
    return fm.homeDirectoryForCurrentUser.appendingPathComponent("claude-pet/sprites")
}()

// MARK: - 状态 → emoji / 文案 / 优先级(UI 与排序复用)
func emoji(for state: String) -> String {
    switch state {
    case "working": return "🤹🏻‍♂️"
    case "thinking": return "🤔"
    case "waiting": return "❗"
    case "done": return "✅"
    case "idle": return "😌"
    default: return "🐱"
    }
}

func label(for state: String) -> String {
    switch state {
    case "working": return "干活中"
    case "thinking": return "思考中"
    case "waiting": return "等待确认"
    case "done": return "完成"
    case "idle": return "空闲"
    default: return "待命"
    }
}

func priority(of state: String) -> Int {
    switch state {
    case "waiting": return 5
    case "working": return 4
    case "thinking": return 3
    case "done": return 2
    case "idle": return 1
    default: return 0
    }
}

struct TerminalWindowCapture {
    let id: UInt32
    let title: String
}

// CGWindowID 是 macOS 顶层窗口的稳定标识。按窗口所有者筛选后取最前面的
// 普通窗口，可覆盖 Terminal、iTerm、Ghostty 等终端应用。
func captureTerminalWindow(bundleId: String) -> TerminalWindowCapture? {
    guard !bundleId.isEmpty else { return nil }
    let applications = NSRunningApplication.runningApplications(withBundleIdentifier: bundleId)
    guard let application = applications.first(where: { $0.isActive }) ?? applications.first,
          let windows = CGWindowListCopyWindowInfo(
              [.optionOnScreenOnly, .excludeDesktopElements],
              kCGNullWindowID
          ) as? [[String: Any]] else { return nil }

    for window in windows {
        guard let owner = window[kCGWindowOwnerPID as String] as? NSNumber,
              owner.int32Value == application.processIdentifier,
              let layer = window[kCGWindowLayer as String] as? NSNumber,
              layer.intValue == 0,
              let number = window[kCGWindowNumber as String] as? NSNumber,
              number.uint32Value != 0 else { continue }
        return TerminalWindowCapture(
            id: number.uint32Value,
            title: window[kCGWindowName as String] as? String ?? ""
        )
    }
    return nil
}

func terminalWindowKey(bundleId: String, termProgram: String,
                       termSession: String, windowId: UInt32) -> String {
    let owner = bundleId.isEmpty ? termProgram : bundleId
    if windowId != 0 { return "window:\(owner):\(windowId)" }

    // Terminal / iTerm 常见格式为 w0t0p0:<uuid>；w 段代表窗口。
    if let range = termSession.range(of: #"^w[^t:]+"#, options: .regularExpression) {
        return "terminal:\(owner):\(termSession[range])"
    }
    if !termSession.isEmpty { return "session:\(owner):\(termSession)" }
    return ""
}

// MARK: - Hook 模式:按 session_id 写各自的状态文件后退出
func runHookMode(state: String) {
    let data = FileHandle.standardInput.readDataToEndOfFile()
    let env = ProcessInfo.processInfo.environment
    var sessionId = "default"
    var project = ""
    var cwd = ""
    var transcript = ""
    var eventName = ""
    if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
        if let sid = obj["session_id"] as? String, !sid.isEmpty {
            sessionId = sid.replacingOccurrences(of: "/", with: "_")
        }
        if let c = obj["cwd"] as? String, !c.isEmpty {
            cwd = c
            project = (c as NSString).lastPathComponent
        }
        if let tp = obj["transcript_path"] as? String { transcript = tp }
        if let ev = obj["hook_event_name"] as? String { eventName = ev }
    }

    let fileURL = sessionsDir.appendingPathComponent("\(sessionId).json")

    // 调试日志:记录真实事件序列(时间 事件 state 会话)
    let logURL = sessionsDir.deletingLastPathComponent().appendingPathComponent("hook.log")
    let ts = String(format: "%.3f", Date().timeIntervalSince1970)
    let ev = eventName.isEmpty ? "?" : eventName
    let line = "\(ts)  \(ev) -> \(state)  \(sessionId.prefix(8))\n"
    if let bytes = line.data(using: .utf8) {
        if let h = try? FileHandle(forWritingTo: logURL) {
            try? h.seekToEnd(); try? h.write(contentsOf: bytes); try? h.close()
        } else {
            try? bytes.write(to: logURL)
        }
    }

    // 会话结束:删掉它的文件,让它从列表消失
    if state == "gone" {
        try? FileManager.default.removeItem(at: fileURL)
        exit(0)
    }

    // 记录会话所在终端窗口,供列表按窗口聚合并在点击时聚焦
    let bundleId = env["__CFBundleIdentifier"] ?? ""
    let termProgram = env["TERM_PROGRAM"] ?? ""
    let termSession = env["TERM_SESSION_ID"] ?? env["ITERM_SESSION_ID"] ?? ""
    let previous = (try? Data(contentsOf: fileURL))
        .flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
    var windowId = (previous?["window_id"] as? NSNumber)?.uint32Value ?? 0
    var windowTitle = previous?["window_title"] as? String ?? ""
    if state == "idle" || state == "thinking" || windowId == 0,
       let captured = captureTerminalWindow(bundleId: bundleId) {
        windowId = captured.id
        windowTitle = captured.title
    }
    let windowKey = terminalWindowKey(
        bundleId: bundleId,
        termProgram: termProgram,
        termSession: termSession,
        windowId: windowId
    )

    let out: [String: Any] = [
        "session_id": sessionId,
        "state": state,
        "project": project,
        "cwd": cwd,
        "at": Date().timeIntervalSince1970,
        "transcript_path": transcript,
        "bundle_id": bundleId,
        "term_program": termProgram,
        "term_session": termSession,
        "window_id": windowId,
        "window_title": windowTitle,
        "window_key": windowKey,
    ]
    if let d = try? JSONSerialization.data(withJSONObject: out, options: []) {
        try? d.write(to: fileURL, options: .atomic) // 原子写,避免 UI 读到半截
    }
    exit(0)
}

// MARK: - 点击窗口项 → 把对应终端窗口拉到前台
func focusTerminal(_ s: SessionInfo) {
    // 1) 先激活终端 App(所有终端通用,无需授权)
    if !s.bundleId.isEmpty,
       let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: s.bundleId) {
        let cfg = NSWorkspace.OpenConfiguration()
        cfg.activates = true
        NSWorkspace.shared.openApplication(at: url, configuration: cfg, completionHandler: nil)
    }

    // 2) 支持脚本的终端再尝试精确切到对应标签(Ghostty 无此能力,自动跳过)
    let script: String?
    switch s.termProgram {
    case "Apple_Terminal" where s.windowId != 0:
        script = """
        tell application "Terminal"
          activate
          repeat with w in windows
            try
              if id of w is \(s.windowId) then
                set index of w to 1
                exit repeat
              end if
            end try
          end repeat
        end tell
        """
    case "iTerm.app" where !s.termSession.isEmpty:
        script = """
        tell application "iTerm2"
          activate
          repeat with w in windows
            repeat with t in tabs of w
              repeat with ss in sessions of t
                if (variable ss named "session.id") contains "\(s.termSession)" then
                  select ss
                end if
              end repeat
            end repeat
          end repeat
        end tell
        """
    default:
        script = nil
    }
    if let src = script {
        var err: NSDictionary?
        NSAppleScript(source: src)?.executeAndReturnError(&err)
    }
}

// MARK: - 从 transcript 读会话自定义名(取最后一条 custom-title)
func lastCustomTitle(path: String) -> String? {
    guard !path.isEmpty,
          let data = FileManager.default.contents(atPath: path),
          let text = String(data: data, encoding: .utf8) else { return nil }
    var title: String?
    text.enumerateLines { line, _ in
        guard line.contains("\"type\":\"custom-title\"") else { return }
        if let d = line.data(using: .utf8),
           let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
           let t = o["customTitle"] as? String, !t.isEmpty {
            title = t // 持续覆盖,循环结束即最后一条
        }
    }
    return title
}

// MARK: - 终端窗口信息(原始读取时是一条会话,展示前按窗口聚合)
struct SessionInfo: Identifiable {
    let id: String
    let state: String
    let project: String
    let at: TimeInterval
    let transcriptPath: String
    let bundleId: String
    let termProgram: String
    let termSession: String
    let windowId: UInt32
    let windowTitle: String
    let windowKey: String
    let sessionCount: Int
}

// MARK: - 状态轮询 + 聚合
final class Store: ObservableObject {
    @Published var sessions: [SessionInfo] = []   // 每个终端窗口一项,最紧急在前
    @Published var titleCache: [String: String] = [:] // sessionId -> 会话名
    var onUpdate: (() -> Void)?                    // 会话集合变化时回调(用于调窗口大小)

    private var timer: Timer?
    private var lastSignature: String = ""
    private var lastHadWaiting = false
    private var titleFetchedAt: [String: TimeInterval] = [:]
    private var titleInflight: Set<String> = []
    private let titleQueue = DispatchQueue(label: "pet.title", qos: .utility)

    var aggregateState: String { sessions.first?.state ?? "idle" }

    // 显示名:终端窗口标题优先,其次会话自定义名和项目目录名
    func displayName(_ s: SessionInfo) -> String {
        var raw: String
        if !s.windowTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            raw = s.windowTitle.trimmingCharacters(in: .whitespacesAndNewlines)
            for suffix in [" - Windows PowerShell", " - PowerShell", " - Command Prompt"]
                where raw.hasSuffix(suffix) {
                raw.removeLast(suffix.count)
            }
        } else if let t = titleCache[s.id], !t.isEmpty {
            raw = t
        } else {
            raw = s.project.isEmpty ? "会话" : s.project
        }
        return raw.count > 13 ? String(raw.prefix(13)) + "…" : raw
    }

    // 后台读会话名,带缓存 + 15s 刷新(反映 rename)
    private func fetchTitleIfNeeded(_ s: SessionInfo) {
        guard !s.transcriptPath.isEmpty else { return }
        let id = s.id, path = s.transcriptPath
        let now = Date().timeIntervalSince1970
        if titleInflight.contains(id) { return }
        if let at = titleFetchedAt[id], now - at < 15 { return }
        titleInflight.insert(id)
        titleQueue.async { [weak self] in
            let t = lastCustomTitle(path: path)
            DispatchQueue.main.async {
                guard let self else { return }
                self.titleInflight.remove(id)
                self.titleFetchedAt[id] = Date().timeIntervalSince1970
                if let t, self.titleCache[id] != t { self.titleCache[id] = t }
            }
        }
    }

    func start() {
        load()
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            self?.load()
        }
    }

    private func load() {
        let now = Date().timeIntervalSince1970
        var rawSessions: [SessionInfo] = []

        let files = (try? FileManager.default.contentsOfDirectory(at: sessionsDir,
                        includingPropertiesForKeys: nil)) ?? []
        for url in files where url.pathExtension == "json" {
            guard let d = try? Data(contentsOf: url),
                  let obj = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { continue }
            let at = obj["at"] as? TimeInterval ?? 0
            if now - at > staleSeconds {
                try? FileManager.default.removeItem(at: url) // 清理僵尸会话
                continue
            }
            let id = obj["session_id"] as? String ?? url.deletingPathExtension().lastPathComponent
            let bundleId = obj["bundle_id"] as? String ?? ""
            let termProgram = obj["term_program"] as? String ?? ""
            let termSession = obj["term_session"] as? String ?? ""
            let windowId = (obj["window_id"] as? NSNumber)?.uint32Value ?? 0
            let storedWindowKey = obj["window_key"] as? String ?? ""
            let derivedWindowKey = terminalWindowKey(
                bundleId: bundleId,
                termProgram: termProgram,
                termSession: termSession,
                windowId: windowId
            )
            rawSessions.append(SessionInfo(
                id: id,
                state: obj["state"] as? String ?? "idle",
                project: obj["project"] as? String ?? "",
                at: at,
                transcriptPath: obj["transcript_path"] as? String ?? "",
                bundleId: bundleId,
                termProgram: termProgram,
                termSession: termSession,
                windowId: windowId,
                windowTitle: obj["window_title"] as? String ?? "",
                windowKey: !storedWindowKey.isEmpty
                    ? storedWindowKey
                    : (!derivedWindowKey.isEmpty ? derivedWindowKey : "session:\(id)"),
                sessionCount: 1
            ))
        }

        // 后台拉取/刷新会话名(内部有 15s 节流)
        for session in rawSessions { fetchTitleIfNeeded(session) }

        // 同一个终端顶层窗口只保留一个展示项。状态由最紧急、最近的会话代表；
        // 点击目标和窗口标题使用该窗口最近更新的会话。
        let grouped = Dictionary(grouping: rawSessions, by: \.windowKey)
        var list: [SessionInfo] = grouped.compactMap { windowKey, members in
            guard let representative = members.sorted(by: { a, b in
                let pa = priority(of: a.state), pb = priority(of: b.state)
                return pa != pb ? pa > pb : a.at > b.at
            }).first,
            let latest = members.max(by: { $0.at < $1.at }) else { return nil }
            let windowRecord = members.filter { !$0.windowTitle.isEmpty }
                .max(by: { $0.at < $1.at }) ?? latest
            return SessionInfo(
                id: representative.id,
                state: representative.state,
                project: representative.project,
                at: representative.at,
                transcriptPath: representative.transcriptPath,
                bundleId: latest.bundleId,
                termProgram: latest.termProgram,
                termSession: latest.termSession,
                windowId: latest.windowId,
                windowTitle: windowRecord.windowTitle,
                windowKey: windowKey,
                sessionCount: members.count
            )
        }

        // 窗口项按优先级降序,同级按最近更新降序
        list.sort { a, b in
            let pa = priority(of: a.state), pb = priority(of: b.state)
            return pa != pb ? pa > pb : a.at > b.at
        }

        // 只在集合真正变化时刷新 UI / 触发回调,避免每 0.5s 抖动
        let signature = list.map {
            "\($0.windowKey):\($0.state):\($0.project):\($0.windowTitle):\($0.sessionCount)"
        }.joined(separator: "|")
        guard signature != lastSignature else { return }
        lastSignature = signature

        let hasWaiting = list.contains { $0.state == "waiting" }
        if hasWaiting && !lastHadWaiting { NSSound.beep() } // 新出现"等确认"时响一声
        lastHadWaiting = hasWaiting

        sessions = list
        onUpdate?()
    }
}

// MARK: - 精灵图库:每个状态对应 ~/Desktop/moji/<中文文件夹>,加载其中所有图供随机展示
final class SpriteLibrary {
    static let shared = SpriteLibrary()
    private var cache: [String: [NSImage]] = [:]
    private static let exts = ["png", "jpg", "jpeg", "webp", "heic", "tiff", "gif"]
    private static let folders: [String: String] = [
        "idle": "空闲",
        "thinking": "思考",
        "working": "干活",
        "waiting": "等待确认",
        "done": "完成",
    ]
    private static let baseDir: URL = {
        let fm = FileManager.default
        // 1) 环境变量优先(插件 launch.sh 会设成 ${CLAUDE_PLUGIN_ROOT}/sprites)
        if let env = ProcessInfo.processInfo.environment["CLAUDE_PET_MOJI"], !env.isEmpty {
            return URL(fileURLWithPath: (env as NSString).expandingTildeInPath)
        }
        // 2) 插件场景:可执行文件在 bin/,图片在上级 sprites/
        let exeDir = URL(fileURLWithPath: CommandLine.arguments[0])
            .resolvingSymlinksInPath().deletingLastPathComponent()
        for c in [exeDir.deletingLastPathComponent().appendingPathComponent("sprites"),
                  exeDir.appendingPathComponent("sprites")] {
            if fm.fileExists(atPath: c.path) { return c }
        }
        // 3) 开发默认
        return fm.homeDirectoryForCurrentUser.appendingPathComponent("Desktop/moji")
    }()

    private init() {
        for (state, folder) in SpriteLibrary.folders {
            cache[state] = SpriteLibrary.load(folder)
        }
    }

    func frames(for state: String) -> [NSImage] { cache[state] ?? [] }

    private static func load(_ folder: String) -> [NSImage] {
        let dir = baseDir.appendingPathComponent(folder)
        guard let items = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else { return [] }
        return items
            .filter { exts.contains($0.pathExtension.lowercased()) }
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
            .compactMap { NSImage(contentsOf: $0) }
    }
}

// MARK: - 精灵视图:进入状态时从该状态的图里随机抽一张静态显示,无图回退 emoji
struct SpriteView: View {
    let frames: [NSImage]
    let fallbackEmoji: String
    var size: CGFloat = 96
    @State private var pick: NSImage?

    var body: some View {
        Group {
            if let pick {
                Image(nsImage: pick).resizable().scaledToFit().frame(width: size, height: size)
            } else {
                Text(fallbackEmoji).font(.system(size: 46))
            }
        }
        .onAppear { pick = frames.randomElement() }
    }
}

// MARK: - 宠物视图(顶部聚合 emoji + 下方终端窗口列表,行可点击聚焦终端)
struct PetView: View {
    @ObservedObject var store: Store
    @State private var bob = false

    var body: some View {
        VStack(spacing: 6) {
            // 聚合"心情"(此区域留作拖动手柄):有精灵图用图,否则 emoji
            SpriteView(frames: SpriteLibrary.shared.frames(for: store.aggregateState),
                       fallbackEmoji: emoji(for: store.aggregateState))
                .id(store.aggregateState)
                .scaleEffect(store.aggregateState == "waiting" ? 1.12 : 1.0)
                .offset(y: bob ? -5 : 0)
                .shadow(color: .black.opacity(0.25), radius: 4, y: 2)
                .animation(.easeInOut(duration: 0.6).repeatForever(autoreverses: true), value: bob)
                .animation(.spring(response: 0.3), value: store.aggregateState)

            // 每个终端窗口一行,点击把对应窗口拉到前台
            if !store.sessions.isEmpty {
                VStack(spacing: 3) {
                    ForEach(store.sessions) { s in
                        Button {
                            focusTerminal(s)
                        } label: {
                            HStack(spacing: 5) {
                                Text(emoji(for: s.state)).font(.system(size: 13))
                                Text(store.displayName(s))
                                    .font(.system(size: 11, weight: .medium))
                                    .lineLimit(1)
                                Spacer(minLength: 4)
                                Text(label(for: s.state))
                                    .font(.system(size: 9))
                                    .foregroundStyle(.secondary)
                            }
                            .contentShape(Rectangle())
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(
                                RoundedRectangle(cornerRadius: 6)
                                    .fill(s.state == "waiting"
                                          ? Color.red.opacity(0.22)
                                          : Color.white.opacity(0.08))
                            )
                        }
                        .buttonStyle(.plain)
                        .help("点击切到该终端窗口")
                    }
                }
                .padding(.horizontal, 6)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 10))
                .padding(.horizontal, 4)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .padding(8)
        .contentShape(Rectangle())
        .onAppear { bob = true }
        .contextMenu {
            Button("退出宠物") { NSApp.terminate(nil) }
        }
    }
}

// MARK: - App 委托:透明浮动窗口,高度随会话数动态调整
final class AppDelegate: NSObject, NSApplicationDelegate {
    var window: NSWindow!
    let store = Store()
    private let winWidth: CGFloat = 240

    func applicationDidFinishLaunching(_ notification: Notification) {
        let hosting = NSHostingView(rootView: PetView(store: store))
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: winWidth, height: 120),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.level = .floating
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary]
        window.isMovableByWindowBackground = true
        window.contentView = hosting

        store.onUpdate = { [weak self] in self?.resize() }
        resize()
        window.makeKeyAndOrderFront(nil)
        store.start()
    }

    private var hasPositioned = false

    private func resize() {
        let count = store.sessions.count
        let petArea: CGFloat = 120
        let rowH: CGFloat = 26
        let listArea: CGFloat = count > 0 ? CGFloat(count) * rowH + 14 : 0
        let h = petArea + listArea + 16
        if !hasPositioned {
            // 首次:摆到屏幕右下角
            guard let screen = NSScreen.main else { return }
            let vf = screen.visibleFrame
            window.setFrame(NSRect(x: vf.maxX - winWidth - 30, y: vf.minY + 60,
                                   width: winWidth, height: h), display: true, animate: false)
            hasPositioned = true
        } else {
            // 之后:保留用户拖动后的位置(顶边固定),只改高度
            let cur = window.frame
            let top = cur.origin.y + cur.height
            window.setFrame(NSRect(x: cur.origin.x, y: top - h,
                                   width: winWidth, height: h), display: true, animate: false)
        }
    }
}

// MARK: - 入口(顶层代码)
let arguments = CommandLine.arguments
if arguments.count >= 2 && arguments[1] == "hook" {
    let state = arguments.count >= 3 ? arguments[2] : "working"
    runHookMode(state: state) // 不返回,内部 exit(0)
}
if arguments.count >= 3 && arguments[1] == "title" {
    print(lastCustomTitle(path: arguments[2]) ?? "")
    exit(0)
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let appDelegate = AppDelegate()
app.delegate = appDelegate
app.run()
