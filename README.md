# Zed Blood

<p align="center">
  <img src="assets/zed-bloodicon-white.svg" alt="Zed Blood icon" width="96" height="96">
</p>

Syntax highlighting and editor support for the [Blood](https://blood-lang.org/) programming language in [Zed](https://zed.dev/), built on [`anomalyco/tree-sitter-blood`](https://github.com/anomalyco/tree-sitter-blood) and tuned to match the VS Code Blood extension.

![Blood syntax highlighting in Zed](assets/screenshot-zed.png)

## What you get

- **Full Blood v0.0.23+ syntax highlighting** (`languages/blood/highlights.scm`):
  - `//` line comments and `///` doc comments (no `/* */`)
  - Strings, raw strings (`r"..."`, `r#"..."#`), block strings (`"""..."""`), byte/C strings (`b"..."`, `c"..."`), ASCII char literals, escape sequences, `$$`, `$name`, and full expression highlighting inside `${...}` interpolations
  - Attributes (`@derive(Copy, Eq, Show)`, `@overflow(wrap)`) and hash pins (`@#deadbeef`) that preserve highlighting on inner trait/type arguments
  - Visibility, declaration, control-flow, and contextual structured-concurrency keywords (`scope`, `fork`, `all`, `race`, `race_ok`, `with_timeout`)
  - Types across declarations (`struct`, `enum`, `trait`, `type`, `service`, `layer`, `bundle`), `needs`/`fails` clauses, companion method owners (`fn Line.subtotal`), constructors, variants (`.Some`, `.Paid`), `ALL_CAPS` constants, scalars, `simd`/`buf`, and `r#` raw identifiers
  - `package.blood` and `workspace.blood` manifest highlighting
- **Editor essentials:** bracket matching & auto-closing (`config.toml`, `brackets.scm`), indentation (`indents.scm`), symbol outline (`outline.scm`), comment/string overrides (`overrides.scm`), Vim/Zed textobjects (`textobjects.scm`), and gutter run buttons for `test "..."` and `fn main()` (`runnables.scm`, `tasks.json`).
- **Native Blood installer CLI (`zed-blood`) + `install.sh`:** compiles `tree-sitter-blood` to WebAssembly, installs the extension into Zed without disturbing existing extensions, and verifies manifests/queries.

## Quick install

### Linux

Prerequisites: `git`, `tree-sitter` CLI (and optionally `blood` to build the native `zed-blood` CLI).

```sh
./install.sh
```

Restart Zed (or run **zed: reload extensions**), then open any `.blood` file.

Re-run `./install.sh` anytime to update. Useful flags:

```sh
./install.sh --status      # check installed version, blood.wasm, and query_files bitmask
./install.sh --verify      # verify extension.toml, config.toml, and language files
./install.sh --uninstall   # cleanly remove the Blood extension from Zed
```

### Windows (PowerShell, best-effort)

Works in Windows PowerShell 5.1 and PowerShell 7+. Uses `zed-blood.exe` when `blood` is installed and builds cleanly, otherwise falls back to pure PowerShell (requiring `git` + `tree-sitter`/`npx` to compile `blood.wasm`, or pass `-GrammarWasm`).

```powershell
.\install.ps1
.\install.ps1 -Status
.\install.ps1 -Verify
.\install.ps1 -Uninstall
```

### Or install as a Zed Dev Extension

The repository root is a standard Zed extension (`extension.toml` + `languages/blood/`):

1. Open Zed and run **zed: install dev extension** from the Command Palette.
2. Select this directory (`zed-blood/`).

## Verification & tests

```sh
blood check && blood test && blood lint
(cd fixtures && blood check && blood test && blood lint)
python3 -m unittest discover -s tests -v
```

## License

MIT — see [LICENSE](LICENSE).
