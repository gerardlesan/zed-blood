# Zed Blood — Agent Contract

Zed editor extension and native Blood installer delivering Blood (`.blood`) syntax highlighting, brackets, indentation, outline, textobjects, and runnable tasks (Linux installer + cross-platform Zed extension files).

## Commands

```sh
# Blood CLI & fixtures (zero errors, zero lint findings required)
blood check && blood test && blood lint
(cd fixtures && blood check && blood test && blood lint)

# Tree-sitter query compilation, VS Code highlight parity, fuzz & architecture gates
python3 -m unittest discover -s tests -v

# Release binary & local Zed installation (idempotent)
blood build --release -o ~/.local/bin/zed-blood
./install.sh                  # installs extension + blood.wasm into ~/.local/share/zed/extensions
./install.sh --status         # checks installed state and query_files bitmask
./install.sh --uninstall      # removes Blood extension cleanly
```

`tests/test_architecture.py` enforces layer order, purity, line budgets, suppression bans, and version/rev sync automatically. Flag rule conflicts rather than suppressing them.

## Architecture DAG (`src/`)

Strict downward dependencies (`meta` → `model` → `core` → `platform` → `adapters` → `cli`):

- `src/meta.blood` (rank 0) — single-source version (`VERSION = "0.1"`, `SEMVER = "0.1.0"`), grammar repo/rev, and Zed `query_files` bit constants.
- `src/model.blood` (rank 1) — normalized domain structs/enums (`QueryMask`, `ExtensionManifest`, `InstallMode`, `InstallStatus`, `VerifyReport`, `CliCommand`, `ZedBloodError`).
- `src/core.blood` (rank 2) — pure logic (zero `std.sys.*` / `std.os.*`): TOML manifest/config checks, `query_files` bitmask, `index.json` patch/inspect/remove, CLI arg parsing, unit + seeded PRNG property tests.
- `src/platform.blood` (rank 3) — OS-specific Zed extensions and cache directory resolution (only file calling `std.os.target()`).
- `src/adapters.blood` (rank 4) — `std.sys.Fs` and `std.sys.Process` IO adapters (`tree-sitter build --wasm`, atomic install/uninstall) + `MemFs` integration tests.
- `src/cli.blood` (rank 5) — thin `zed_blood.cli.main` composition root.

## Extension & Release Essentials

- Root layout (`extension.toml` + `languages/blood/`) is a valid Zed extension for **zed: install dev extension**.
- Version lives in `src/meta.blood` (`0.1` / `0.1.0`), synced with `extension.toml` and `package.blood` (enforced by `tests/test_architecture.py`).
- Deliverable installers: `install.sh` (Linux, builds `zed-blood` when `blood` is installed, falls back to Python 3 + `tree-sitter`) and `install.ps1` (best-effort Windows PowerShell 5.1/7+, builds `zed-blood.exe` when `blood` is installed, falls back to pure PowerShell).
- Runtime paths: Linux `~/.local/share/zed/extensions/installed/blood/`, `~/.local/share/zed/extensions/index.json`, `~/.cache/zed-blood/`, `~/.local/bin/zed-blood`; Windows `%LOCALAPPDATA%\Zed\extensions\installed\blood\`, `%LOCALAPPDATA%\Zed\extensions\index.json`, `%LOCALAPPDATA%\zed-blood\`.
- Separate GitHub mirror: `https://github.com/gerardlesan/zed-blood` (1:1 commit mirror with monorepo `zed-blood/`).

## External Quirks & Invariants

- **Zed `highlights.scm` precedence:** Zed applies later patterns over earlier patterns (last match wins); put general captures (`@variable`, `@string`) first and specific overrides (`@type`, `@function.method`, `@constructor`, `@embedded`) last.
- **Zed `index.json` `query_files` bitmask:** `highlights=1`, `brackets=2`, `outline=4`, `indents=8`, `injections=16`, `overrides=32`, `redactions=64`, `runnables=128`, `debugger=256`, `textobjects=512` (current set = `687`).
- **Dev flag:** registering `"dev": true` in `index.json` prevents Zed's extension registry sync from removing or overwriting the local `blood` extension on startup.
- **Grammar quirks (`anomalyco/tree-sitter-blood`):** `char` is a single regex token (no anonymous `'` node, so `brackets.scm` must omit `'`), dotted item names (`fn Line.total`, `layer Greeter.Plain`) emit multiple `name:` identifier children (match `(fn_item [(identifier) (raw_identifier)])` without `name:` in `highlights.scm`), and Blood forbids `/* */` comments.
- **WASM build:** `tree-sitter build --wasm` compiles `src/parser.c` + `src/scanner.c` via cached `wasi-sdk` into a clean `env`-import `.wasm` module accepted by Zed's Wasmtime grammar loader.
