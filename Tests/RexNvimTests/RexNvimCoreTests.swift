import Foundation
import XCTest
@testable import RexNvimCore

final class RexNvimCoreTests: XCTestCase {
    func testParseLineColFragments() {
        XCTAssertEqual(TargetParser.parseLineColFragment("L42").line, 42)
        XCTAssertNil(TargetParser.parseLineColFragment("L42").col)

        let range = TargetParser.parseLineColFragment("L205-L221")
        XCTAssertEqual(range.line, 205)
        XCTAssertNil(range.col)

        let lc = TargetParser.parseLineColFragment("L10C7")
        XCTAssertEqual(lc.line, 10)
        XCTAssertEqual(lc.col, 7)

        let colon = TargetParser.parseLineColFragment("18:3")
        XCTAssertEqual(colon.line, 18)
        XCTAssertEqual(colon.col, 3)

        let invalid = TargetParser.parseLineColFragment("section-header")
        XCTAssertNil(invalid.line)
        XCTAssertNil(invalid.col)
    }

    func testStripPathLineSuffix() {
        let simple = TargetParser.stripPathLineSuffix("/tmp/foo.rs:42")
        XCTAssertEqual(simple?.path, "/tmp/foo.rs")
        XCTAssertEqual(simple?.line, 42)
        XCTAssertNil(simple?.col)

        let withCol = TargetParser.stripPathLineSuffix("/tmp/foo.rs:42:9")
        XCTAssertEqual(withCol?.path, "/tmp/foo.rs")
        XCTAssertEqual(withCol?.line, 42)
        XCTAssertEqual(withCol?.col, 9)

        let withRange = TargetParser.stripPathLineSuffix("/tmp/lift.rs:205-221")
        XCTAssertEqual(withRange?.path, "/tmp/lift.rs")
        XCTAssertEqual(withRange?.line, 205)
        XCTAssertNil(withRange?.col)

        XCTAssertNil(TargetParser.stripPathLineSuffix("/tmp/foo.rs"))
        XCTAssertNil(TargetParser.stripPathLineSuffix(":42"))
    }

    func testParseURLWithFragmentAndPathSuffix() {
        let url = URL(string: "file:///repo/src/main.rs#L12-L20")!
        let parsed = TargetParser.parse(url: url, fileExists: { $0 == "/repo/src/main.rs" })
        XCTAssertEqual(parsed, OpenTarget(path: "/repo/src/main.rs", line: 12, col: nil))

        let suffixURL = URL(fileURLWithPath: "/repo/src/main.rs:88:4")
        let suffixParsed = TargetParser.parse(url: suffixURL, fileExists: { $0 == "/repo/src/main.rs" })
        XCTAssertEqual(suffixParsed, OpenTarget(path: "/repo/src/main.rs", line: 88, col: 4))

        // Literal file whose name actually ends with :88 is not stripped.
        let literalParsed = TargetParser.parse(url: suffixURL, fileExists: { $0 == "/repo/src/main.rs:88:4" })
        XCTAssertEqual(literalParsed, OpenTarget(path: "/repo/src/main.rs:88:4", line: nil, col: nil))

        // Non-file URLs are rejected.
        let http = URL(string: "https://example.com/foo.rs")!
        XCTAssertNil(TargetParser.parse(url: http))
    }

    func testResolveWorkingDirectoryFindsNearestGitRoot() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("rex-nvim-test-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: root) }

        let nested = root.appendingPathComponent("crates/app/src", isDirectory: true)
        try fm.createDirectory(at: nested, withIntermediateDirectories: true)
        try fm.createDirectory(at: root.appendingPathComponent(".git"), withIntermediateDirectories: true)
        let file = nested.appendingPathComponent("lib.rs")
        try Data().write(to: file)

        let cwd = TargetParser.resolveWorkingDirectory(for: file.path)
        XCTAssertEqual(cwd, root.standardizedFileURL.path)
    }

    func testResolveWorkingDirectoryFallsBackWithoutGit() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("rex-nvim-nogit-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: root) }

        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        let file = root.appendingPathComponent("notes.md")
        try Data().write(to: file)

        let cwd = TargetParser.resolveWorkingDirectory(for: file.path)
        XCTAssertEqual(cwd, root.standardizedFileURL.path)
    }

    func testBuildEditorInvocationSingleFileAndLineJump() {
        let plain = CommandBuilder.buildEditorInvocation(
            targets: [OpenTarget(path: "/repo/README.md")],
            editorBinary: "/opt/homebrew/bin/nvim"
        )
        XCTAssertEqual(plain.command, ["/opt/homebrew/bin/nvim", "--", "/repo/README.md"])
        XCTAssertEqual(plain.label, "README.md")

        let withLine = CommandBuilder.buildEditorInvocation(
            targets: [OpenTarget(path: "/repo/src/main.rs", line: 42)],
            editorBinary: "nvim"
        )
        XCTAssertEqual(withLine.command, ["nvim", "+42", "+normal! zz", "--", "/repo/src/main.rs"])
        XCTAssertEqual(withLine.label, "main.rs:42")

        let withCol = CommandBuilder.buildEditorInvocation(
            targets: [OpenTarget(path: "/repo/-weird.txt", line: 7, col: 3)],
            editorBinary: "nvim",
            config: RexNvimConfig(extraArgs: ["-R"], centerLine: false)
        )
        XCTAssertEqual(withCol.command, ["nvim", "-R", "+call cursor(7,3)", "--", "/repo/-weird.txt"])
        XCTAssertEqual(withCol.label, "-weird.txt:7")
    }

    func testBuildEditorInvocationMultipleFiles() {
        let multi = CommandBuilder.buildEditorInvocation(
            targets: [
                OpenTarget(path: "/repo/a.rs"),
                OpenTarget(path: "/repo/b.rs"),
                OpenTarget(path: "/repo/c.rs"),
            ],
            editorBinary: "nvim"
        )
        XCTAssertEqual(multi.command, ["nvim", "--", "/repo/a.rs", "/repo/b.rs", "/repo/c.rs"])
        XCTAssertEqual(multi.label, "a.rs (+2)")
    }

    func testConfigDefaultsValidationAndDecoding() throws {
        let json = """
        {
          "mode": "split",
          "split_direction": "below",
          "bounds": [0.5, 0.5, 0.9, 0.9],
          "extra_args": ["-u", "NONE"],
          "center_line": false,
          "close_on_exit": false
        }
        """
        let decoded = try JSONDecoder().decode(RexNvimConfig.self, from: Data(json.utf8))
        XCTAssertEqual(decoded.mode, .split)
        XCTAssertEqual(decoded.splitDirection, .below)
        // Out-of-bounds [0.5 + 0.9 > 1.0] safely falls back to defaults.
        XCTAssertEqual(decoded.validatedBounds, [0.06, 0.06, 0.88, 0.88])
        XCTAssertEqual(decoded.extraArgs, ["-u", "NONE"])
        XCTAssertFalse(decoded.centerLine)
        XCTAssertFalse(decoded.closeOnExit)
    }

    func testBuildPayloads() {
        let inv = EditorInvocation(command: ["nvim", "--", "/repo/a.rs"], label: "a.rs")

        let floatPayload = CommandBuilder.buildFloatingLayerPayload(invocation: inv, cwd: "/repo")
        XCTAssertEqual(floatPayload["bounds"] as? [Double], [0.06, 0.06, 0.88, 0.88])
        XCTAssertEqual(floatPayload["focus"] as? Bool, true)

        let splitPayload = CommandBuilder.buildNewSplitPayload(
            targetBlockID: "block:123",
            invocation: inv,
            cwd: "/repo",
            config: RexNvimConfig(mode: .split, splitDirection: .left)
        )
        XCTAssertEqual(splitPayload["target_block_id"] as? String, "block:123")
        XCTAssertEqual(splitPayload["direction"] as? String, "horizontal")
        XCTAssertEqual(splitPayload["side"] as? String, "before")
    }
}
