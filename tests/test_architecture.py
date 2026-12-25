#!/usr/bin/env python3
"""Executable architecture, DAG, line-budget, version-sync, and config gates for zed-blood."""
from __future__ import annotations

import json
import re
import tomllib
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SRC_DIR = ROOT / "src"
LANG_DIR = ROOT / "languages" / "blood"

LAYER_RANK = {
    "meta": 0,
    "model": 1,
    "core": 2,
    "platform": 3,
    "adapters": 4,
    "cli": 5,
}

MAX_PROD_LINES = 800
MAX_FN_LINES = 250

NAMESPACE_RE = re.compile(r"^\s*namespace\s+zed_blood\.([a-z_]+)\s*$", re.MULTILINE)
QUALIFIED_REF_RE = re.compile(r"\bzed_blood\.([a-z_]+)\.")
FN_START_RE = re.compile(r"^\s*(?:pub\s+|priv\s+)?fn\s+([A-Za-z0-9_.]+)")
TEST_START_RE = re.compile(r'^\s*(?:test|prop)\s+"')
VAGUE_SUPPRESSION_RE = re.compile(
    r"//.*\b(?:lint|allow|suppress|ignore)\b.*\b(?:temporary|temp|quick|small|todo|hack|fixme)\b",
    re.IGNORECASE,
)


def strip_test_blocks(source: str) -> str:
    """Return production source lines with top-level test/prop blocks omitted."""
    out: list[str] = []
    in_test = False
    depth = 0
    for line in source.splitlines():
        if not in_test and TEST_START_RE.match(line):
            in_test = True
            depth = line.count("{") - line.count("}")
            if depth <= 0 and "{" in line:
                in_test = False
            continue
        if in_test:
            depth += line.count("{") - line.count("}")
            if depth <= 0:
                in_test = False
            continue
        out.append(line)
    return "\n".join(out)


class TestArchitectureGates(unittest.TestCase):
    def test_acyclic_layer_dag(self) -> None:
        files = sorted(SRC_DIR.glob("*.blood"))
        self.assertEqual(
            {p.stem for p in files},
            set(LAYER_RANK.keys()),
            "Unexpected or missing top-level module in src/",
        )
        for path in files:
            text = path.read_text(encoding="utf-8")
            m = NAMESPACE_RE.search(text)
            self.assertIsNotNone(m, f"{path.name} missing `namespace zed_blood.<layer>`")
            layer = m.group(1)
            self.assertEqual(layer, path.stem, f"{path.name} namespace does not match filename")
            my_rank = LAYER_RANK[layer]

            prod = strip_test_blocks(text)
            for ref in sorted(set(QUALIFIED_REF_RE.findall(prod))):
                self.assertIn(ref, LAYER_RANK, f"{path.name} references unknown layer '{ref}'")
                self.assertLess(
                    LAYER_RANK[ref],
                    my_rank,
                    f"DAG violation: {path.name} (rank {my_rank}) references zed_blood.{ref} (rank {LAYER_RANK[ref]})",
                )

    def test_core_is_pure_no_io_or_os(self) -> None:
        core_prod = strip_test_blocks((SRC_DIR / "core.blood").read_text(encoding="utf-8"))
        self.assertNotIn("std.sys.", core_prod, "core.blood must not depend on std.sys.* IO services")
        self.assertNotIn("std.os.", core_prod, "core.blood must not depend on std.os.*")

    def test_os_conditionals_isolated_to_platform(self) -> None:
        for path in sorted(SRC_DIR.glob("*.blood")):
            prod = strip_test_blocks(path.read_text(encoding="utf-8"))
            if path.stem != "platform":
                self.assertNotIn(
                    "std.os.target",
                    prod,
                    f"OS target dispatch belongs only in src/platform.blood, found in {path.name}",
                )

    def test_production_line_and_function_caps(self) -> None:
        for path in sorted(SRC_DIR.glob("*.blood")):
            prod = strip_test_blocks(path.read_text(encoding="utf-8"))
            lines = prod.splitlines()
            self.assertLessEqual(
                len(lines),
                MAX_PROD_LINES,
                f"{path.name} exceeds {MAX_PROD_LINES} production lines ({len(lines)})",
            )
            fn_name: str | None = None
            fn_lines = 0
            depth = 0
            for line in lines:
                if fn_name is None:
                    fm = FN_START_RE.match(line)
                    if fm:
                        fn_name = fm.group(1)
                        fn_lines = 1
                        depth = line.count("{") - line.count("}")
                        if depth <= 0 and "{" in line:
                            fn_name = None
                else:
                    fn_lines += 1
                    depth += line.count("{") - line.count("}")
                    if depth <= 0:
                        self.assertLessEqual(
                            fn_lines,
                            MAX_FN_LINES,
                            f"{path.name}:{fn_name} exceeds {MAX_FN_LINES} lines ({fn_lines})",
                        )
                        fn_name = None

    def test_no_vague_lint_suppressions(self) -> None:
        for path in sorted(SRC_DIR.glob("*.blood")):
            text = path.read_text(encoding="utf-8")
            self.assertIsNone(
                VAGUE_SUPPRESSION_RE.search(text),
                f"Vague lint suppression found in {path.name}",
            )

    def test_single_source_version_and_rev_sync(self) -> None:
        meta_text = (SRC_DIR / "meta.blood").read_text(encoding="utf-8")
        semver_m = re.search(r'pub const SEMVER: str = "([^"]+)"', meta_text)
        rev_m = re.search(r'pub const GRAMMAR_REV: str = "([^"]+)"', meta_text)
        self.assertIsNotNone(semver_m)
        self.assertIsNotNone(rev_m)

        ext = tomllib.loads((ROOT / "extension.toml").read_text(encoding="utf-8"))
        self.assertEqual(ext["version"], semver_m.group(1))
        self.assertEqual(ext["grammars"]["blood"]["rev"], rev_m.group(1))

        pkg_text = (ROOT / "package.blood").read_text(encoding="utf-8")
        self.assertIn(f'version: "{semver_m.group(1)}"', pkg_text)

        cfg = tomllib.loads((LANG_DIR / "config.toml").read_text(encoding="utf-8"))
        self.assertEqual(cfg["name"], "Blood")
        self.assertEqual(cfg["grammar"], "blood")
        self.assertIn("blood", cfg["path_suffixes"])

        tasks = json.loads((LANG_DIR / "tasks.json").read_text(encoding="utf-8"))
        self.assertIsInstance(tasks, list)
        self.assertGreaterEqual(len(tasks), 2)

    def test_windows_powershell_installer_invariants(self) -> None:
        ps1_path = ROOT / "install.ps1"
        self.assertTrue(ps1_path.is_file(), "install.ps1 missing")
        raw_bytes = ps1_path.read_bytes()
        self.assertFalse(raw_bytes.startswith(b"\xef\xbb\xbf"), "install.ps1 must not have a UTF-8 BOM")
        text = raw_bytes.decode("utf-8")

        # PowerShell 5.1 compatibility: forbid PS 6+/7+ only idioms
        self.assertNotIn("-AsHashtable", text, "Avoid PS 6+ -AsHashtable for PS 5.1 compatibility")
        self.assertNotIn("??", text, "Avoid PS 7+ null-coalescing ?? for PS 5.1 compatibility")
        self.assertIn("UTF8Encoding($false)", text, "Must write index.json as UTF-8 without BOM")
        self.assertIn("ConvertTo-Json -Depth 16", text, "Must pass explicit -Depth to ConvertTo-Json")

        # Required CLI switches present
        for flag in ("-Uninstall", "-Status", "-Verify", "-ZedDir", "-GrammarWasm", "-Dev", "-Standard"):
            self.assertIn(flag, text, f"install.ps1 missing expected flag {flag}")

        # Query bitmask table in install.ps1 stays in sync with src/meta.blood
        meta_text = (SRC_DIR / "meta.blood").read_text(encoding="utf-8")
        expected_bits = {
            "highlights.scm": 1, "brackets.scm": 2, "outline.scm": 4, "indents.scm": 8,
            "injections.scm": 16, "overrides.scm": 32, "redactions.scm": 64,
            "runnables.scm": 128, "debugger.scm": 256, "textobjects.scm": 512,
        }
        for name, bit in expected_bits.items():
            self.assertRegex(
                text,
                rf'"{re.escape(name)}"\s*=\s*{bit}\b',
                f"install.ps1 query bit mismatch for {name}",
            )
            self.assertIn(f"= {bit}", meta_text)

        # Balanced braces outside strings/comments (basic structural sanity check)
        stripped = re.sub(r'#[^\n]*', "", re.sub(r'"[^"\n]*"|\'[^\'\n]*\'', "", text))
        self.assertEqual(stripped.count("{"), stripped.count("}"), "Unbalanced braces in install.ps1")
        self.assertEqual(stripped.count("("), stripped.count(")"), "Unbalanced parens in install.ps1")


if __name__ == "__main__":
    unittest.main()
