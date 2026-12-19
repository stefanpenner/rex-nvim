import Foundation

/// A normalized local filesystem target with optional 1-based line and column coordinates.
public struct OpenTarget: Equatable {
    public let path: String
    public let line: Int?
    public let col: Int?

    public init(path: String, line: Int? = nil, col: Int? = nil) {
        self.path = path
        self.line = line
        self.col = col
    }
}

public enum TargetParser {
    /// Parses a `file://` URL into an `OpenTarget`, extracting line/column coordinates from
    /// URL fragments (`#L10`, `#L10-L20`, `#L10C5`, `#10:5`) or path suffixes (`:10`, `:10:5`, `:10-20`).
    public static func parse(
        url: URL,
        fileExists: (String) -> Bool = { FileManager.default.fileExists(atPath: $0) }
    ) -> OpenTarget? {
        guard url.isFileURL else { return nil }
        var path = url.path
        var line: Int? = nil
        var col: Int? = nil

        if let fragment = url.fragment, !fragment.isEmpty {
            let parsed = parseLineColFragment(fragment)
            line = parsed.line
            col = parsed.col
        }

        if !fileExists(path), let stripped = stripPathLineSuffix(path), fileExists(stripped.path) {
            path = stripped.path
            if line == nil { line = stripped.line }
            if col == nil { col = stripped.col }
        }

        return OpenTarget(path: path, line: line, col: col)
    }

    /// Parses a CLI argument (either a `file://` URL or a filesystem path, optionally with `:line[:col]`).
    public static func parse(
        argument: String,
        fileExists: (String) -> Bool = { FileManager.default.fileExists(atPath: $0) }
    ) -> OpenTarget? {
        if argument.hasPrefix("file://"), let url = URL(string: argument) {
            return parse(url: url, fileExists: fileExists)
        }
        let expanded = (argument as NSString).expandingTildeInPath
        return parse(url: URL(fileURLWithPath: expanded), fileExists: fileExists)
    }

    /// Parses `#L10`, `#L10-L20`, `#L10C5`, `#L10:5`, `#10`, `#10:5`, `#10-20`.
    public static func parseLineColFragment(_ fragment: String) -> (line: Int?, col: Int?) {
        let pattern = #"^[Ll]?(\d+)(?:[:Cc](\d+))?(?:-[Ll]?\d+(?:[:Cc]\d+)?)?$"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: fragment, range: NSRange(fragment.startIndex..., in: fragment)) else {
            return (nil, nil)
        }
        let line = Range(match.range(at: 1), in: fragment).flatMap { Int(fragment[$0]) }
        let col = Range(match.range(at: 2), in: fragment).flatMap { Int(fragment[$0]) }
        return (line, col)
    }

    /// Strips a trailing `:line`, `:line:col`, or `:line-end` suffix from a path.
    public static func stripPathLineSuffix(_ raw: String) -> (path: String, line: Int?, col: Int?)? {
        // Match `:line:col` (optionally followed by a range) first so greedy `.*` doesn't consume `:line`.
        let patterns = [
            #"^(.*):(\d+):(\d+)(?:-\d+(?::\d+)?)?$"#,
            #"^(.*):(\d+)(?:-\d+(?::\d+)?)?$"#,
        ]
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern),
                  let match = regex.firstMatch(in: raw, range: NSRange(raw.startIndex..., in: raw)),
                  let pathRange = Range(match.range(at: 1), in: raw) else {
                continue
            }
            let path = String(raw[pathRange])
            guard !path.isEmpty else { continue }
            let line = Range(match.range(at: 2), in: raw).flatMap { Int(raw[$0]) }
            let col: Int?
            if match.numberOfRanges > 3, let colRange = Range(match.range(at: 3), in: raw) {
                col = Int(raw[colRange])
            } else {
                col = nil
            }
            return (path, line, col)
        }
        return nil
    }

    /// Walks upward from the file's parent directory (or the directory itself) to locate the nearest
    /// `.git` root so Neovim's LSP, git signs, and file pickers start at the repository root.
    public static func resolveWorkingDirectory(
        for path: String,
        fileManager: FileManager = .default
    ) -> String {
        var isDir: ObjCBool = false
        let exists = fileManager.fileExists(atPath: path, isDirectory: &isDir)
        let startDir: URL
        if exists && isDir.boolValue {
            startDir = URL(fileURLWithPath: path, isDirectory: true)
        } else {
            startDir = URL(fileURLWithPath: path).deletingLastPathComponent()
        }

        var current = startDir.standardizedFileURL
        while true {
            let gitEntry = current.appendingPathComponent(".git").path
            if fileManager.fileExists(atPath: gitEntry) {
                return current.path
            }
            let parent = current.deletingLastPathComponent()
            if parent.path == current.path || parent.path.isEmpty {
                break
            }
            current = parent
        }

        return startDir.standardizedFileURL.path
    }
}
