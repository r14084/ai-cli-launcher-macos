import AppKit
import SwiftUI

enum Agent: String, CaseIterable, Identifiable, Codable {
    case codex, claude, opencode
    var id: Self { self }
    var buttonTitle: String { self == .claude ? "Claude" : title }
    var title: String {
        switch self {
        case .codex: "Codex"
        case .claude: "Claude Code"
        case .opencode: "OpenCode"
        }
    }

    func profiles(home: URL) -> [String] {
        guard self != .opencode else { return [] }
        return (1...8).map { "\(rawValue)-\($0)" }.filter {
            FileManager.default.isExecutableFile(atPath: home.appendingPathComponent(".local/bin/\($0)").path)
        }
    }
}

enum SessionAction {
    case new, latest, choose, saved(String)

    func arguments(for agent: Agent) -> [String] {
        switch (self, agent) {
        case (.new, .opencode): ["--auto"]
        case (.new, .claude), (.new, .codex): []
        case (.latest, .codex): ["resume", "--last"]
        case (.latest, .claude): ["--continue"]
        case (.latest, .opencode): ["--auto", "--continue"]
        case (.choose, .codex): ["resume"]
        case (.choose, .claude): ["-r"]
        case (.choose, .opencode): ["session", "list"]
        case (.saved(let id), .codex): ["resume", id]
        case (.saved(let id), .claude): ["-r", id]
        case (.saved(let id), .opencode): ["--auto", "--session", id]
        }
    }
}

struct SessionPin: Codable, Identifiable {
    var id = UUID()
    let title: String
    let agent: Agent
    let command: String
    let sessionID: String
}

enum ProjectHighlight: String, Codable, CaseIterable {
    case red, orange, yellow, green, blue, purple, pink

    var color: Color {
        switch self {
        case .red: .red
        case .orange: .orange
        case .yellow: .yellow
        case .green: .green
        case .blue: .blue
        case .purple: .purple
        case .pink: .pink
        }
    }
}

struct ProjectInfo: Codable {
    var starred = false
    var highlight: ProjectHighlight?
    var lastOpened: Date?
    var lastAgent: Agent?
    var commands = [String: String]()
    var pins = [SessionPin]()
}

@MainActor
final class Projects: ObservableObject {
    static let home = URL(fileURLWithPath: NSHomeDirectoryForUser(NSUserName()) ?? NSHomeDirectory(), isDirectory: true)

    /// Until a projects folder is chosen: the first common code folder that exists, else the home folder.
    static var defaultRoot: URL {
        ["Developer", "Projects", "Code", "src", "GitHub"].lazy
            .map { home.appendingPathComponent($0, isDirectory: true) }
            .first { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true } ?? home
    }
    @Published var root: URL
    @Published var folders = [URL]()
    @Published var info: [String: ProjectInfo]
    @Published var scanError: String?
    @Published var scanning = false
    private var scanningRoot: URL?
    private var scanID = UUID()
    private var pendingLaunches = [URL: Int]()
    var keyboardTarget: URL?
    @Published var launchError: String?
    @Published private(set) var openTabs: [OpenProjectTab]
    @Published private(set) var destination: TerminalDestination?
    @Published private(set) var colorNames: [String: String]
    private var checkingTabs = false
    let profiles: [Agent: [String]]
    let defaults = UserDefaults.standard

    init() {
        let path = defaults.string(forKey: "root") ?? Self.defaultRoot.path
        root = URL(fileURLWithPath: path, isDirectory: true)
        info = defaults.data(forKey: "projects").flatMap { try? JSONDecoder().decode([String: ProjectInfo].self, from: $0) } ?? [:]
        openTabs = defaults.data(forKey: "openTabs").flatMap { try? JSONDecoder().decode([OpenProjectTab].self, from: $0) } ?? []
        destination = defaults.data(forKey: "terminalDestination").flatMap { try? JSONDecoder().decode(TerminalDestination.self, from: $0) }
        colorNames = defaults.dictionary(forKey: "colorNames") as? [String: String] ?? [:]
        profiles = Dictionary(uniqueKeysWithValues: Agent.allCases.map { ($0, $0.profiles(home: Self.home)) })
    }

    func refresh(force: Bool = false) {
        let directory = root
        guard force || scanningRoot != directory else { return }
        let id = UUID()
        scanID = id
        scanningRoot = directory
        scanning = true
        Task {
            let result = await Task.detached(priority: .userInitiated) {
                Result {
                    let children = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])
                    return children.filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
                        .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
                }
            }.value
            guard directory == root, id == scanID else { return }
            scanningRoot = nil
            scanning = false
            switch result {
            case .success(let items):
                folders = items
                scanError = nil
            case .failure(let error):
                folders = []
                scanError = error.localizedDescription
            }
        }
    }

    func chooseRoot() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.prompt = "Use folder"
        panel.directoryURL = root
        if panel.runModal() == .OK, let url = panel.url {
            root = url
            defaults.set(url.path, forKey: "root")
            refresh()
        }
    }

    func details(_ folder: URL) -> ProjectInfo { info[folder.path] ?? ProjectInfo() }

    func update(_ folder: URL, _ edit: (inout ProjectInfo) -> Void) {
        var value = details(folder)
        edit(&value)
        info[folder.path] = value
        saveInfo()
    }

    private func saveInfo() {
        if let data = try? JSONEncoder().encode(info) { defaults.set(data, forKey: "projects") }
    }

    func saveFolder(named name: String, renaming source: URL?) throws -> URL {
        let bytes = name.utf8
        guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              bytes.first != UInt8(ascii: "."), !bytes.contains(UInt8(ascii: "/")), !bytes.contains(0) else {
            throw FolderError("Enter a visible folder name without a slash or a leading dot.")
        }
        let destination = root.appendingPathComponent(name, isDirectory: true)
        let result: Int32
        if let source {
            var isDirectory: ObjCBool = false
            guard source.deletingLastPathComponent().standardizedFileURL == root.standardizedFileURL,
                  FileManager.default.fileExists(atPath: source.path, isDirectory: &isDirectory), isDirectory.boolValue else {
                throw FolderError("This project folder is no longer available.")
            }
            guard pendingLaunches[source] == nil else {
                throw FolderError("A CLI is opening this folder. Try again once Terminal opens.")
            }
            // The exclusive rename also supports case-only changes on the default Mac volume.
            result = renamex_np(source.path, destination.path, UInt32(RENAME_EXCL))
        } else {
            result = mkdir(destination.path, 0o777)
        }
        guard result == 0 else {
            let code = errno
            if code == EEXIST || code == ENOTEMPTY {
                throw FolderError("An item named “\(name)” already exists here. Choose another name.")
            }
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(code))
        }
        let previous = source.flatMap { info.removeValue(forKey: $0.path) }
        info[destination.path] = previous
        if let source {
            for index in openTabs.indices where openTabs[index].path == source.path {
                openTabs[index].path = destination.path
            }
            saveOpenTabs()
        }
        saveInfo()
        folders.removeAll { $0 == source || $0 == destination }
        folders.append(destination)
        folders.sort { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
        refresh(force: true)
        return destination
    }

    func command(_ agent: Agent, in folder: URL) -> String {
        details(folder).commands[agent.rawValue] ?? agent.rawValue
    }

    func open(_ folder: URL, using agent: Agent, action: SessionAction = .new, pinnedCommand: String? = nil) {
        do {
            let command = pinnedCommand ?? self.command(agent, in: folder)
            let target = destination
            try Terminal.launch(in: folder, command: command, arguments: action.arguments(for: agent), target: target) { result in
                if let count = self.pendingLaunches[folder] {
                    self.pendingLaunches[folder] = count > 1 ? count - 1 : nil
                }
                switch result {
                case .failure(let error): self.launchError = TerminalTabs.message(error); return
                case .success(let tab):
                    if let tab {
                        self.openTabs.append(OpenProjectTab(path: folder.path, agent: agent, tab: tab))
                        self.saveOpenTabs()
                        if var current = self.destination, current.id == target?.id, !current.windowIDs.contains(tab.windowID) {
                            current.windowIDs.append(tab.windowID)
                            self.setDestination(current)
                        }
                    }
                }
                self.update(folder) {
                    $0.lastOpened = Date()
                    $0.lastAgent = agent
                    $0.commands[agent.rawValue] = command
                }
            }
            pendingLaunches[folder, default: 0] += 1
        } catch { launchError = error.localizedDescription }
    }

    func tabs(for folder: URL) -> [OpenProjectTab] {
        openTabs.filter { $0.path == folder.path }.reversed()
    }

    private func saveOpenTabs() {
        defaults.set(try? JSONEncoder().encode(openTabs), forKey: "openTabs")
    }

    func refreshTabs() {
        guard !openTabs.isEmpty, !checkingTabs else { return }
        checkingTabs = true
        let snapshot = openTabs
        let instance = TerminalProcess.running.map(TerminalProcess.init)
        Task {
            let closed = await TerminalTabs.shared.closedIDs(snapshot, running: instance)
            if !closed.isEmpty {
                openTabs.removeAll { closed.contains($0.id) }
                saveOpenTabs()
                if var target = destination, let first = target.windowIDs.first {
                    let surviving = Set(openTabs.filter { $0.process == target.process }.map { $0.tab.windowID })
                    target.windowIDs.removeAll { $0 != first && !surviving.contains($0) }
                    setDestination(target)
                }
            }
            checkingTabs = false
        }
    }

    func focusTab(_ entry: OpenProjectTab) {
        Task {
            do {
                guard let app = TerminalProcess.running else { throw TabError.closed }
                try await TerminalTabs.shared.focus(entry, running: TerminalProcess(app))
            } catch {
                launchError = TerminalTabs.message(error)
                refreshTabs()
            }
        }
    }

    func useFrontTerminalWindow() {
        Task {
            do {
                guard let app = TerminalProcess.running else { throw TabError.noWindow }
                setDestination(try await TerminalTabs.shared.frontWindow(in: TerminalProcess(app)))
            } catch { launchError = TerminalTabs.message(error) }
        }
    }

    func setDestination(_ target: TerminalDestination?) {
        destination = target
        if let target { defaults.set(try? JSONEncoder().encode(target), forKey: "terminalDestination") }
        else { defaults.removeObject(forKey: "terminalDestination") }
    }

    func colorName(_ color: ProjectHighlight) -> String { colorNames[color.rawValue] ?? color.rawValue.capitalized }

    func saveColorNames(_ values: [String: String]) {
        colorNames = values.compactMapValues {
            let name = $0.trimmingCharacters(in: .whitespacesAndNewlines)
            return name.isEmpty ? nil : name
        }
        defaults.set(colorNames, forKey: "colorNames")
    }
}

private struct FolderError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}
