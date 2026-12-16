import AppKit
import WebKit

extension Notification.Name {
    static let showUsage = Notification.Name("AICLILauncherShowUsage")
}

/// The data behind the AI Usage window: one snapshot from `ai-usage-dashboard`'s own collect(),
/// which is what `aiuse` shows. Fetched at launch, every hour, and on Refresh.
///
/// The dashboard is `~/.local/bin/ai-usage-dashboard` when `aiuse/install.sh` has installed it,
/// otherwise the copy `build.sh` bundles into the app.
@MainActor
final class Usage {
    static let interval: TimeInterval = 3600
    private nonisolated static let marker = "\u{1e}AIUSE"
    // A fresh process has empty caches, so every run fetches live. 300 lets Claude reuse a
    // claude-pick result up to 150 s old, as aiuse does.
    private nonisolated static let helper = """
    import json, signal, sys
    from importlib.machinery import SourceFileLoader
    from importlib.util import module_from_spec, spec_from_loader
    signal.alarm(180)
    loader = SourceFileLoader("ai_usage_dashboard", sys.argv[1])
    dash = module_from_spec(spec_from_loader("ai_usage_dashboard", loader))
    loader.exec_module(dash)
    print("\\x1eAIUSE" + json.dumps(dash.collect(60, 300), default=str) + "\\x1eAIUSE")
    """

    private(set) var json: String?
    private(set) var error: String?
    private(set) var loading = false
    private(set) var nextAt = Date()
    var changed: (() -> Void)?
    private var timer: Timer?

    func start() {
        refresh()
        // Compared against the wall clock so a refresh that came due during sleep runs on wake.
        timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, Date() >= self.nextAt else { return }
                self.refresh()
            }
        }
    }

    func refresh() {
        guard !loading else { return }
        loading = true
        nextAt = Date().addingTimeInterval(Self.interval)
        changed?()
        Task {
            let result = await Task.detached(priority: .utility) { Self.collect() }.value
            loading = false
            nextAt = Date().addingTimeInterval(Self.interval)
            switch result {
            case .success(let text):
                json = text
                error = nil
            case .failure(let failure):
                error = failure.message
            }
            changed?()
        }
    }

    /// The re-login command the dashboard attached to one row of the current snapshot. The page
    /// only names the row, so it can't choose what runs in Terminal.
    func fixCommand(section: String, profile: String) -> [String]? {
        guard let json, let root = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any],
              let sections = root["sections"] as? [[String: Any]] else { return nil }
        for entry in sections where entry["key"] as? String == section {
            for row in entry["rows"] as? [[String: Any]] ?? [] where (row["values"] as? [String: Any])?["profile"] as? String == profile {
                guard let words = row["fix"] as? [String], !words.isEmpty else { return nil }
                return words
            }
        }
        return nil
    }

    private struct Failure: Error { let message: String }

    private nonisolated static func dashboard(home: String) -> String? {
        let installed = (home as NSString).appendingPathComponent(".local/bin/ai-usage-dashboard")
        if FileManager.default.isReadableFile(atPath: installed) { return installed }
        return Bundle.main.url(forResource: "ai-usage-dashboard", withExtension: nil, subdirectory: "aiuse")?.path
    }

    private nonisolated static func collect() -> Result<String, Failure> {
        // AI CLI Launcher may have been started from a CLI session that overrides HOME (a Codex profile,
        // for one). The helper gets the account's real home and none of that session's variables.
        let home = NSHomeDirectoryForUser(NSUserName()) ?? NSHomeDirectory()
        guard let script = dashboard(home: home) else {
            return .failure(Failure(message: "ai-usage-dashboard is missing from the app. Run ./build.sh again."))
        }
        let process = Process()
        let pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: "/bin/zsh")
        // The login shell supplies the PATH that has python3, claude, codex and grok.
        process.arguments = ["-lc", "exec python3 -c \"$1\" \"$2\" 2>&1", "ai-cli-launcher-macos", helper, script]
        let inherited = ProcessInfo.processInfo.environment
        var environment = ["HOME": home, "USER": NSUserName(), "LOGNAME": NSUserName(), "SHELL": "/bin/zsh",
                           "PATH": "/usr/bin:/bin:/usr/sbin:/sbin"]
        for key in ["SSH_AUTH_SOCK", "TMPDIR", "LANG"] { environment[key] = inherited[key] }
        process.environment = environment
        process.currentDirectoryURL = URL(fileURLWithPath: home, isDirectory: true)
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = pipe
        process.standardError = pipe
        do { try process.run() } catch { return .failure(Failure(message: "Could not start the usage helper: \(error.localizedDescription)")) }
        let output = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()
        let parts = output.components(separatedBy: marker)
        guard parts.count == 3,
              let root = try? JSONSerialization.jsonObject(with: Data(parts[1].utf8)) as? [String: Any],
              root["sections"] is [Any] else {
            let tail = output.replacingOccurrences(of: marker, with: "").split(separator: "\n").suffix(4).joined(separator: "\n")
            return .failure(Failure(message: "Could not collect usage from \(script)"
                                    + (tail.isEmpty ? " (exit \(process.terminationStatus))." : ":\n" + tail)))
        }
        return .success(parts[1])
    }
}

/// A window with the `aiuse` page: weekly meters, Refresh, Compact, Pin, and a re-login button
/// on rows whose account has signed out.
@MainActor
final class UsageWindow: NSObject, WKScriptMessageHandler, NSWindowDelegate {
    let window: NSWindow
    private let usage: Usage
    private let store: Projects
    private let web: WKWebView
    private var ready = false
    private var awaitingLogin = false
    private let defaults = UserDefaults.standard
    private var pinned = false
    private var compact: Bool
    private var fullSize: NSSize
    private static let compactWidth: CGFloat = 640

    init(usage: Usage, store: Projects) {
        self.usage = usage
        self.store = store
        compact = defaults.bool(forKey: "usageCompact")
        let saved = defaults.array(forKey: "usageFullSize") as? [Double] ?? []
        fullSize = saved.count == 2 ? NSSize(width: saved[0], height: saved[1]) : NSSize(width: 1180, height: 780)

        let screen = NSScreen.main?.visibleFrame.size ?? NSSize(width: 1280, height: 800)
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: min(1180, screen.width - 80), height: min(780, screen.height - 80)),
                          styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
        let backdrop = NSVisualEffectView(frame: window.contentView?.bounds ?? .zero)
        backdrop.material = .underWindowBackground
        backdrop.blendingMode = .behindWindow
        backdrop.state = .active
        web = WKWebView(frame: backdrop.bounds, configuration: WKWebViewConfiguration())
        super.init()

        window.identifier = NSUserInterfaceItemIdentifier("usage")
        window.title = "AI Usage"
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.minSize = NSSize(width: 420, height: 220)
        window.isReleasedWhenClosed = false
        window.center()
        window.setFrameAutosaveName("AIUsageWindow")
        window.delegate = self
        web.configuration.userContentController.add(self, name: "aiuse")
        web.setValue(false, forKey: "drawsBackground")
        web.autoresizingMask = [.width, .height]
        backdrop.addSubview(web)
        window.contentView = backdrop
        if let page = Bundle.main.url(forResource: "AIUsage", withExtension: "html") {
            web.loadFileURL(page, allowingReadAccessTo: page.deletingLastPathComponent())
        } else {
            web.loadHTMLString("<p style='font: 13px -apple-system; padding: 20px'>AIUsage.html is missing from the app. Run ./build.sh again.</p>", baseURL: nil)
        }
        usage.changed = { [weak self] in self?.push() }
        if defaults.bool(forKey: "usagePinned") { togglePin() }
    }

    func show() {
        NSApp.activate(ignoringOtherApps: true)
        window.deminiaturize(nil)
        window.makeKeyAndOrderFront(nil)
    }

    func refresh() { usage.refresh() }

    func togglePin() {
        pinned.toggle()
        window.level = pinned ? .floating : .normal
        window.collectionBehavior = pinned ? .canJoinAllSpaces : []
        defaults.set(pinned, forKey: "usagePinned")
        pushState()
    }

    func toggleCompact() {
        compact.toggle()
        pushState()
        let frame = window.frame
        if compact {
            fullSize = frame.size
            defaults.set([Double(frame.width), Double(frame.height)], forKey: "usageFullSize")
            setFrame(width: Self.compactWidth, height: frame.height) // the page then reports its height
        } else {
            setFrame(width: max(fullSize.width, 800), height: max(fullSize.height, 400))
        }
        defaults.set(compact, forKey: "usageCompact")
    }

    private func setFrame(width: CGFloat, height: CGFloat) {
        let frame = window.frame
        window.setFrame(NSRect(x: frame.minX, y: frame.maxY - height, width: width, height: height), display: true, animate: true)
    }

    private func run(_ script: String) {
        if ready { web.evaluateJavaScript(script, completionHandler: nil) }
    }

    private static func literal(_ value: Any) -> String {
        String(decoding: (try? JSONSerialization.data(withJSONObject: value, options: .fragmentsAllowed)) ?? Data("null".utf8), as: UTF8.self)
    }

    private func pushState() {
        run("setState(\(Self.literal(["pinned": pinned, "compact": compact])))")
    }

    private func push() {
        if let json = usage.json {
            run("update(\(json), \(Int(usage.nextAt.timeIntervalSince1970 * 1000)), \(Int(Usage.interval)))")
        }
        if let error = usage.error { showError(error) }
        if usage.loading { run("setBusy(true)") }
    }

    private func showError(_ text: String) { run("showError(\(Self.literal(text)))") }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any], let kind = body["type"] as? String else { return }
        switch kind {
        case "ready":
            ready = true
            pushState()
            push()
        case "refresh": refresh()
        case "pin": togglePin()
        case "compact": toggleCompact()
        case "fix": relogin(section: body["section"] as? String ?? "", profile: body["profile"] as? String ?? "")
        case "size":
            // Compact mode keeps the window as tall as the page.
            guard body["compact"] as? Bool == true, let content = body["height"] as? Double else { return }
            let titleBar = window.frame.height - window.contentLayoutRect.height
            let limit = (window.screen ?? NSScreen.main)?.visibleFrame.height ?? 800
            setFrame(width: window.frame.width, height: min(content + titleBar + 8, limit))
        default: break
        }
    }

    private func relogin(section: String, profile: String) {
        guard let words = usage.fixCommand(section: section, profile: profile) else { return }
        let command = words.joined(separator: " ")
        func launch(target: TerminalDestination?) throws {
            try Terminal.launch(in: Projects.home, command: words[0], arguments: Array(words.dropFirst()), target: target) { [weak self] result in
                switch result {
                case .success: self?.awaitingLogin = true
                case .failure(let error): self?.showError("Could not open Terminal for “\(command)”: \(TerminalTabs.message(error))")
                }
            }
        }
        do {
            // A closed destination window falls back to Terminal's front window.
            do { try launch(target: store.destination) } catch TabError.destinationClosed { try launch(target: nil) }
        } catch { showError("Could not open Terminal for “\(command)”: \(error.localizedDescription)") }
    }

    func windowDidBecomeKey(_ notification: Notification) {
        // Back from signing in: fetch again so the row shows its new status.
        if awaitingLogin { awaitingLogin = false; refresh() }
    }
}
