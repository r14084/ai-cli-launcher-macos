import AppKit
import Carbon

enum Terminal {
    static func quote(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    static func script(folder: URL, command: String, arguments: [String]) -> String {
        // The login shell loads the same PATH and profile wrappers as a normal Terminal.
        // The CLI starts before zsh displays a prompt, so report the new directory to Terminal here.
        let inner = """
        builtin cd -- "$1" || exit 1
        if [[ -t 1 ]]; then
          builtin printf '\\033]7;%s\\007' "$2"
        fi
        shift 2
        "$@"
        result=$?
        if (( result != 0 )); then
          print -u2 -- "Command exited with status $result. Press Return to close."
          read -r
        fi
        exit $result
        """
        let words = [inner, "ai-cli-launcher-macos", folder.path, folder.absoluteURL.absoluteString, command] + arguments
        return "#!/bin/zsh -f\n/bin/rm -f -- \"$0\"\nexec /bin/zsh -ilc " + words.map(quote).joined(separator: " ") + "\n"
    }

    @MainActor
    static func launch(in folder: URL, command: String, arguments: [String], target: TerminalDestination?,
                       completion: @escaping @MainActor (Result<TerminalTab?, Error>) -> Void) throws {
        if let target, TerminalProcess.running.map(TerminalProcess.init) != target.process { throw TabError.destinationClosed }
        guard let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Terminal") else {
            throw CocoaError(.fileNoSuchFile, userInfo: [NSLocalizedDescriptionKey: "Terminal.app could not be found."])
        }
        guard (try folder.resourceValues(forKeys: [.isDirectoryKey])).isDirectory == true else {
            throw CocoaError(.fileNoSuchFile)
        }
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("AI CLI Launcher \(UUID().uuidString).command")
        let bytes = Data(script(folder: folder, command: command, arguments: arguments).utf8)
        try bytes.write(to: file, options: .withoutOverwriting)
        do { try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: file.path) }
        catch { try? FileManager.default.removeItem(at: file); throw error }
        Task {
            do {
                let terminal: NSRunningApplication
                if let running = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.Terminal").first {
                    terminal = running
                } else {
                    terminal = try await NSWorkspace.shared.openApplication(at: app, configuration: .init())
                }
                do {
                    let tab = try await TerminalTabs.shared.open(file: file, in: TerminalProcess(terminal), target: target)
                    terminal.activate()
                    completion(.success(tab))
                } catch let error as NSError where error.code == Int(errAEEventNotHandled) {
                    if target != nil {
                        throw NSError(domain: NSOSStatusErrorDomain, code: Int(errAEEventNotHandled),
                                      userInfo: [NSLocalizedDescriptionKey: "This Terminal version does not support opening tabs in a chosen window. Select Automatic in Settings → Terminal Window."])
                    }
                    // Older Terminal versions only support opening a command file in a window.
                    _ = try await NSWorkspace.shared.open([file], withApplicationAt: app, configuration: .init())
                    completion(.success(nil))
                }
            } catch {
                try? FileManager.default.removeItem(at: file)
                completion(.failure(error))
            }
        }
    }
}
