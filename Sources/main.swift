import AppKit
import Carbon
import SwiftUI

extension Notification.Name {
    static let escapeLauncher = Notification.Name("AICLILauncherEscapeLauncher")
    static let moveProjectSelection = Notification.Name("AICLILauncherMoveSelection")
    static let focusSearch = Notification.Name("AICLILauncherFocusSearch")
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuItemValidation {
    private let store = Projects()
    private let usage = Usage()
    private lazy var usageWindow = UsageWindow(usage: usage, store: store)
    private var item: NSStatusItem!
    private var window: NSWindow!

    private let shortcuts = Shortcuts()
    private var settings: NSWindow?
    private var commandItems: [LauncherCommand: NSMenuItem] = [:]
    private var keyMonitor: Any?

    func applicationDidFinishLaunching(_ notification: Notification) {
        installMenus()
        shortcuts.changed = { [weak self] in self?.syncMenuKeys() }
        NotificationCenter.default.addObserver(self, selector: #selector(globalShow), name: .showLauncher, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(showSettings), name: .shortcutSettings, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(showUsage), name: .showUsage, object: nil)
        shortcuts.start()
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            return self.handleKey(event)
        }

        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = item.button {
            button.image = NSImage(systemSymbolName: "rectangle.stack.badge.play", accessibilityDescription: "AI CLI Launcher")
                ?? NSImage(systemSymbolName: "terminal", accessibilityDescription: "AI CLI Launcher")
            button.toolTip = "AI CLI Launcher"
            button.target = self
            button.action = #selector(toggle)
        }
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 610, height: 595),
                          styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
        window.identifier = NSUserInterfaceItemIdentifier("projects")
        window.title = "AI CLI Launcher"
        window.titleVisibility = .hidden
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: LauncherView(store: store))
        window.minSize = NSSize(width: 500, height: 410)
        window.center()
        window.setFrameAutosaveName("ProjectLauncherWindow")
        window.delegate = self
        show()
        usage.start()
    }

    private func installMenus() {
        let main = NSMenu()
        func menu(_ title: String) -> NSMenu {
            let menu = NSMenu(title: title)
            main.addItem(withTitle: title, action: nil, keyEquivalent: "").submenu = menu
            return menu
        }
        func addCommands(_ actions: [LauncherCommand], to menu: NSMenu) {
            for action in actions {
                let entry = menu.addItem(withTitle: action.title, action: #selector(runCommand(_:)), keyEquivalent: "")
                entry.target = self
                entry.representedObject = action.rawValue
                commandItems[action] = entry
            }
        }
        let app = menu("AI CLI Launcher")
        app.addItem(withTitle: "About AI CLI Launcher", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        app.addItem(.separator())
        app.addItem(withTitle: "Keyboard Shortcuts…", action: #selector(showSettings), keyEquivalent: ",").target = self
        app.addItem(.separator())
        app.addItem(withTitle: "Hide AI CLI Launcher", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        app.addItem(withTitle: "Hide Others", action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h").keyEquivalentModifierMask = [.command, .option]
        app.addItem(withTitle: "Show All", action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: "")
        app.addItem(.separator())
        app.addItem(withTitle: "Quit AI CLI Launcher", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")

        let project = menu("Project")
        addCommands([.newFolder, .renameFolder], to: project)
        project.addItem(.separator())
        addCommands([.claude, .codex, .opencode, .returnTab, .resume, .star], to: project)
        addCommands([.chooseClaude, .chooseCodex, .pin], to: project)
        project.addItem(.separator())
        addCommands([.chooseFolder, .refresh], to: project)

        let edit = menu("Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "z").keyEquivalentModifierMask = [.command, .shift]
        edit.addItem(.separator())
        for (title, selector, key) in [("Cut", "cut:", "x"), ("Copy", "copy:", "c"), ("Paste", "paste:", "v"), ("Select All", "selectAll:", "a")] {
            edit.addItem(withTitle: title, action: NSSelectorFromString(selector), keyEquivalent: key)
        }
        edit.addItem(.separator())
        addCommands([.find], to: edit)
        let view = menu("View")
        addCommands([.all, .starred, .recent], to: view)
        view.addItem(.separator())
        view.addItem(withTitle: "Toggle Full Screen", action: #selector(NSWindow.toggleFullScreen(_:)), keyEquivalent: "f").keyEquivalentModifierMask = [.control, .command]
        let windows = menu("Window")
        windows.addItem(withTitle: "Show AI CLI Launcher", action: #selector(globalShow), keyEquivalent: "").target = self
        addCommands([.usage], to: windows)
        windows.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windows.addItem(withTitle: "Zoom", action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        windows.addItem(withTitle: "Close Window", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        NSApp.windowsMenu = windows
        NSApp.mainMenu = main
        syncMenuKeys()
    }

    private func syncMenuKeys() {
        for (action, item) in commandItems {
            let combo = shortcuts.binding(action)
            item.keyEquivalent = combo.key
            item.keyEquivalentModifierMask = combo.modifiers
        }
    }

    private var launcherIsKey: Bool {
        window != nil && window.isKeyWindow && window.attachedSheet == nil && NSApp.modalWindow == nil
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        guard let name = item.representedObject as? String, let action = LauncherCommand(rawValue: name) else { return true }
        if action == .usage { return true }
        guard launcherIsKey else { return false }
        switch action {
        case .returnTab: return store.keyboardTarget.map { !store.tabs(for: $0).isEmpty } ?? false
        case .resume: return store.keyboardTarget.flatMap { store.details($0).lastAgent } != nil
        case .claude, .codex, .opencode, .star, .pin, .chooseClaude, .chooseCodex, .renameFolder: return store.keyboardTarget != nil
        default: return true
        }
    }

    @objc private func runCommand(_ item: NSMenuItem) {
        guard validateMenuItem(item), let name = item.representedObject as? String, let action = LauncherCommand(rawValue: name) else { return }
        if action == .usage { showUsage(); return }
        NotificationCenter.default.post(name: .launcherCommand, object: action)
    }

    private func handleKey(_ event: NSEvent) -> NSEvent? {
        if let settings, settings.isKeyWindow, let action = shortcuts.recording {
            if !event.isARepeat { shortcuts.record(event, for: action) }
            return nil
        }
        if usageWindow.window.isKeyWindow, event.modifierFlags.intersection(KeyCombo.supported) == .command {
            // The same keys as the aiuse window.
            switch Int(event.keyCode) {
            case kVK_ANSI_R: usageWindow.refresh()
            case kVK_ANSI_1: usageWindow.toggleCompact()
            case kVK_ANSI_T: usageWindow.togglePin()
            default: return event
            }
            return nil
        }
        guard launcherIsKey else { return event }
        let flags = event.modifierFlags.intersection(KeyCombo.supported)
        if !flags.isEmpty {
            // Option-only and Control-only combinations also work in a text field.
            for (action, item) in commandItems {
                guard let custom = shortcuts.overrides[action.rawValue], custom != .off,
                      custom.flags == flags.rawValue, custom.code == UInt32(event.keyCode) else { continue }
                if !event.isARepeat { runCommand(item) }
                return nil
            }
            return event
        }
        if let editor = window.firstResponder as? NSTextView, editor.hasMarkedText() { return event }
        switch event.keyCode {
        case 125, 126:
            NotificationCenter.default.post(name: .moveProjectSelection, object: event.keyCode == 125 ? 1 : -1)
        case 53:
            NotificationCenter.default.post(name: .escapeLauncher, object: nil)
        default: return event
        }
        return nil
    }

    @objc private func showSettings() {
        if settings == nil {
            let panel = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 470, height: 625),
                                 styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
            panel.title = "Keyboard Shortcuts"
            panel.isReleasedWhenClosed = false
            panel.contentView = NSHostingView(rootView: ShortcutSettings(shortcuts: shortcuts))
            panel.center()
            panel.delegate = self
            settings = panel
        }
        settings?.makeKeyAndOrderFront(nil)
    }

    @objc private func showUsage() { usageWindow.show() }

    @objc private func globalShow() {
        if settings?.isKeyWindow == true, let action = shortcuts.recording {
            shortcuts.assign(shortcuts.binding(.show), to: action)
            return
        }
        NSApp.unhide(nil)
        show()
        if window.attachedSheet == nil { focus() }
    }

    func windowDidResignKey(_ notification: Notification) {
        if let sender = notification.object as? NSWindow, sender === settings { shortcuts.recording = nil }
    }

    @objc private func focus() { NotificationCenter.default.post(name: .focusSearch, object: nil) }
    private func show() {
        NSApp.activate(ignoringOtherApps: true)
        window.deminiaturize(nil)
        window.makeKeyAndOrderFront(nil)
    }
    @objc private func toggle() {
        if window.attachedSheet != nil { show(); return }
        if window.isVisible && window.isKeyWindow { window.orderOut(nil) } else { show() }
    }
    func windowDidBecomeKey(_ notification: Notification) {
        guard let sender = notification.object as? NSWindow, sender === window else { return }
        store.refresh()
        store.refreshTabs()
        DispatchQueue.main.async { self.focus() }
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        show()
        return true
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}

let application = NSApplication.shared
let delegate = AppDelegate()
application.delegate = delegate
application.setActivationPolicy(.regular)
application.run()
