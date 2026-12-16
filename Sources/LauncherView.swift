import SwiftUI

private let accent = Color(red: 0.12, green: 0.48, blue: 0.45)
private enum Filter: String, CaseIterable { case all = "All", starred = "Starred", recent = "Recent" }

private struct FolderEdit: Identifiable {
    let id = UUID()
    let source: URL?
}

private struct TabChoice: Identifiable {
    let folder: URL
    var id: URL { folder }
}

private struct SessionRequest: Identifiable {
    let id = UUID()
    let folder: URL
    let agent: Agent
    let action: SessionAction
    var pin: SessionPin?

    var title: String {
        switch action {
        case .new: "Start a new session"
        case .latest: "Resume latest session"
        case .choose: "Choose a session"
        case .saved: "Resume \(pin?.title ?? "saved session")"
        }
    }
}

struct LauncherView: View {
    @ObservedObject var store: Projects
    @State private var query = ""
    @State private var filter = Filter.all
    @FocusState private var searching: Bool
    @State private var pinFolder: URL?
    @State private var sessionRequest: SessionRequest?
    @State private var folderEdit: FolderEdit?
    @State private var folderActionError: String?
    @State private var selection: URL?
    @State private var tabChoice: TabChoice?
    @State private var colorFilter: ProjectHighlight?
    @State private var editingColors = false

    private func returnToTab(in folder: URL) {
        let tabs = store.tabs(for: folder)
        if tabs.count == 1, let tab = tabs.first { store.focusTab(tab) }
        else if !tabs.isEmpty { tabChoice = TabChoice(folder: folder) }
    }

    private func changeQuery(_ value: String) {
        if query != value { selection = nil; query = value }
    }

    private func changeFilter(_ value: Filter) {
        if filter != value { selection = nil; filter = value }
    }

    private var visible: [URL] {
        var items = store.folders.filter { folder in
            let info = store.details(folder)
            return (query.isEmpty || folder.lastPathComponent.localizedStandardContains(query))
                && (filter != .starred || info.starred)
                && (filter != .recent || info.lastOpened != nil)
                && (colorFilter == nil || info.highlight == colorFilter)
        }
        items.sort { lhs, rhs in
            let left = store.details(lhs)
            let right = store.details(rhs)
            if left.starred != right.starred { return left.starred }
            // The stable sort keeps the folder scan's natural name order for ties.
            guard filter == .recent else { return false }
            return (left.lastOpened ?? .distantPast) > (right.lastOpened ?? .distantPast)
        }
        return items
    }

    var body: some View {
        let matches = visible
        let target = selection.flatMap { matches.contains($0) ? $0 : nil } ?? matches.first
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 11) {
                    Image(systemName: "terminal.fill")
                        .font(.system(size: 25, weight: .medium))
                        .foregroundStyle(.white)
                        .frame(width: 45, height: 45)
                        .background(accent.gradient, in: RoundedRectangle(cornerRadius: 12))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("AI CLI Launcher").font(.custom("Inter", size: 23).weight(.semibold))
                        Text((store.root.path as NSString).abbreviatingWithTildeInPath)
                            .font(.system(size: 11, design: .monospaced)).foregroundStyle(.secondary)
                            .lineLimit(1).truncationMode(.middle).help(store.root.path)
                    }
                    Spacer()
                    Button { NotificationCenter.default.post(name: .showUsage, object: nil) } label: {
                        Image(systemName: "chart.bar.xaxis").frame(width: 26, height: 26)
                    }
                    .buttonStyle(.borderless).help("AI Usage").accessibilityLabel("AI Usage")
                    Button { folderEdit = FolderEdit(source: nil) } label: {
                        Image(systemName: "folder.badge.plus").frame(width: 26, height: 26)
                    }
                    .buttonStyle(.borderless).help("New project folder").accessibilityLabel("New project folder")
                    Button { if let target { folderEdit = FolderEdit(source: target) } } label: {
                        Image(systemName: "pencil").frame(width: 26, height: 26)
                    }
                    .buttonStyle(.borderless).disabled(target == nil)
                    .help(target.map { "Rename \($0.lastPathComponent)" } ?? "Rename project folder")
                    .accessibilityLabel("Rename project folder")
                    Menu {
                        Button("AI Usage") { NotificationCenter.default.post(name: .showUsage, object: nil) }
                        Button("Keyboard Shortcuts…") { NotificationCenter.default.post(name: .shortcutSettings, object: nil) }
                        Menu("Terminal Window") {
                            if let destination = store.destination {
                                Text("Selected · " + String(destination.title.prefix(60)))
                            }
                            Button("Use Front Terminal Window") { store.useFrontTerminalWindow() }
                            Button { store.setDestination(nil) } label: {
                                if store.destination == nil { Label("Automatic", systemImage: "checkmark") }
                                else { Text("Automatic") }
                            }
                        }
                        Button("Name Highlight Colors…") { editingColors = true }
                        Button("Change projects folder…") { store.chooseRoot() }
                        Button("Refresh projects") { store.refresh() }
                        Divider()
                        Button("Quit AI CLI Launcher") { NSApp.terminate(nil) }
                    } label: { Image(systemName: "gearshape") }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                    .accessibilityLabel("Settings").help("Settings")
                }
                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("Find a project", text: Binding(get: { query }, set: changeQuery))
                        .textFieldStyle(.plain).font(.system(size: 15))
                        .focused($searching)
                    if !query.isEmpty {
                        Button { changeQuery(""); searching = true } label: { Image(systemName: "xmark.circle.fill") }
                            .buttonStyle(.plain).foregroundStyle(.secondary).accessibilityLabel("Clear search")
                    }
                }
                .padding(11).background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 9))
                .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(.secondary.opacity(0.28)))
                HStack(spacing: 6) {
                    ForEach(Filter.allCases, id: \.self) { tab in
                        Button { changeFilter(tab) } label: {
                            Text(tab.rawValue).font(.system(size: 12, weight: .semibold))
                                .padding(.horizontal, 11).padding(.vertical, 5)
                                .background(tab == filter ? accent.opacity(0.16) : .clear, in: Capsule())
                        }.buttonStyle(.plain)
                        .foregroundStyle(tab == filter ? Color.primary : .secondary)
                    }
                    Menu {
                        Picker("Filter by color", selection: $colorFilter) {
                            Text("All Colors").tag(ProjectHighlight?.none)
                            ForEach(ProjectHighlight.allCases, id: \.self) { color in
                                Label(store.colorName(color), systemImage: "circle.fill")
                                    .foregroundStyle(color.color).tag(Optional(color))
                            }
                        }.pickerStyle(.inline)
                        Divider()
                        Button("Name Highlight Colors…") { editingColors = true }
                    } label: {
                        Label(colorFilter.map(store.colorName) ?? "Color", systemImage: "line.3.horizontal.decrease.circle")
                            .lineLimit(1).foregroundStyle(colorFilter?.color ?? .secondary)
                    }
                    .menuStyle(.borderlessButton).fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: 125, alignment: .leading).accessibilityLabel("Filter by color")
                    .accessibilityValue(colorFilter.map(store.colorName) ?? "All Colors").help("Filter by color")
                    Spacer()
                    Text("\(matches.count) \(matches.count == 1 ? "project" : "projects")")
                        .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
            }.padding(.horizontal, 20).padding(.top, 15).padding(.bottom, 11)
            Divider()
            if store.scanning && store.folders.isEmpty {
                ProgressView("Reading projects…").frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let error = store.scanError {
                ContentUnavailableView {
                    Label("Unable to read folder", systemImage: "folder.badge.questionmark")
                } description: { Text(error) } actions: {
                    Button("Choose folder…") { store.chooseRoot() }
                    Button("Try again") { store.refresh() }
                }
            } else if matches.isEmpty {
                ContentUnavailableView(query.isEmpty ? emptyTitle : "No matching projects", systemImage: "folder", description: Text(emptyMessage))
            } else {
                ScrollViewReader { reader in
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(matches, id: \.path) { folder in
                                ProjectRow(store: store, folder: folder, selected: folder == target,
                                           select: { selection = folder }, requestSession: { sessionRequest = $0 },
                                           returnToTab: { returnToTab(in: folder) },
                                           addPin: { pinFolder = folder })
                                    .contentShape(Rectangle())
                                    .accessibilityAddTraits(folder == target ? .isSelected : [])
                                    .simultaneousGesture(TapGesture().onEnded { selection = folder })
                                    .contextMenu {
                                        Button("Rename…", systemImage: "pencil") { folderEdit = FolderEdit(source: folder) }
                                        Button("Open in Finder", systemImage: "folder") {
                                            if !NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: folder.path) {
                                                folderActionError = "Finder couldn’t open \(folder.path)."
                                            }
                                        }
                                        Button("Copy Path", systemImage: "doc.on.doc") {
                                            let pasteboard = NSPasteboard.general
                                            pasteboard.clearContents()
                                            if !pasteboard.setString(folder.path, forType: .string) {
                                                folderActionError = "Couldn’t copy the path to the clipboard."
                                            }
                                        }
                                    }
                                    .id(folder)
                                Divider().padding(.leading, 56)
                            }
                        }.padding(.horizontal, 12)
                    }
                    .onChange(of: target, initial: true) { _, url in if let url { reader.scrollTo(url) } }
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            Divider()
            HStack {
                Label("Choose a CLI to open Terminal", systemImage: "terminal")
                Spacer()
                Text("↑↓  Select project")
            }.font(.caption).foregroundStyle(.secondary).padding(.horizontal, 20).padding(.vertical, 10)
        }
        .frame(minWidth: 490, minHeight: 390)
        .onReceive(NotificationCenter.default.publisher(for: .focusSearch)) { _ in searching = true }
        .onReceive(NotificationCenter.default.publisher(for: .escapeLauncher)) { _ in
            if query.isEmpty { NSApp.keyWindow?.performClose(nil) }
            else { changeQuery(""); searching = true }
        }
        .onChange(of: target, initial: true) { _, url in store.keyboardTarget = url }
        .onReceive(NotificationCenter.default.publisher(for: .moveProjectSelection)) { note in
            guard let step = note.object as? Int, let target, let index = matches.firstIndex(of: target) else { return }
            selection = matches[min(max(index + step, 0), matches.count - 1)]
        }
        .onReceive(NotificationCenter.default.publisher(for: .launcherCommand)) { note in
            guard let command = note.object as? LauncherCommand else { return }
            switch command {
            case .all: changeFilter(.all)
            case .returnTab: if let target { returnToTab(in: target) }
            case .starred: changeFilter(.starred)
            case .recent: changeFilter(.recent)
            case .newFolder: folderEdit = FolderEdit(source: nil)
            case .renameFolder: if let target { folderEdit = FolderEdit(source: target) }
            case .find: searching = true
            case .claude: if let target { store.open(target, using: .claude) }
            case .codex: if let target { store.open(target, using: .codex) }
            case .opencode: if let target { store.open(target, using: .opencode) }
            case .resume:
                if let target, let agent = store.details(target).lastAgent {
                    sessionRequest = SessionRequest(folder: target, agent: agent, action: .latest)
                }
            case .chooseClaude, .chooseCodex:
                if let target {
                    sessionRequest = SessionRequest(folder: target, agent: command == .chooseClaude ? .claude : .codex, action: .choose)
                }
            case .pin: pinFolder = target
            case .star: if let target { store.update(target) { $0.starred.toggle() } }
            case .refresh: store.refresh()
            case .chooseFolder: store.chooseRoot()
            case .show, .usage: break
            }
        }
        .task {
            while !Task.isCancelled {
                if NSApp.isActive && NSApp.keyWindow?.identifier?.rawValue == "projects" { store.refreshTabs() }
                do { try await Task.sleep(for: .seconds(5)) } catch { return }
            }
        }
        .sheet(item: $tabChoice) { choice in
            VStack(alignment: .leading, spacing: 12) {
                Text("Return to an open tab").font(.title2.bold())
                Text(choice.folder.lastPathComponent).foregroundStyle(.secondary)
                let tabs = store.tabs(for: choice.folder)
                if tabs.isEmpty { Text("These tabs have closed.") }
                ScrollView {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(tabs) { tab in
                            Button { tabChoice = nil; store.focusTab(tab) } label: {
                                Label(tab.label, systemImage: "terminal").frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                    }
                }.frame(height: CGFloat(min(tabs.count, 7)) * 32)
                HStack { Spacer(); Button("Cancel") { tabChoice = nil }.keyboardShortcut(.cancelAction) }
            }.padding(20).frame(width: 345)
        }
        .sheet(isPresented: $editingColors) {
            ColorNameEditor(store: store)
        }
        .sheet(item: $folderEdit) { edit in
            FolderEditor(source: edit.source, root: store.root) { name in
                let folder = try store.saveFolder(named: name, renaming: edit.source)
                if edit.source == nil { filter = .all; colorFilter = nil }
                if !name.localizedStandardContains(query) { query = "" }
                selection = folder
                folderEdit = nil
            }
        }
        .sheet(isPresented: Binding(get: { pinFolder != nil }, set: { if !$0 { pinFolder = nil } })) {
            if let folder = pinFolder { PinEditor(store: store, folder: folder) }
        }
        .sheet(item: $sessionRequest) { request in
            VStack(alignment: .leading, spacing: 12) {
                Text(request.title).font(.title2.bold())
                Text(request.folder.lastPathComponent)
                HStack {
                    Spacer()
                    Button("Cancel") { sessionRequest = nil }.keyboardShortcut(.cancelAction)
                    Button(request.agent.buttonTitle) {
                        sessionRequest = nil
                        store.open(request.folder, using: request.agent, action: request.action, pinnedCommand: request.pin?.command)
                    }
                }
            }.padding(20).frame(minWidth: 300)
        }
        .alert("Terminal", isPresented: Binding(get: { store.launchError != nil }, set: { if !$0 { store.launchError = nil } })) {
            Button("OK") { store.launchError = nil }
        } message: { Text(store.launchError ?? "") }
        .alert("Project Folder", isPresented: Binding(get: { folderActionError != nil }, set: { if !$0 { folderActionError = nil } })) {
            Button("OK") { folderActionError = nil }
        } message: { Text(folderActionError ?? "") }
    }

    private var emptyTitle: String {
        if let colorFilter { return "No projects in \(store.colorName(colorFilter))" }
        switch filter { case .all: return "No projects yet"; case .starred: return "No starred projects"; case .recent: return "No recent projects" }
    }
    private var emptyMessage: String {
        if colorFilter != nil { return "Choose All Colors to clear the color filter." }
        if !query.isEmpty { return "Try another project name." }
        switch filter {
        case .all: return "Click the folder with a plus to create your first project."
        case .starred: return "Click the star beside a project to save it here."
        case .recent: return "Projects you open appear here."
        }
    }
}

private struct ColorNameEditor: View {
    @ObservedObject var store: Projects
    @Environment(\.dismiss) private var dismiss
    @State private var names: [String: String]

    init(store: Projects) {
        self.store = store
        _names = State(initialValue: store.colorNames)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Name highlight colors").font(.title2.bold())
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 7) {
                ForEach(ProjectHighlight.allCases, id: \.self) { color in
                    GridRow {
                        Label { Text(color.rawValue.capitalized) } icon: {
                            Image(systemName: "circle.fill").foregroundStyle(color.color)
                        }
                        TextField(color.rawValue.capitalized, text: Binding(
                            get: { names[color.rawValue] ?? "" }, set: { names[color.rawValue] = $0 }))
                            .accessibilityLabel("Name for \(color.rawValue)")
                    }
                }
            }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save") { store.saveColorNames(names); dismiss() }.keyboardShortcut(.defaultAction)
            }
        }.textFieldStyle(.roundedBorder).padding(20).frame(width: 365)
    }
}

private struct FolderEditor: View {
    let source: URL?
    let root: URL
    let save: (String) throws -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var error: String?
    @FocusState private var editing: Bool

    init(source: URL?, root: URL, save: @escaping (String) throws -> Void) {
        self.source = source
        self.root = root
        self.save = save
        _name = State(initialValue: source?.lastPathComponent ?? "")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(source == nil ? "New project folder" : "Rename project folder").font(.title2.bold())
            Text(((source ?? root).path as NSString).abbreviatingWithTildeInPath)
                .font(.callout).foregroundStyle(.secondary).lineLimit(2).truncationMode(.middle)
            TextField("Folder name", text: $name).textFieldStyle(.roundedBorder).focused($editing)
                .onChange(of: name) { _, _ in error = nil }
            if let error { Text(error).font(.callout).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true) }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button(source == nil ? "Create" : "Rename") {
                    do { try save(name) } catch { self.error = error.localizedDescription }
                }.keyboardShortcut(.defaultAction)
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || name == source?.lastPathComponent)
            }
        }.padding(20).frame(width: 390)
            .onAppear { editing = true }
    }
}

private struct ProjectRow: View {
    @ObservedObject var store: Projects
    let folder: URL
    let selected: Bool
    let select: () -> Void
    let requestSession: (SessionRequest) -> Void
    let returnToTab: () -> Void
    let addPin: () -> Void
    @State private var hovering = false

    var body: some View {
        let info = store.details(folder)
        let folderColor = info.highlight?.color ?? accent
        let count = store.tabs(for: folder).count
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 0) {
                Button(action: select) {
                    HStack(spacing: 12) {
                        Image(systemName: "folder").foregroundStyle(folderColor)
                            .frame(width: 29, height: 29).background(folderColor.opacity(0.09), in: RoundedRectangle(cornerRadius: 7))
                        Text(folder.lastPathComponent).font(.system(size: 14, weight: .medium)).lineLimit(1).truncationMode(.middle)
                        Spacer(minLength: 0)
                    }.frame(maxHeight: .infinity).contentShape(Rectangle())
                }.buttonStyle(.plain).help("Select \(folder.path)")
                if count > 0 {
                    Button(action: returnToTab) {
                        Label("\(count) open \(count == 1 ? "tab" : "tabs")", systemImage: "macwindow.on.rectangle")
                            .font(.caption).foregroundStyle(accent)
                    }.buttonStyle(.plain).padding(.leading, 41)
                        .accessibilityLabel("Return to \(count) open \(count == 1 ? "tab" : "tabs") in \(folder.lastPathComponent)")
                }
            }
            HStack(spacing: 4) {
                ForEach([Agent.claude, .codex, .opencode]) { agent in
                    let invocation = ([store.command(agent, in: folder)] + SessionAction.new.arguments(for: agent)).joined(separator: " ")
                    Button(agent.buttonTitle) {
                        store.open(folder, using: agent)
                    }
                    .accessibilityLabel("Run \(agent.title) in \(folder.lastPathComponent)")
                    .help("Run \(invocation) in \(folder.path)")
                }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .fixedSize()
            if let agent = info.lastAgent {
                Button { requestSession(SessionRequest(folder: folder, agent: agent, action: .latest)) } label: {
                    Label("Resume", systemImage: "play.fill").font(.caption)
                }.help("Resume latest · \(store.command(agent, in: folder))")
            }
            Button { store.update(folder) { $0.starred.toggle() } } label: {
                Image(systemName: info.starred ? "star.fill" : "star")
                    .foregroundStyle(info.starred ? Color.orange : .secondary)
                    .frame(width: 22, height: 28)
            }.buttonStyle(.plain).accessibilityLabel(info.starred ? "Unstar project" : "Star project")
            Menu {
                Picker("Highlight color", selection: Binding(get: { info.highlight }, set: { color in
                    store.update(folder) { $0.highlight = color }
                })) {
                    Text("No Highlight").tag(ProjectHighlight?.none)
                    ForEach(ProjectHighlight.allCases, id: \.self) { highlight in
                        Label {
                            Text(store.colorName(highlight))
                        } icon: {
                            Image(systemName: "circle.fill").symbolRenderingMode(.palette).foregroundStyle(highlight.color)
                        }.tag(Optional(highlight))
                    }
                }.pickerStyle(.inline)
            } label: {
                Image(systemName: info.highlight == nil ? "tag" : "tag.fill")
                    .font(.system(size: 15))
                    .foregroundStyle(info.highlight?.color ?? .secondary)
                    .accessibilityLabel("Highlight color for \(folder.lastPathComponent)")
            }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            .accessibilityLabel("Highlight color for \(folder.lastPathComponent)")
            .accessibilityValue(info.highlight.map(store.colorName) ?? "No Highlight")
            .help("Highlight color for \(folder.lastPathComponent) · \(info.highlight.map(store.colorName) ?? "No Highlight")")
            Menu {
                ForEach(info.pins) { pin in
                    Button("Resume \(pin.title) · \(pin.command)") {
                        requestSession(SessionRequest(folder: folder, agent: pin.agent, action: .saved(pin.sessionID), pin: pin))
                    }
                }
                if !info.pins.isEmpty { Divider() }
                ForEach(Agent.allCases) { agent in
                    Menu(agent.title) {
                        Button("New session") { requestSession(SessionRequest(folder: folder, agent: agent, action: .new)) }
                        Button("Resume latest") { requestSession(SessionRequest(folder: folder, agent: agent, action: .latest)) }
                        if agent != .opencode {
                            Button("Choose session…") { requestSession(SessionRequest(folder: folder, agent: agent, action: .choose)) }
                        }
                        let profiles = store.profiles[agent] ?? []
                        if !profiles.isEmpty {
                            Divider()
                            Picker("Command", selection: Binding(get: { store.command(agent, in: folder) }, set: { item in
                                store.update(folder) { $0.commands[agent.rawValue] = item }
                            })) {
                                ForEach([agent.rawValue] + profiles, id: \.self) { Text($0).tag($0) }
                            }.pickerStyle(.menu)
                        }
                    }
                }
                Divider()
                Button("Pin a session…", action: addPin)
                if !info.pins.isEmpty {
                    Menu("Remove pin") {
                        ForEach(info.pins) { pin in
                            Button(pin.title) { store.update(folder) { $0.pins.removeAll { $0.id == pin.id } } }
                        }
                    }
                }
            } label: { Image(systemName: "ellipsis.circle").font(.system(size: 17)) }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            .accessibilityLabel("Session actions for \(folder.lastPathComponent)").help("Sessions and CLI profiles")
        }
        .padding(.horizontal, 8).padding(.bottom, count > 0 ? 4 : 0).frame(height: count > 0 ? 56 : 43)
        .background(hovering ? accent.opacity(0.06) : .clear, in: RoundedRectangle(cornerRadius: 7))
        .background(info.highlight?.color.opacity(0.16) ?? (selected ? accent.opacity(0.14) : .clear), in: RoundedRectangle(cornerRadius: 7))
        .overlay {
            if selected && info.highlight != nil {
                RoundedRectangle(cornerRadius: 7).strokeBorder(accent, lineWidth: 1.5).allowsHitTesting(false)
            }
        }
        .onHover { hovering = $0 }
    }
}

private struct PinEditor: View {
    @ObservedObject var store: Projects
    let folder: URL
    @Environment(\.dismiss) var dismiss
    @State private var agent = Agent.codex
    @State private var name = ""
    @State private var session = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Pin a session").font(.title2.bold())
            Text(folder.lastPathComponent).foregroundStyle(.secondary)
            Picker("CLI", selection: $agent) {
                ForEach(Agent.allCases.filter { $0 != .opencode }) { Text($0.title).tag($0) }
            }.pickerStyle(.segmented)
            Text("Command · \(store.command(agent, in: folder))").font(.caption).foregroundStyle(.secondary)
            TextField("Name, e.g. Login fix", text: $name)
            TextField("Session ID (UUID)", text: $session)
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save pin") {
                    let pin = SessionPin(title: name.trimmingCharacters(in: .whitespacesAndNewlines), agent: agent,
                                         command: store.command(agent, in: folder), sessionID: session.trimmingCharacters(in: .whitespacesAndNewlines))
                    store.update(folder) { $0.pins.append(pin) }
                    dismiss()
                }.keyboardShortcut(.defaultAction)
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || UUID(uuidString: session.trimmingCharacters(in: .whitespacesAndNewlines)) == nil)
            }
        }.textFieldStyle(.roundedBorder).padding(22).frame(width: 370)
    }
}
