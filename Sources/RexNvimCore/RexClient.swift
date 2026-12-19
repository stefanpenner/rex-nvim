import AppKit
import CoreGraphics
import Foundation

public struct ProcessResult {
    public let status: Int32
    public let stdout: String
    public let stderr: String
}

private struct LastFocusedSession: Decodable {
    let sessionID: String?
}

private struct SessionItem: Decodable {
    let session_id: String
    let label: String?
}

private struct SessionListResponse: Decodable {
    let sessions: [SessionItem]?
}

private struct SessionViewWindow: Decodable {
    let window_id: String
    let focused_block_id: String?
}

private struct SessionViewResponse: Decodable {
    let active_window_id: String?
    let windows: [SessionViewWindow]?
}

public enum RexClient {
    public static func findNvimBinary(
        config: RexNvimConfig = .default,
        fileManager: FileManager = .default
    ) -> String {
        if let configured = config.editor, !configured.isEmpty {
            return (configured as NSString).expandingTildeInPath
        }
        let home = fileManager.homeDirectoryForCurrentUser.path
        let candidates = [
            "\(home)/.local/bin/nvim",
            "/opt/homebrew/bin/nvim",
            "/usr/local/bin/nvim",
            "/usr/bin/nvim",
        ]
        for path in candidates where fileManager.isExecutableFile(atPath: path) {
            return path
        }
        return "nvim"
    }

    public static func findRexBinary(
        config: RexNvimConfig = .default,
        fileManager: FileManager = .default
    ) -> String? {
        if let configured = config.rexBinary, !configured.isEmpty {
            let expanded = (configured as NSString).expandingTildeInPath
            if fileManager.isExecutableFile(atPath: expanded) {
                return expanded
            }
        }
        let home = fileManager.homeDirectoryForCurrentUser.path
        let candidates = [
            "\(home)/Library/Application Support/com.superlogical.rex/RexServer/Versions/Current/Rex Server.app/Contents/MacOS/rex",
            "/Applications/Rex.app/Contents/MacOS/rex",
            "/opt/homebrew/bin/rex",
            "/usr/local/bin/rex",
            "\(home)/.local/bin/rex",
        ]
        for path in candidates where fileManager.isExecutableFile(atPath: path) {
            return path
        }
        return nil
    }

    /// Opens the given targets inside the active Rex session using the configured presentation mode.
    @discardableResult
    public static func open(
        targets: [OpenTarget],
        config: RexNvimConfig = .load(),
        logger: (String) -> Void = defaultLog
    ) -> Bool {
        guard !targets.isEmpty else { return false }
        guard let rexBin = findRexBinary(config: config) else {
            logger("ERROR: could not locate the rex CLI binary")
            return false
        }
        guard let sessionID = resolveActiveSessionID(rexBin: rexBin) else {
            logger("ERROR: could not locate or create a Rex session")
            return false
        }

        let editor = findNvimBinary(config: config)
        let cwd = TargetParser.resolveWorkingDirectory(for: targets[0].path)
        let invocation = CommandBuilder.buildEditorInvocation(
            targets: targets,
            editorBinary: editor,
            config: config
        )

        var opened = false
        switch config.mode {
        case .float:
            let payload = CommandBuilder.buildFloatingLayerPayload(invocation: invocation, cwd: cwd, config: config)
            let res = runAPI(rexBin: rexBin, sessionID: sessionID, method: "session.new_layer", payload: payload)
            if res.status == 0 {
                opened = true
            } else {
                logger("session.new_layer failed (status \(res.status)): \(res.stderr.trimmingCharacters(in: .whitespacesAndNewlines)); falling back to session.new_window")
            }

        case .split:
            if let focusedBlockID = resolveFocusedBlockID(rexBin: rexBin, sessionID: sessionID) {
                let payload = CommandBuilder.buildNewSplitPayload(
                    targetBlockID: focusedBlockID,
                    invocation: invocation,
                    cwd: cwd,
                    config: config
                )
                let res = runAPI(rexBin: rexBin, sessionID: sessionID, method: "session.new_split", payload: payload)
                if res.status == 0 {
                    opened = true
                } else {
                    logger("session.new_split failed (status \(res.status)): \(res.stderr.trimmingCharacters(in: .whitespacesAndNewlines)); falling back to session.new_window")
                }
            }

        case .tab:
            break
        }

        if !opened {
            let winPayload = CommandBuilder.buildNewWindowPayload(invocation: invocation, cwd: cwd, config: config)
            let winRes = runAPI(rexBin: rexBin, sessionID: sessionID, method: "session.new_window", payload: winPayload)
            if winRes.status != 0 {
                logger("ERROR: session.new_window failed (status \(winRes.status)): \(winRes.stderr.trimmingCharacters(in: .whitespacesAndNewlines))")
                return false
            }
        }

        activateRex()
        return true
    }

    public static func resolveActiveSessionID(rexBin: String) -> String? {
        let ls = runProcess(executable: rexBin, arguments: ["ls", "--json"])
        let sessions: [SessionItem]
        if ls.status == 0,
           let data = ls.stdout.data(using: .utf8),
           let decoded = try? JSONDecoder().decode(SessionListResponse.self, from: data),
           let list = decoded.sessions {
            sessions = list
        } else {
            sessions = []
        }

        // 1. Rex's own last-focused session recorded in UserDefaults.
        if let raw = UserDefaults(suiteName: "com.superlogical.rex")?.data(forKey: "Workspace.lastFocusedSession"),
           let last = try? JSONDecoder().decode(LastFocusedSession.self, from: raw),
           let sid = last.sessionID,
           sessions.contains(where: { $0.session_id == sid }) {
            return sid
        }

        // 2. Match frontmost Rex window title suffix ("... - <session label>").
        if let title = frontmostRexWindowTitle() {
            for session in sessions {
                if let label = session.label, !label.isEmpty,
                   title.hasSuffix(" - \(label)") || title == label {
                    return session.session_id
                }
            }
        }

        // 3. First active session on the server.
        if let first = sessions.first {
            return first.session_id
        }

        // 4. Create a fresh session when none exist.
        let created = runProcess(executable: rexBin, arguments: ["new", "--json"])
        if created.status == 0,
           let data = created.stdout.data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let sid = obj["session_id"] as? String {
            return sid
        }

        return nil
    }

    private static func resolveFocusedBlockID(rexBin: String, sessionID: String) -> String? {
        let res = runProcess(executable: rexBin, arguments: ["session", "inspect", sessionID, "--json"])
        guard res.status == 0,
              let data = res.stdout.data(using: .utf8),
              let view = try? JSONDecoder().decode(SessionViewResponse.self, from: data),
              let activeWindowID = view.active_window_id,
              let window = view.windows?.first(where: { $0.window_id == activeWindowID }) else {
            return nil
        }
        return window.focused_block_id
    }

    private static func frontmostRexWindowTitle() -> String? {
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let list = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else {
            return nil
        }
        for window in list {
            guard let owner = window[kCGWindowOwnerName as String] as? String, owner == "Rex",
                  let layer = window[kCGWindowLayer as String] as? Int, layer == 0,
                  let name = window[kCGWindowName as String] as? String, !name.isEmpty else {
                continue
            }
            return name
        }
        return nil
    }

    private static func activateRex() {
        if let app = NSRunningApplication.runningApplications(withBundleIdentifier: "com.superlogical.rex").first {
            app.activate(options: [])
        } else if let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.superlogical.rex") {
            let config = NSWorkspace.OpenConfiguration()
            config.activates = true
            NSWorkspace.shared.openApplication(at: appURL, configuration: config, completionHandler: nil)
        }
    }

    private static func runAPI(
        rexBin: String,
        sessionID: String,
        method: String,
        payload: [String: Any]
    ) -> ProcessResult {
        let data = try? JSONSerialization.data(withJSONObject: payload, options: [])
        return runProcess(
            executable: rexBin,
            arguments: ["api", "call", "-s", sessionID, method, "-"],
            stdinData: data
        )
    }

    public static func runProcess(
        executable: String,
        arguments: [String],
        stdinData: Data? = nil
    ) -> ProcessResult {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: executable)
        proc.arguments = arguments

        let outPipe = Pipe()
        let errPipe = Pipe()
        proc.standardOutput = outPipe
        proc.standardError = errPipe

        if let stdinData = stdinData {
            let inPipe = Pipe()
            proc.standardInput = inPipe
            inPipe.fileHandleForWriting.write(stdinData)
            try? inPipe.fileHandleForWriting.close()
        }

        do {
            try proc.run()
        } catch {
            return ProcessResult(status: -1, stdout: "", stderr: error.localizedDescription)
        }

        let outData = outPipe.fileHandleForReading.readDataToEndOfFile()
        let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
        proc.waitUntilExit()

        return ProcessResult(
            status: proc.terminationStatus,
            stdout: String(data: outData, encoding: .utf8) ?? "",
            stderr: String(data: errData, encoding: .utf8) ?? ""
        )
    }

    public static func defaultLog(_ message: String) {
        let logURL = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Logs/RexNvim.log")
        let timestamp = ISO8601DateFormatter().string(from: Date())
        let line = "[\(timestamp)] \(message)\n"
        guard let data = line.data(using: .utf8) else { return }

        if FileManager.default.fileExists(atPath: logURL.path),
           let handle = try? FileHandle(forWritingTo: logURL) {
            handle.seekToEndOfFile()
            handle.write(data)
            try? handle.close()
        } else {
            try? data.write(to: logURL)
        }
    }
}
