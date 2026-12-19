import Foundation

/// Presentation mode inside Rex when opening a file.
public enum OpenMode: String, Codable, Equatable {
    case float
    case split
    case tab
}

/// Direction used when `mode == .split`.
public enum SplitDirection: String, Codable, Equatable {
    case right
    case left
    case below
    case above
}

/// User configuration loaded from `~/.config/rex-nvim/config.json` (or `$XDG_CONFIG_HOME/rex-nvim/config.json`).
public struct RexNvimConfig: Codable, Equatable {
    public var mode: OpenMode
    public var splitDirection: SplitDirection
    /// Floating layer rectangle as `[x, y, width, height]` fractions of the window.
    public var bounds: [Double]
    /// Optional explicit path to `nvim` (or another terminal editor).
    public var editor: String?
    /// Extra arguments placed before `-- <paths>`.
    public var extraArgs: [String]
    /// Optional explicit path to the `rex` CLI binary.
    public var rexBinary: String?
    /// Center the cursor line with `+normal! zz` when jumping to a line number.
    public var centerLine: Bool
    /// Automatically close the Rex pane/layer when the editor exits (`:q`).
    public var closeOnExit: Bool

    public static let `default` = RexNvimConfig(
        mode: .float,
        splitDirection: .right,
        bounds: [0.06, 0.06, 0.88, 0.88],
        editor: nil,
        extraArgs: [],
        rexBinary: nil,
        centerLine: true,
        closeOnExit: true
    )

    public init(
        mode: OpenMode = .float,
        splitDirection: SplitDirection = .right,
        bounds: [Double] = [0.06, 0.06, 0.88, 0.88],
        editor: String? = nil,
        extraArgs: [String] = [],
        rexBinary: String? = nil,
        centerLine: Bool = true,
        closeOnExit: Bool = true
    ) {
        self.mode = mode
        self.splitDirection = splitDirection
        self.bounds = bounds
        self.editor = editor
        self.extraArgs = extraArgs
        self.rexBinary = rexBinary
        self.centerLine = centerLine
        self.closeOnExit = closeOnExit
    }

    enum CodingKeys: String, CodingKey {
        case mode
        case splitDirection = "split_direction"
        case bounds
        case editor
        case extraArgs = "extra_args"
        case rexBinary = "rex_binary"
        case centerLine = "center_line"
        case closeOnExit = "close_on_exit"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let def = RexNvimConfig.default
        self.mode = try c.decodeIfPresent(OpenMode.self, forKey: .mode) ?? def.mode
        self.splitDirection = try c.decodeIfPresent(SplitDirection.self, forKey: .splitDirection) ?? def.splitDirection
        self.bounds = try c.decodeIfPresent([Double].self, forKey: .bounds) ?? def.bounds
        self.editor = try c.decodeIfPresent(String.self, forKey: .editor)
        self.extraArgs = try c.decodeIfPresent([String].self, forKey: .extraArgs) ?? def.extraArgs
        self.rexBinary = try c.decodeIfPresent(String.self, forKey: .rexBinary)
        self.centerLine = try c.decodeIfPresent(Bool.self, forKey: .centerLine) ?? def.centerLine
        self.closeOnExit = try c.decodeIfPresent(Bool.self, forKey: .closeOnExit) ?? def.closeOnExit
    }

    /// Validated bounds guaranteed to fit within `[0, 1] x [0, 1]` with positive width & height.
    public var validatedBounds: [Double] {
        guard bounds.count == 4,
              bounds[0] >= 0, bounds[1] >= 0,
              bounds[2] > 0, bounds[3] > 0,
              bounds[0] + bounds[2] <= 1.0001,
              bounds[1] + bounds[3] <= 1.0001 else {
            return RexNvimConfig.default.bounds
        }
        return bounds
    }

    /// Returns `~/.config/rex-nvim` (or `$XDG_CONFIG_HOME/rex-nvim`).
    public static func configDirectory(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> URL {
        if let xdg = environment["XDG_CONFIG_HOME"], !xdg.isEmpty {
            return URL(fileURLWithPath: xdg, isDirectory: true).appendingPathComponent("rex-nvim", isDirectory: true)
        }
        return homeDirectory
            .appendingPathComponent(".config", isDirectory: true)
            .appendingPathComponent("rex-nvim", isDirectory: true)
    }

    public static func load(
        from url: URL? = nil,
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> RexNvimConfig {
        let configURL = url ?? configDirectory(environment: environment).appendingPathComponent("config.json")
        var config: RexNvimConfig
        if let data = try? Data(contentsOf: configURL),
           let decoded = try? JSONDecoder().decode(RexNvimConfig.self, from: data) {
            config = decoded
        } else {
            config = .default
        }

        // Allow lightweight environment overrides for testing or scripting.
        if let rawMode = environment["REX_NVIM_MODE"], let parsed = OpenMode(rawValue: rawMode) {
            config.mode = parsed
        }
        if let rawEditor = environment["REX_NVIM_EDITOR"], !rawEditor.isEmpty {
            config.editor = rawEditor
        }
        if let rawRex = environment["REX_NVIM_REX_BIN"], !rawRex.isEmpty {
            config.rexBinary = rawRex
        }
        return config
    }
}
