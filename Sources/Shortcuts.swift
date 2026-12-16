import AppKit
import Carbon
import SwiftUI

enum LauncherCommand: String, CaseIterable, Identifiable {
    case show, find, newFolder, renameFolder, claude, codex, opencode, returnTab, resume, chooseClaude, chooseCodex, pin, star, refresh, chooseFolder, all, starred, recent, usage
    var id: Self { self }

    var title: String {
        switch self {
        case .show: "Show AI CLI Launcher"
        case .find: "Find Project"
        case .newFolder: "New Project Folder…"
        case .renameFolder: "Rename Project Folder…"
        case .claude: "Start Claude Code"
        case .codex: "Start Codex"
        case .opencode: "Start OpenCode"
        case .resume: "Resume Latest Session"
        case .returnTab: "Return to Open Tab"
        case .chooseClaude: "Choose Claude Session…"
        case .chooseCodex: "Choose Codex Session…"
        case .pin: "Pin a Session…"
        case .star: "Toggle Star"
        case .refresh: "Refresh Projects"
        case .chooseFolder: "Change Projects Folder…"
        case .all: "All Projects"
        case .starred: "Starred Projects"
        case .recent: "Recent Projects"
        case .usage: "AI Usage"
        }
    }

    var standard: KeyCombo {
        switch self {
        case .show: KeyCombo("m", kVK_ANSI_M, [.control, .option, .command])
        case .find: KeyCombo("f", kVK_ANSI_F)
        case .newFolder: KeyCombo("n", kVK_ANSI_N, [.command, .shift])
        case .renameFolder: KeyCombo("r", kVK_ANSI_R, [.command, .option])
        case .claude: KeyCombo("1", kVK_ANSI_1)
        case .codex: KeyCombo("2", kVK_ANSI_2)
        case .opencode: KeyCombo("3", kVK_ANSI_3)
        case .resume: KeyCombo("r", kVK_ANSI_R, [.command, .shift])
        case .returnTab: KeyCombo("j", kVK_ANSI_J)
        case .chooseClaude: KeyCombo("1", kVK_ANSI_1, [.command, .control])
        case .chooseCodex: KeyCombo("2", kVK_ANSI_2, [.command, .control])
        case .pin: KeyCombo("p", kVK_ANSI_P, [.command, .shift])
        case .star: KeyCombo("d", kVK_ANSI_D)
        case .refresh: KeyCombo("r", kVK_ANSI_R)
        case .chooseFolder: KeyCombo("o", kVK_ANSI_O, [.command, .shift])
        case .all: KeyCombo("1", kVK_ANSI_1, [.command, .option])
        case .starred: KeyCombo("2", kVK_ANSI_2, [.command, .option])
        case .recent: KeyCombo("3", kVK_ANSI_3, [.command, .option])
        case .usage: KeyCombo("u", kVK_ANSI_U)
        }
    }
}

struct KeyCombo: Codable, Equatable {
    let key: String
    let code: UInt32
    let flags: UInt
    static let supported: NSEvent.ModifierFlags = [.command, .control, .option, .shift]
    static let off = KeyCombo("", 0, [])

    init(_ key: String, _ code: Int, _ flags: NSEvent.ModifierFlags = .command) {
        self.key = key
        self.code = UInt32(code)
        self.flags = flags.intersection(Self.supported).rawValue
    }
    var modifiers: NSEvent.ModifierFlags { .init(rawValue: flags) }
    var label: String {
        if key.isEmpty { return "Off" }
        let symbols: [(NSEvent.ModifierFlags, String)] = [(.control, "⌃"), (.option, "⌥"), (.shift, "⇧"), (.command, "⌘")]
        return symbols.filter { modifiers.contains($0.0) }.map(\.1).joined() + (key == " " ? "Space" : key.uppercased())
    }
    var carbonFlags: UInt32 {
        let masks: [(NSEvent.ModifierFlags, Int)] = [(.control, controlKey), (.option, optionKey), (.shift, shiftKey), (.command, cmdKey)]
        return masks.reduce(UInt32(0)) { modifiers.contains($1.0) ? $0 | UInt32($1.1) : $0 }
    }

    func conflicts(with other: Self) -> Bool {
        key != "" && other.key != "" && flags == other.flags && (code == other.code || key == other.key)
    }
}

extension Notification.Name {
    static let showLauncher = Notification.Name("AICLILauncherGlobalShortcut")
    static let launcherCommand = Notification.Name("AICLILauncherCommand")
    static let shortcutSettings = Notification.Name("AICLILauncherShortcutSettings")
}

@MainActor
final class Shortcuts: ObservableObject {
    @Published private(set) var overrides: [String: KeyCombo]
    @Published var issue: String?
    @Published var recording: LauncherCommand?
    private var globalRef: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private let defaultsKey = "keyboardShortcuts.v1"
    var changed: (() -> Void)?

    init() {
        overrides = UserDefaults.standard.data(forKey: defaultsKey).flatMap {
            try? JSONDecoder().decode([String: KeyCombo].self, from: $0)
        } ?? [:]
    }

    func binding(_ action: LauncherCommand) -> KeyCombo {
        if let custom = overrides[action.rawValue] { return custom }
        // An existing custom binding takes precedence over a newly introduced default.
        return overrides.values.contains { $0.conflicts(with: action.standard) } ? .off : action.standard
    }

    func start() {
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let result = InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var id = EventHotKeyID()
            guard GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                    nil, MemoryLayout<EventHotKeyID>.size, nil, &id) == noErr,
                  id.signature == 0x544D4752 else { return OSStatus(eventNotHandledErr) }
            Task { @MainActor in NotificationCenter.default.post(name: .showLauncher, object: nil) }
            return noErr
        }, 1, &type, nil, &handler)
        if result == noErr { _ = register(binding(.show)) }
        else { issue = "macOS could not enable the global shortcut (\(result))." }
    }

    private func register(_ combo: KeyCombo) -> Bool {
        if combo != .off && handler == nil { issue = "The global shortcut handler is unavailable."; return false }
        var replacement: EventHotKeyRef?
        if combo != .off {
            let status = RegisterEventHotKey(combo.code, combo.carbonFlags, EventHotKeyID(signature: 0x544D4752, id: 1),
                                             GetApplicationEventTarget(), 0, &replacement)
            guard status == noErr else {
                issue = "macOS could not register \(combo.label). It may already be in use. Choose another shortcut."
                return false
            }
        }
        if let globalRef { UnregisterEventHotKey(globalRef) }
        globalRef = replacement
        return true
    }

    @discardableResult
    func assign(_ combo: KeyCombo, to action: LauncherCommand) -> Bool {
        if combo != .off {
            if Self.reserved.contains(combo.label) {
                issue = "\(combo.label) is a standard Mac shortcut. Choose another combination."
                return false
            }
            if let other = LauncherCommand.allCases.first(where: { $0 != action && binding($0).conflicts(with: combo) }) {
                issue = "\(combo.label) is assigned to \(other.title)."
                return false
            }
        }
        if action == .show && (binding(.show) != combo || globalRef == nil) && !register(combo) { return false }
        overrides[action.rawValue] = combo == action.standard ? nil : combo
        save()
        return true
    }

    func restoreDefaults() {
        if (binding(.show) != LauncherCommand.show.standard || globalRef == nil) && !register(LauncherCommand.show.standard) { return }
        overrides = [:]
        save()
    }

    private func save() {
        issue = nil
        recording = nil
        UserDefaults.standard.set(try? JSONEncoder().encode(overrides), forKey: defaultsKey)
        changed?()
    }

    static let reserved: Set<String> = ["⌘Q", "⌘W", "⌘M", "⌘H", "⌥⌘H", "⌘,", "⌘A", "⌘X", "⌘C", "⌘V", "⌘Z", "⇧⌘Z", "⌃⌘F", "⌘Space", "⌃Space", "⌘`", "⇧⌘`", "⌥⌘Space", "⇧⌘3", "⇧⌘4", "⇧⌘5"]

    // Command shortcuts on a Thai input source use the corresponding Latin keys.
    private func shortcutKey(_ event: NSEvent) -> String? {
        let source = TISCopyCurrentASCIICapableKeyboardLayoutInputSource().takeRetainedValue()
        guard let property = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else {
            return event.characters(byApplyingModifiers: .command)?.lowercased()
        }
        let data = Unmanaged<CFData>.fromOpaque(property).takeUnretainedValue()
        let layout = UnsafeRawPointer(CFDataGetBytePtr(data)!).assumingMemoryBound(to: UCKeyboardLayout.self)
        var state: UInt32 = 0
        var length = 0
        var buffer = [UniChar](repeating: 0, count: 4)
        let result = UCKeyTranslate(layout, event.keyCode, UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()),
                                    OptionBits(kUCKeyTranslateNoDeadKeysMask), &state, buffer.count, &length, &buffer)
        return result == noErr ? String(decoding: buffer.prefix(length), as: UTF16.self).lowercased() : nil
    }

    func record(_ event: NSEvent, for action: LauncherCommand) {
        if event.keyCode == kVK_Escape { recording = nil; return }
        let flags = event.modifierFlags.intersection(KeyCombo.supported)
        guard !flags.intersection([.command, .option, .control]).isEmpty,
              let key = shortcutKey(event),
              key.count == 1, key == " " || key.unicodeScalars.allSatisfy({ CharacterSet.alphanumerics.union(.punctuationCharacters).contains($0) }) else {
            issue = "Use Command, Control, or Option with a letter, number, space, or punctuation key."
            return
        }
        assign(KeyCombo(key, Int(event.keyCode), flags), to: action)
    }
}

struct ShortcutSettings: View {
    @ObservedObject var shortcuts: Shortcuts
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Keyboard Shortcuts").font(.title2.bold())
            Text("Click a shortcut and press a new combination. Esc cancels.")
                .font(.callout).foregroundStyle(.secondary)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(LauncherCommand.allCases) { action in
                        if action == .show || action == .find {
                            Text(action == .show ? "From any app" : "In AI CLI Launcher").font(.headline).padding(.vertical, 5)
                        }
                        HStack {
                            Text(action.title)
                            Spacer()
                            Button(shortcuts.recording == action ? "Press keys…" : shortcuts.binding(action).label) {
                                shortcuts.issue = nil
                                shortcuts.recording = action
                            }.frame(minWidth: 95, alignment: .trailing)
                            .accessibilityLabel("Change shortcut for \(action.title)")
                            Button { shortcuts.assign(.off, to: action) } label: { Image(systemName: "xmark.circle") }
                                .buttonStyle(.plain).foregroundStyle(.secondary)
                                .accessibilityLabel("Disable shortcut for \(action.title)")
                        }.padding(.vertical, 3)
                    }
                }.padding(.trailing, 4)
            }
            if let issue = shortcuts.issue { Text(issue).foregroundStyle(.red).font(.callout).fixedSize(horizontal: false, vertical: true) }
            Divider()
            Button("Restore Defaults") { shortcuts.restoreDefaults() }
        }.padding(18).frame(minWidth: 420, minHeight: 390)
    }
}
