import AppKit
import Foundation
import RexNvimCore
import UniformTypeIdentifiers

private let defaultAppURL = FileManager.default.homeDirectoryForCurrentUser
    .appendingPathComponent("Applications/RexNvim.app")

private let backupURL = RexNvimConfig.configDirectory()
    .appendingPathComponent("previous-handlers.json")

/// Abstract and well-known UTIs for source code, plain text, configs, and logs.
/// Intentionally excludes `public.data`, `public.item`, `public.html`, and spreadsheet formats.
private let explicitUTIs: [String] = [
    "public.plain-text",
    "public.source-code",
    "public.script",
    "public.shell-script",
    "public.bash-script",
    "public.zsh-script",
    "public.csh-script",
    "public.ksh-script",
    "public.python-script",
    "public.ruby-script",
    "public.perl-script",
    "public.php-script",
    "public.c-source",
    "public.c-header",
    "public.c-plus-plus-source",
    "public.c-plus-plus-header",
    "public.objective-c-source",
    "public.objective-c-plus-plus-source",
    "public.assembly-source",
    "public.swift-source",
    "public.json",
    "public.yaml",
    "public.toml",
    "public.xml",
    "public.css",
    "public.patch-file",
    "public.protobuf-source",
    "net.daringfireball.markdown",
    "com.netscape.javascript-source",
    "com.microsoft.typescript",
    "com.microsoft.ini",
    "com.sun.java-source",
    "com.apple.property-list",
    "com.apple.log",
    "org.iso.sql",
]

/// Developer extensions resolved via `UTType(filenameExtension:)` so dynamic UTIs (`dyn.*`)
/// and `.ts` / `.mts` / `.rs` / `.lua` / `.go` / `.zig` are all covered cleanly.
private let developerExtensions: [String] = [
    "txt", "text", "md", "markdown", "mdx", "rst", "org", "log",
    "c", "h", "cc", "cpp", "cxx", "hpp", "hh", "m", "mm", "s", "S", "asm",
    "swift", "rs", "go", "zig", "py", "pyi", "rb", "lua", "pl", "pm", "php",
    "java", "kt", "kts", "scala", "clj", "cljs", "ex", "erl", "hs", "ml",
    "js", "mjs", "cjs", "jsx", "ts", "mts", "cts", "tsx",
    "json", "jsonc", "jsonl", "yaml", "yml", "toml", "ini", "cfg", "conf",
    "env", "properties", "plist", "xml",
    "sh", "bash", "zsh", "fish", "csh", "ksh", "awk", "sed",
    "css", "scss", "sass", "less", "sql", "graphql", "gql", "proto",
    "tf", "hcl", "nix", "vim", "diff", "patch", "tex", "bib",
    "svelte", "vue", "astro",
    "dockerfile", "makefile", "cmake", "bazel", "bzl", "star", "lock",
]

private let statusSampleExtensions: [String] = [
    "md", "c", "h", "cpp", "py", "rs", "lua", "go", "zig",
    "ts", "tsx", "js", "json", "yaml", "toml", "sh", "txt", "swift", "log",
]

private func allTargetUTTypes() -> [UTType] {
    var seen = Set<String>()
    var result: [UTType] = []

    for id in explicitUTIs {
        if !seen.contains(id), let ut = UTType(id) {
            seen.insert(id)
            result.append(ut)
        }
    }
    for ext in developerExtensions {
        if let ut = UTType(filenameExtension: ext), !seen.contains(ut.identifier) {
            seen.insert(ut.identifier)
            result.append(ut)
        }
    }
    return result
}

private enum RegistrationError: LocalizedError {
    case timedOut(String)

    var errorDescription: String? {
        switch self {
        case .timedOut(let uti):
            return "Timed out waiting for macOS LaunchServices on \(uti) (check for a pending macOS dialog, then re-run)."
        }
    }
}

private func setDefaultApplication(app: URL, for contentType: UTType) -> Error? {
    let sem = DispatchSemaphore(value: 0)
    var outErr: Error? = nil
    NSWorkspace.shared.setDefaultApplication(at: app, toOpen: contentType) { err in
        outErr = err
        sem.signal()
    }
    if sem.wait(timeout: .now() + 15.0) == .timedOut {
        return RegistrationError.timedOut(contentType.identifier)
    }
    return outErr
}

private func saveBackupIfNeeded(types: [UTType], appURL: URL) {
    let fm = FileManager.default
    var existingBackup: [String: String] = [:]
    if let data = try? Data(contentsOf: backupURL),
       let decoded = try? JSONDecoder().decode([String: String].self, from: data) {
        existingBackup = decoded
    }

    var added = 0
    for ut in types {
        if existingBackup[ut.identifier] != nil { continue }
        if let current = NSWorkspace.shared.urlForApplication(toOpen: ut),
           current.standardizedFileURL != appURL.standardizedFileURL {
            existingBackup[ut.identifier] = current.path
            added += 1
        }
    }

    if added > 0 || !fm.fileExists(atPath: backupURL.path) {
        try? fm.createDirectory(at: backupURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? enc.encode(existingBackup) {
            try? data.write(to: backupURL)
            if added > 0 {
                print("Backed up \(added) previous handler(s) to \(backupURL.path)")
            }
        }
    }
}

private func printUsage() {
    let text = """
    Usage: rex-nvim-register <command> [options]

    Commands:
      apply [--only-xcode] [--app PATH]   Register RexNvim.app as default handler for code/text UTIs
      add <ext...> [--app PATH]           Register RexNvim.app for additional file extension(s)
      status                              Show current default handlers for common code/text extensions
      restore                             Restore previous macOS handlers from backup
      help                                Show this message

    Backup file: \(backupURL.path)
    """
    print(text)
}

private func parseAppFlag(from args: [String]) -> (appURL: URL, remaining: [String]) {
    var appURL = defaultAppURL
    var remaining: [String] = []
    var i = 0
    while i < args.count {
        if args[i] == "--app", i + 1 < args.count {
            appURL = URL(fileURLWithPath: (args[i + 1] as NSString).expandingTildeInPath)
            i += 2
        } else {
            remaining.append(args[i])
            i += 1
        }
    }
    return (appURL, remaining)
}

let rawArgs = Array(CommandLine.arguments.dropFirst())
let command = rawArgs.first ?? "apply"
let subArgs = Array(rawArgs.dropFirst())

switch command {
case "help", "-h", "--help":
    printUsage()

case "status", "--status":
    for ext in statusSampleExtensions {
        if let ut = UTType(filenameExtension: ext) {
            let cur = NSWorkspace.shared.urlForApplication(toOpen: ut)?.lastPathComponent ?? "(none)"
            let extCol = ext.padding(toLength: 8, withPad: " ", startingAt: 0)
            let utiCol = ut.identifier.padding(toLength: 42, withPad: " ", startingAt: 0)
            print("\(extCol) \(utiCol) -> \(cur)")
        }
    }

case "restore", "--restore":
    guard let data = try? Data(contentsOf: backupURL),
          let map = try? JSONDecoder().decode([String: String].self, from: data) else {
        fputs("No backup found at \(backupURL.path)\n", stderr)
        exit(1)
    }
    var restored = 0
    var skipped = 0
    var failed = 0
    for (uti, path) in map.sorted(by: { $0.key < $1.key }) {
        guard let ut = UTType(uti) else {
            skipped += 1
            continue
        }
        guard FileManager.default.fileExists(atPath: path) else {
            skipped += 1
            continue
        }
        if let err = setDefaultApplication(app: URL(fileURLWithPath: path), for: ut) {
            fputs("FAIL \(uti) -> \(path): \(err.localizedDescription)\n", stderr)
            failed += 1
        } else {
            restored += 1
        }
    }
    print("Restored \(restored) handler(s) (\(skipped) skipped, \(failed) failed).")

case "add":
    let (appURL, exts) = parseAppFlag(from: subArgs)
    guard !exts.isEmpty else {
        fputs("Usage: rex-nvim-register add <ext...> [--app PATH]\n", stderr)
        exit(2)
    }
    guard FileManager.default.fileExists(atPath: appURL.path) else {
        fputs("RexNvim.app not found at \(appURL.path). Run `make install` first.\n", stderr)
        exit(1)
    }

    var types: [UTType] = []
    for rawExt in exts {
        let ext = rawExt.hasPrefix(".") ? String(rawExt.dropFirst()) : rawExt
        if let ut = UTType(filenameExtension: ext) {
            types.append(ut)
        } else {
            fputs("WARN: could not resolve UTType for extension .\(ext)\n", stderr)
        }
    }
    saveBackupIfNeeded(types: types, appURL: appURL)
    var ok = 0
    var failed = 0
    for ut in types {
        if let err = setDefaultApplication(app: appURL, for: ut) {
            fputs("FAIL \(ut.identifier): \(err.localizedDescription)\n", stderr)
            failed += 1
        } else {
            print("Registered \(ut.identifier) -> \(appURL.lastPathComponent)")
            ok += 1
        }
    }
    print("Registered \(ok) UTI(s) (\(failed) failed).")

case "apply", "--apply":
    let (appURL, flags) = parseAppFlag(from: subArgs)
    let onlyXcode = flags.contains("--only-xcode")

    guard FileManager.default.fileExists(atPath: appURL.path) else {
        fputs("RexNvim.app not found at \(appURL.path). Run `make install` first.\n", stderr)
        exit(1)
    }

    var types = allTargetUTTypes()
    if onlyXcode {
        types = types.filter { ut in
            guard let cur = NSWorkspace.shared.urlForApplication(toOpen: ut) else { return false }
            return cur.lastPathComponent.lowercased().contains("xcode")
        }
    }

    saveBackupIfNeeded(types: types, appURL: appURL)

    var ok = 0
    var failed = 0
    for ut in types {
        if let err = setDefaultApplication(app: appURL, for: ut) {
            fputs("FAIL \(ut.identifier): \(err.localizedDescription)\n", stderr)
            failed += 1
            if case RegistrationError.timedOut = err {
                fputs("Stopping early so LaunchServices dialogs do not pile up.\n", stderr)
                exit(1)
            }
        } else {
            ok += 1
        }
    }
    print("Registered \(appURL.lastPathComponent) for \(ok) UTI(s) (\(failed) failed).")

default:
    fputs("Unknown command: \(command)\n\n", stderr)
    printUsage()
    exit(2)
}
