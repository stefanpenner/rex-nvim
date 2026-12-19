import Foundation

public struct EditorInvocation: Equatable {
    public let command: [String]
    public let label: String

    public init(command: [String], label: String) {
        self.command = command
        self.label = label
    }
}

public enum CommandBuilder {
    /// Builds the `nvim` argv and human-readable Rex pane/tab label for one or more targets.
    public static func buildEditorInvocation(
        targets: [OpenTarget],
        editorBinary: String,
        config: RexNvimConfig = .default
    ) -> EditorInvocation {
        precondition(!targets.isEmpty, "targets must not be empty")

        var cmd = [editorBinary]
        cmd.append(contentsOf: config.extraArgs)

        if targets.count == 1 {
            let target = targets[0]
            let filename = URL(fileURLWithPath: target.path).lastPathComponent
            if let line = target.line, line > 0 {
                if let col = target.col, col > 0 {
                    cmd.append("+call cursor(\(line),\(col))")
                } else {
                    cmd.append("+\(line)")
                }
                if config.centerLine {
                    cmd.append("+normal! zz")
                }
                cmd.append("--")
                cmd.append(target.path)
                return EditorInvocation(command: cmd, label: "\(filename):\(line)")
            } else {
                cmd.append("--")
                cmd.append(target.path)
                return EditorInvocation(command: cmd, label: filename)
            }
        } else {
            cmd.append("--")
            cmd.append(contentsOf: targets.map(\.path))
            let first = URL(fileURLWithPath: targets[0].path).lastPathComponent
            return EditorInvocation(command: cmd, label: "\(first) (+\(targets.count - 1))")
        }
    }

    /// Builds the `com.superlogical.terminal.shell` block layout node used by Rex's session APIs.
    public static func buildBlockLayout(
        invocation: EditorInvocation,
        cwd: String,
        closeOnExit: Bool = true
    ) -> [String: Any] {
        [
            "block": [
                "flavor": "com.superlogical.terminal.shell",
                "label": invocation.label,
                "options": [
                    "command": invocation.command,
                    "cwd": cwd,
                    "exit": ["on_completion": closeOnExit],
                ] as [String: Any],
            ] as [String: Any],
        ]
    }

    /// Builds the JSON payload for `session.new_layer`.
    public static func buildFloatingLayerPayload(
        invocation: EditorInvocation,
        cwd: String,
        config: RexNvimConfig = .default
    ) -> [String: Any] {
        [
            "bounds": config.validatedBounds,
            "focus": true,
            "layout": buildBlockLayout(invocation: invocation, cwd: cwd, closeOnExit: config.closeOnExit),
        ]
    }

    /// Builds the JSON payload for `session.new_window`.
    public static func buildNewWindowPayload(
        invocation: EditorInvocation,
        cwd: String,
        config: RexNvimConfig = .default
    ) -> [String: Any] {
        [
            "label": invocation.label,
            "focus": true,
            "layout": buildBlockLayout(invocation: invocation, cwd: cwd, closeOnExit: config.closeOnExit),
        ]
    }

    /// Builds the JSON payload for `session.new_split`.
    public static func buildNewSplitPayload(
        targetBlockID: String,
        invocation: EditorInvocation,
        cwd: String,
        config: RexNvimConfig = .default
    ) -> [String: Any] {
        let direction: String
        let side: String
        switch config.splitDirection {
        case .right:
            direction = "horizontal"
            side = "after"
        case .left:
            direction = "horizontal"
            side = "before"
        case .below:
            direction = "vertical"
            side = "after"
        case .above:
            direction = "vertical"
            side = "before"
        }

        return [
            "target_block_id": targetBlockID,
            "direction": direction,
            "side": side,
            "focus": true,
            "layout": buildBlockLayout(invocation: invocation, cwd: cwd, closeOnExit: config.closeOnExit),
        ]
    }
}
