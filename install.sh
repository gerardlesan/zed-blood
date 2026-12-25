#!/usr/bin/env bash
set -euo pipefail

# Zed Blood Linux installer.
# Idempotent: safe to re-run to update the installed Zed extension and CLI.
# Uses the native Blood CLI (`zed-blood`) when `blood` is installed, and falls
# back to Python 3 + tree-sitter so installation works on clean machines too.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ACTION="install"
ZED_DIR=""
GRAMMAR_WASM=""
MODE="dev"
INSTALL_CLI=1

usage() {
  cat <<'EOF'
Usage: ./install.sh [OPTIONS]

Options:
  --uninstall           Remove the Blood extension from Zed
  --status              Show installation status in Zed
  --verify              Verify extension manifest and language files
  --zed-dir DIR         Override Zed extensions directory (default: ~/.local/share/zed/extensions)
  --grammar-wasm FILE   Use a prebuilt blood.wasm instead of compiling tree-sitter-blood
  --dev                 Register as a dev extension in index.json (default; prevents registry overwrites)
  --standard            Register as a standard extension in index.json
  --no-cli              Skip installing the zed-blood binary into ~/.local/bin
  -h, --help            Show this help message
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --uninstall) ACTION="uninstall"; shift ;;
    --status) ACTION="status"; shift ;;
    --verify) ACTION="verify"; shift ;;
    --zed-dir) ZED_DIR="${2:?--zed-dir requires a path}"; shift 2 ;;
    --grammar-wasm) GRAMMAR_WASM="${2:?--grammar-wasm requires a file}"; shift 2 ;;
    --dev) MODE="dev"; shift ;;
    --standard) MODE="standard"; shift ;;
    --no-cli) INSTALL_CLI=0; shift ;;
    -h|--help) usage; exit 0 ;;
    *) echo "install.sh: unknown option '$1'" >&2; usage >&2; exit 2 ;;
  esac
done

run_with_blood_cli() {
  local bin_path="$HOME/.local/bin/zed-blood"
  if [[ "$INSTALL_CLI" -eq 1 ]]; then
    mkdir -p "$HOME/.local/bin"
  else
    bin_path="${XDG_CACHE_HOME:-$HOME/.cache}/zed-blood/zed-blood"
    mkdir -p "$(dirname "$bin_path")"
  fi

  (cd "$SCRIPT_DIR" && blood build --release -o "$bin_path")

  local cmd=("$bin_path" "$ACTION")
  case "$ACTION" in
    install)
      cmd+=(--source "$SCRIPT_DIR" "--$MODE")
      [[ -n "$ZED_DIR" ]] && cmd+=(--zed-dir "$ZED_DIR")
      [[ -n "$GRAMMAR_WASM" ]] && cmd+=(--grammar-wasm "$GRAMMAR_WASM")
      ;;
    uninstall|status)
      [[ -n "$ZED_DIR" ]] && cmd+=(--zed-dir "$ZED_DIR")
      ;;
    verify)
      cmd+=(--source "$SCRIPT_DIR")
      ;;
  esac
  "${cmd[@]}"
}

run_with_python_fallback() {
  command -v python3 >/dev/null 2>&1 || {
    echo "install.sh: need either 'blood' or 'python3' on PATH" >&2
    exit 1
  }
  python3 - "$SCRIPT_DIR" "$ACTION" "$ZED_DIR" "$GRAMMAR_WASM" "$MODE" <<'PY'
import json, os, shutil, subprocess, sys, tomllib
from pathlib import Path

root = Path(sys.argv[1])
action = sys.argv[2]
zed_override = sys.argv[3]
wasm_override = sys.argv[4]
mode = sys.argv[5]

BITS = {
    "highlights.scm": 1, "brackets.scm": 2, "outline.scm": 4, "indents.scm": 8,
    "injections.scm": 16, "overrides.scm": 32, "redactions.scm": 64,
    "runnables.scm": 128, "debugger.scm": 256, "textobjects.scm": 512,
}

def resolve_zed_dir() -> Path:
    if zed_override:
        return Path(zed_override)
    xdg = os.environ.get("XDG_DATA_HOME")
    if xdg:
        return Path(xdg) / "zed" / "extensions"
    return Path.home() / ".local" / "share" / "zed" / "extensions"

manifest = tomllib.loads((root / "extension.toml").read_text(encoding="utf-8"))
lang_src = root / "languages" / "blood"
lang_files = sorted(p.name for p in lang_src.iterdir() if p.is_file())
query_bits = 0
for f in lang_files:
    query_bits |= BITS.get(f, 0)

if action == "verify":
    assert manifest["id"] == "blood" and manifest["schema_version"] == 1
    assert "highlights.scm" in lang_files and "config.toml" in lang_files
    print(f"ok: verified extension at {root} (query_files={query_bits})")
    sys.exit(0)

zed_dir = resolve_zed_dir()
install_root = zed_dir / "installed" / manifest["id"]
index_path = zed_dir / "index.json"

if action == "status":
    idx = json.loads(index_path.read_text(encoding="utf-8")) if index_path.exists() else {}
    ext = idx.get("extensions", {}).get("blood")
    wasm_ok = (install_root / "grammars" / "blood.wasm").is_file()
    if ext:
        print(f"installed: Blood {ext['manifest']['version']} ({'dev' if ext.get('dev') else 'standard'})")
        print(f"  dir:         {install_root}")
        print(f"  grammar:     {'blood.wasm present' if wasm_ok else 'missing'}")
        print(f"  query_files: {idx.get('languages', {}).get('Blood', {}).get('query_files', 0)}")
        sys.exit(0)
    print(f"not installed in {zed_dir}")
    sys.exit(1)

if action == "uninstall":
    if install_root.exists():
        shutil.rmtree(install_root)
    if index_path.exists():
        idx = json.loads(index_path.read_text(encoding="utf-8"))
        idx.setdefault("extensions", {}).pop("blood", None)
        idx.setdefault("languages", {}).pop("Blood", None)
        index_path.write_text(json.dumps(idx, indent=2) + "\n", encoding="utf-8")
    print(f"removed Blood extension from {zed_dir}")
    sys.exit(0)

# install
grammar = manifest["grammars"]["blood"]
if wasm_override:
    wasm_path = Path(wasm_override)
else:
    cache = Path(os.environ.get("XDG_CACHE_HOME") or (Path.home() / ".cache")) / "zed-blood" / f"grammar-{grammar['rev']}"
    wasm_path = cache / "blood.wasm"
    if not wasm_path.is_file():
        cache.mkdir(parents=True, exist_ok=True)
        repo_dir = cache / "src"
        if not repo_dir.exists():
            subprocess.run(["git", "clone", "--depth", "1", grammar["repository"], str(repo_dir)], check=True)
        subprocess.run(["git", "-C", str(repo_dir), "fetch", "--depth", "1", "origin", grammar["rev"]], check=True)
        subprocess.run(["git", "-C", str(repo_dir), "checkout", "--force", grammar["rev"]], check=True)
        subprocess.run(["tree-sitter", "build", "--wasm", "-o", str(wasm_path)], cwd=repo_dir, check=True)

(install_root / "languages" / "blood").mkdir(parents=True, exist_ok=True)
(install_root / "grammars").mkdir(parents=True, exist_ok=True)
shutil.copy2(root / "extension.toml", install_root / "extension.toml")
for f in lang_files:
    shutil.copy2(lang_src / f, install_root / "languages" / "blood" / f)
shutil.copy2(wasm_path, install_root / "grammars" / "blood.wasm")

idx = json.loads(index_path.read_text(encoding="utf-8")) if index_path.exists() else {}
idx.setdefault("extensions", {})["blood"] = {
    "manifest": {
        "id": manifest["id"],
        "name": manifest["name"],
        "version": manifest["version"],
        "schema_version": manifest["schema_version"],
        "description": manifest["description"],
        "repository": manifest["repository"],
        "authors": manifest["authors"],
        "lib": {"kind": None, "version": None},
        "themes": [],
        "icon_themes": [],
        "languages": ["languages/blood"],
        "grammars": {"blood": {"repository": grammar["repository"], "rev": grammar["rev"], "path": None}},
        "language_servers": {},
        "context_servers": {},
        "slash_commands": {},
        "snippets": None,
        "capabilities": [],
    },
    "dev": mode == "dev",
}
idx.setdefault("themes", {})
idx.setdefault("icon_themes", {})
idx.setdefault("languages", {})["Blood"] = {
    "extension": "blood",
    "path": "languages/blood",
    "matcher": {"path_suffixes": ["blood"], "first_line_pattern": None, "modeline_aliases": []},
    "hidden": False,
    "grammar": "blood",
    "query_files": query_bits,
}
index_path.parent.mkdir(parents=True, exist_ok=True)
tmp = index_path.with_suffix(".json.tmp")
tmp.write_text(json.dumps(idx, indent=2) + "\n", encoding="utf-8")
os.replace(tmp, index_path)
print(f"installed Blood {manifest['version']} into {install_root} (query_files={query_bits})")
PY
}

if command -v blood >/dev/null 2>&1; then
  run_with_blood_cli
else
  run_with_python_fallback
fi
