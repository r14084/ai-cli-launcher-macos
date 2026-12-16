import AppKit
import Carbon

struct TerminalProcess: Codable, Equatable, Sendable {
    let pid: pid_t
    let started: Date?

    init(_ app: NSRunningApplication) {
        pid = app.processIdentifier
        started = app.launchDate
    }

    static var running: NSRunningApplication? {
        NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.Terminal").first
    }
}

struct TerminalTab: Codable, Sendable {
    let process: TerminalProcess
    let windowID: Int32
    let tty: String
}

struct OpenProjectTab: Codable, Identifiable, Sendable {
    var id = UUID()
    var path: String
    let agent: Agent
    let tab: TerminalTab
    var process: TerminalProcess { tab.process }

    var label: String { "\(agent.buttonTitle) · \((tab.tty as NSString).lastPathComponent)" }
}

struct TerminalDestination: Codable, Identifiable, Sendable {
    var id = UUID()
    let process: TerminalProcess
    let title: String
    // On recent Terminal versions each tab in a native window group also has a window ID.
    var windowIDs: [Int32]
}

enum TabError: LocalizedError {
    case closed, noWindow, destinationClosed, invalidReply
    var errorDescription: String? {
        switch self {
        case .closed: "This Terminal tab has closed."
        case .noWindow: "Bring the Terminal window you want to the front, then choose Use Front Terminal Window again."
        case .destinationClosed: "The selected Terminal window has closed. Choose another window or select Automatic in Settings → Terminal Window."
        case .invalidReply: "Terminal could not identify the requested tab or window."
        }
    }
}

actor TerminalTabs {
    static let shared = TerminalTabs()
    private typealias Descriptor = NSAppleEventDescriptor
    private var process: TerminalProcess?
    private var anchors = [Int32]()
    private let tabClass: OSType = 0x74746162 // ttab
    private let ttyProperty: OSType = 0x74747479 // ttty

    private func object(_ kind: OSType, _ form: Int, _ value: Descriptor, in container: Descriptor = .null()) -> Descriptor {
        let record = Descriptor.record()
        record.setDescriptor(Descriptor(typeCode: kind), forKeyword: UInt32(keyAEDesiredClass))
        record.setDescriptor(Descriptor(enumCode: UInt32(form)), forKeyword: UInt32(keyAEKeyForm))
        record.setDescriptor(value, forKeyword: UInt32(keyAEKeyData))
        record.setDescriptor(container, forKeyword: UInt32(keyAEContainer))
        return record.coerce(toDescriptorType: typeObjectSpecifier)!
    }

    private func window(_ id: Int32) -> Descriptor {
        object(cWindow, formUniqueID, Descriptor(int32: id))
    }

    private func property(_ code: OSType, of parent: Descriptor) -> Descriptor {
        object(typeProperty, formPropertyID, Descriptor(typeCode: code), in: parent)
    }

    @discardableResult
    private func send(_ command: AEEventID, _ direct: Descriptor? = nil, to pid: pid_t, suite: AEEventClass = kAECoreSuite,
                      parameters: [AEKeyword: Descriptor] = [:], timeout: TimeInterval = 5) throws -> Descriptor? {
        let event = Descriptor(eventClass: suite, eventID: command, targetDescriptor: Descriptor(processIdentifier: pid),
                               returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
        if let direct { event.setParam(direct, forKeyword: keyDirectObject) }
        for (key, value) in parameters { event.setParam(value, forKeyword: key) }
        let reply = try event.sendEvent(options: [.waitForReply, .canInteract], timeout: timeout)
        let code = reply.paramDescriptor(forKeyword: keyErrorNumber)?.int32Value ?? 0
        if code != 0 {
            let reason = reply.paramDescriptor(forKeyword: keyErrorString)?.stringValue
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(code), userInfo: reason.map { [NSLocalizedDescriptionKey: $0] })
        }
        return reply.paramDescriptor(forKeyword: keyDirectObject)
    }

    func frontWindow(in process: TerminalProcess) throws -> TerminalDestination {
        let front = object(cWindow, formAbsolutePosition, Descriptor(int32: 1))
        do {
            guard let id = try send(kAEGetData, property(pID, of: front), to: process.pid)?.int32Value, id > 0 else {
                throw TabError.noWindow
            }
            let title = try send(kAEGetData, property(pName, of: window(id)), to: process.pid)?.stringValue
            return TerminalDestination(process: process, title: title ?? "Window \(id)", windowIDs: [id])
        } catch let error as NSError where error.code == Int(errAENoSuchObject) || error.code == Int(errAEIllegalIndex) {
            throw TabError.noWindow
        }
    }

    func open(file: URL, in instance: TerminalProcess, target: TerminalDestination?) throws -> TerminalTab? {
        if process != instance {
            process = instance
            anchors.removeAll()
        }
        if let target, target.process != instance { throw TabError.destinationClosed }
        // Prefer the explicitly chosen window, then surviving tabs opened into its group.
        var candidates = target?.windowIDs ?? Array(anchors.reversed())
        let command = Descriptor(string: "exec " + Terminal.quote(file.path))
        while true {
            let id = candidates.first
            if target != nil && id == nil { throw TabError.destinationClosed }
            do {
                let reply = try send(0x64737462, command, to: instance.pid, suite: 0x74726d78,
                                     parameters: id.map { [0x746e7462: window($0)] } ?? [:], timeout: 120)
                // The launch already succeeded. Failure to read tracking metadata must never replay it.
                guard let reply, let parent = reply.forKeyword(UInt32(keyAEContainer)),
                      let windowID = try? send(kAEGetData, property(pID, of: parent), to: instance.pid)?.int32Value else { return nil }
                anchors.removeAll { $0 == windowID }
                anchors.append(windowID)
                guard let tty = try? send(kAEGetData, property(ttyProperty, of: reply), to: instance.pid)?.stringValue else { return nil }
                return TerminalTab(process: instance, windowID: windowID, tty: tty)
            } catch let error as NSError where id != nil && [Int(errAENoSuchObject), Int(errAEIllegalIndex)].contains(error.code) {
                candidates.removeFirst()
                anchors.removeAll { $0 == id }
            }
        }
    }

    private func tabDevices(in windowID: Int32, pid: pid_t) throws -> [String] {
        let all = Descriptor(descriptorType: typeAbsoluteOrdinal, data: Descriptor(enumCode: OSType(kAEAll)).data)!
        let tabs = object(tabClass, formAbsolutePosition, all, in: window(windowID))
        guard let reply = try send(kAEGetData, property(ttyProperty, of: tabs), to: pid),
              reply.descriptorType == typeAEList else { throw TabError.invalidReply }
        return try (0..<reply.numberOfItems).map { index in
            guard let tty = reply.atIndex(index + 1)?.stringValue else { throw TabError.invalidReply }
            return tty
        }
    }

    func closedIDs(_ entries: [OpenProjectTab], running: TerminalProcess?) -> Set<UUID> {
        var closed = Set(entries.filter { $0.process != running }.map(\.id))
        guard let running else { return closed }
        let groups = Dictionary(grouping: entries.filter { $0.process == running }, by: { $0.tab.windowID })
        for (id, tabs) in groups {
            do {
                let devices = try tabDevices(in: id, pid: running.pid)
                closed.formUnion(tabs.filter { !devices.contains($0.tab.tty) }.map(\.id))
            } catch let error as NSError where [Int(errAENoSuchObject), Int(errAEIllegalIndex)].contains(error.code) {
                closed.formUnion(tabs.map(\.id))
                if process == running { anchors.removeAll { $0 == id } }
            } catch {
                // Keep references across intermittent timeouts or an Automation permission change.
                break
            }
        }
        return closed
    }

    func focus(_ entry: OpenProjectTab, running: TerminalProcess) throws {
        guard running == entry.process else { throw TabError.closed }
        let parent = window(entry.tab.windowID)
        do {
            let devices = try tabDevices(in: entry.tab.windowID, pid: running.pid)
            guard let index = devices.firstIndex(of: entry.tab.tty) else { throw TabError.closed }
            let tab = object(tabClass, formAbsolutePosition, Descriptor(int32: Int32(index + 1)), in: parent)
            func set(_ key: OSType, of object: Descriptor, to value: Bool) throws {
                try send(kAESetData, property(key, of: object), to: running.pid,
                         parameters: [keyAEData: Descriptor(boolean: value)])
            }
            // Activating after selecting a different window can restore Terminal's previous key window.
            try send(kAEActivate, to: running.pid, suite: kAEMiscStandards)
            try set(0x706d6e64, of: parent, to: false) // miniaturized
            try set(0x7462736c, of: tab, to: true)     // selected
            try set(pIsFrontProcess, of: parent, to: true)
        } catch let error as NSError where error.code == Int(errAENoSuchObject) || error.code == Int(errAEIllegalIndex) {
            throw TabError.closed
        }
    }

    static func message(_ error: Error) -> String {
        if (error as NSError).code == Int(errAEEventNotPermitted) {
            return "Allow AI CLI Launcher to control Terminal in System Settings → Privacy & Security → Automation, then try again."
        }
        return error.localizedDescription
    }
}
