<p align="center">
  <a href="assets/logo-dark.svg#gh-dark-mode-only"><img src="assets/logo-dark.svg#gh-dark-mode-only" alt="rex-nvim" width="760" /></a>
  <a href="assets/logo-light.svg#gh-light-mode-only"><img src="assets/logo-light.svg#gh-light-mode-only" alt="rex-nvim" width="760" /></a>
</p>

<h1 align="center">rex-nvim</h1>

<p align="center">
  Instant macOS file-link handler for <a href="https://www.superlogical.com/rex">Rex</a> — opens clicked source, config, and Markdown files directly in <strong>Neovim</strong> inside a floating Rex overlay instead of launching Xcode.
</p>

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/flow-dark.svg" />
    <source media="(prefers-color-scheme: light)" srcset="docs/flow-light.svg" />
    <img src="docs/flow-light.svg" width="1060" alt="How rex-nvim intercepts clicked file links from Rex via macOS LaunchServices and opens Neovim inside a floating Rex overlay" />
  </picture>
</p>

---

## What it does

**rex-nvim** ships a tiny, zero-dependency native Swift macOS helper app (**`RexNvim.app`**) and UTI registration tool (**`rex-nvim-register`**) so clicking any `file://` hyperlink in Rex (from Claude Code, Codex, compiler diagnostics, or Finder) opens the file in Neovim right inside your active Rex session:

- **Zero Dock flicker, zero Xcode wait** — `RexNvim.app` runs as a native `LSUIElement` agent (`~10 ms` launch), hands off to your local Rex server over its Unix socket, and exits cleanly half a second later.
- **Floating overlay by default** — opens Neovim in a centered `[0.06, 0.06, 0.88, 0.88]` Rex floating layer with `exit.on_completion = true` so `:q` dismisses the overlay and drops you straight back where you were. Also supports **split** and **tab** modes via config.
- **Repo-root aware** — walks upward from the clicked file to the nearest `.git` root (or falls back to the file's directory) so Neovim's LSP, git signs, and fuzzy finders immediately see the full project.
- **Active-session routing** — reads Rex's `Workspace.lastFocusedSession` (with window-title and active-session fallbacks), and activates or launches Rex when files are opened from Finder or another app.
- **Reversible by design** — `rex-nvim-register` backs up every previous macOS file association to `~/.config/rex-nvim/previous-handlers.json` before changing anything, so `rex-nvim-register restore` reverts cleanly in one command.

## Why

When you `Cmd+Click` a `file://` link inside Rex on macOS, Rex delegates the URL directly to `NSWorkspace.shared.open`. On a typical developer Mac, LaunchServices hands those files to heavy or mismatched apps:

| File types | Stock macOS default | With `rex-nvim` |
|---|---|---|
| `.md`, `.c`, `.h`, `.cpp`, `.py`, `.json`, `.yaml`, `.swift`, `.sh` | **Xcode.app** (~3–8 s cold launch, steals focus) | **Neovim in Rex** (instant floating overlay) |
| `.ts`, `.mts` | **Video player** (`public.mpeg-2-transport-stream`) | **Neovim in Rex** |
| `.js`, `.mjs`, `.css` | **Chrome / Safari** | **Neovim in Rex** |
| `.rs`, `.go`, `.lua`, `.zig`, `.toml`, `.env`, `.bazel` | **External GUI IDE** or **no handler** | **Neovim in Rex** |
| `.html`, `.pdf`, `.png`, `.csv`, archives | Unchanged (browser / Preview / Numbers) | **Untouched** (never claims `public.data` or `public.html`) |

## How It Works

```text
STOCK MACOS (slow: external GUI app per file type)
─────────────────────────────────────────────────────────────────────────────
Cmd+Click file:///repo/src/main.rs
  └─▶ Rex ─▶ NSWorkspace.open ─▶ LaunchServices ─▶ Xcode.app (3–8 s, leaves Rex)


REX-NVIM (fast: stays inside your active Rex session)
─────────────────────────────────────────────────────────────────────────────
Cmd+Click file:///repo/src/main.rs
  └─▶ Rex ─▶ NSWorkspace.open ─▶ RexNvim.app (LSUIElement · ~10 ms)
                                   ├─ 1. Parse path + optional :line[:col] / #Lline
                                   ├─ 2. Walk upward to nearest .git root for cwd
                                   ├─ 3. Resolve active Rex session
                                   │     ├─ Workspace.lastFocusedSession (UserDefaults)
                                   │     ├─ Frontmost Rex window title ("... - <label>")
                                   │     └─ First live session (or `rex new`)
                                   └─ 4. `rex api call -s <id> session.new_layer -`
                                         └─▶ Floating Neovim overlay (:q closes layer)
```

## Install

Requires macOS 13+ (Swift toolchain / Xcode Command Line Tools), [Rex](https://www.superlogical.com/rex), and [Neovim](https://neovim.io):

```bash
git clone https://github.com/stefanpenner/rex-nvim.git
cd rex-nvim
make install
```

`make install` will:
1. Compile `RexNvim` and `rex-nvim-register` in release mode (`swift build -c release`).
2. Assemble and ad-hoc sign `~/Applications/RexNvim.app`.
3. Register the bundle with macOS LaunchServices (`lsregister -f`) and symlink `rex-nvim-register` into `~/.local/bin` (if it exists).
4. Back up your current macOS file handlers to `~/.config/rex-nvim/previous-handlers.json` and point common code, config, Markdown, and text UTIs to `RexNvim.app`.

Prefer to only reclaim file types currently owned by Xcode? Build and install the app, then pass `--only-xcode`:

```bash
make build
cp -R dist/RexNvim.app ~/Applications/RexNvim.app
~/Applications/RexNvim.app/Contents/MacOS/rex-nvim-register apply --only-xcode
```

## Quick Start

```bash
# Inspect current default handlers for common code/text extensions
rex-nvim-register status

# Add any extra file extension(s) later
rex-nvim-register add wgsl glsl metal

# Open a file (with optional :line or :line:col) directly from a script or shell
~/Applications/RexNvim.app/Contents/MacOS/RexNvim src/main.rs:42:5

# Revert all modified file associations back to their exact previous apps
rex-nvim-register restore

# Full uninstall (restores previous handlers and removes ~/Applications/RexNvim.app)
make uninstall
```

## Configuration

Optional configuration lives at `~/.config/rex-nvim/config.json` (or `$XDG_CONFIG_HOME/rex-nvim/config.json`). Every field is optional and falls back to sensible defaults:

```json
{
  "mode": "float",
  "split_direction": "right",
  "bounds": [0.06, 0.06, 0.88, 0.88],
  "editor": "/opt/homebrew/bin/nvim",
  "extra_args": [],
  "rex_binary": null,
  "center_line": true,
  "close_on_exit": true
}
```

| Field | Default | Description |
|---|---|---|
| `mode` | `"float"` | Where to open Neovim in Rex: `"float"` (`session.new_layer`), `"split"` (`session.new_split`), or `"tab"` (`session.new_window`). |
| `split_direction` | `"right"` | Split placement when `mode` is `"split"`: `"right"`, `"left"`, `"below"`, or `"above"`. |
| `bounds` | `[0.06, 0.06, 0.88, 0.88]` | Floating overlay `[x, y, width, height]` as window fractions (`0..1`). Out-of-range values fall back safely to defaults. |
| `editor` | auto-detected `nvim` | Explicit editor binary path (auto-searches `~/.local/bin/nvim`, `/opt/homebrew/bin/nvim`, `/usr/local/bin/nvim`, `/usr/bin/nvim`). |
| `extra_args` | `[]` | Extra arguments passed to the editor before `-- <paths>`. |
| `rex_binary` | auto-detected `rex` | Explicit path to the `rex` CLI binary (auto-discovers Rex Server's bundled CLI and Homebrew/local paths). |
| `center_line` | `true` | Appends `+normal! zz` when jumping to a line number so the target line is centered. |
| `close_on_exit` | `true` | Passes `exit.on_completion` so quitting Neovim (`:q`) automatically dismisses the overlay/pane. |

Lightweight environment overrides are also supported: `REX_NVIM_MODE`, `REX_NVIM_EDITOR`, and `REX_NVIM_REX_BIN`.

## How Each Case Is Handled

| Case | Behavior |
|---|---|
| **Click a file in Rex** | Opens Neovim in a floating overlay in your active Rex session with `cwd` set to the nearest `.git` root. |
| **Click a file from Finder / another app** | Opens Neovim in Rex and activates (or launches) `Rex.app` so the overlay immediately has keyboard focus. |
| **Multiple files at once** | Passes all paths after `--` into a single Neovim instance (`first.rs (+2)` label). |
| **Filenames starting with `-`** | Always separated with `--` so filenames can never be parsed as editor flags. |
| **Line / column targets** | Supports `#L42`, `#L42-L60`, `#L42C5`, `:42`, `:42:5`, and `:42-60`. *(Note: macOS LaunchServices strips `#fragment` from `file://` URLs before delivery to document apps; line jumps apply whenever `:line` or direct invocation is used.)* |
| **Empty session (no windows yet)** | `session.new_layer` / `session.new_split` automatically fall back to `session.new_window`. |
| **Diagnostics** | Errors (such as missing `rex` binary or failed RPC) are appended to `~/Library/Logs/RexNvim.log`. |

## Architecture & Development

Core logic lives in a pure, testable Swift library ([Sources/RexNvimCore](Sources/RexNvimCore)) with thin platform wrappers for the macOS app delegate ([Sources/RexNvim/main.swift](Sources/RexNvim/main.swift)) and LaunchServices CLI ([Sources/RexNvimRegister/main.swift](Sources/RexNvimRegister/main.swift)):

```bash
make test          # Run XCTest unit suite (URL/fragment parsing, git root, config, payloads)
make build         # Release build + ad-hoc sign dist/RexNvim.app
make install       # Install ~/Applications/RexNvim.app and register file handlers
make status        # Verify active macOS UTI handlers
make restore       # Restore pre-install macOS handlers from backup
```

## License

MIT — see [LICENSE](LICENSE).
