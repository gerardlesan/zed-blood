# Changelog

All notable changes to Zed Blood are documented here.

## Unreleased

### Added
- Zed language extension for Blood (`.blood`), covering syntax highlighting matching the VS Code Blood extension, bracket matching, `//` and `///` comment toggling, auto-indentation, symbol outline, textobjects, and runnable gutter tasks for `blood test` and `blood run`.
- Native `zed-blood` CLI (written in Blood), `install.sh` (Linux), and best-effort `install.ps1` (Windows PowerShell 5.1/7+) to compile `tree-sitter-blood` to WebAssembly and install, inspect, verify, or uninstall the extension in Zed.
- Comprehensive Blood v0.0.23 syntax showcase fixture and automated query, highlight-parity, property/fuzz, and architecture test suites.
