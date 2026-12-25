#!/usr/bin/env python3
"""Tree-sitter query compilation, VS Code highlight parity, and seeded PRNG fuzz tests."""
from __future__ import annotations

import os
import random
import re
import subprocess
import tempfile
import tomllib
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
LANG_DIR = ROOT / "languages" / "blood"
FIXTURE_SHOWCASE = ROOT / "fixtures" / "src" / "showcase.blood"
FIXTURE_MANIFEST = ROOT / "fixtures" / "package.blood"

CAPTURE_LINE_RE = re.compile(
    r"capture:\s+\d+\s+-\s+([A-Za-z0-9_.-]+),\s+start:\s+\((\d+),\s*(\d+)\),\s+end:\s+\((\d+),\s*(\d+)\),\s+text:\s+`(.*)`$"
)
PATTERN_LINE_RE = re.compile(r"^\s*pattern:\s+(\d+)\s*$")


def ensure_grammar_checkout() -> Path:
    manifest = tomllib.loads((ROOT / "extension.toml").read_text(encoding="utf-8"))
    grammar = manifest["grammars"]["blood"]
    rev = grammar["rev"]
    override = os.environ.get("ZED_BLOOD_GRAMMAR_DIR")
    if override and Path(override).is_dir():
        return Path(override)
    cache_root = Path(os.environ.get("XDG_CACHE_HOME") or (Path.home() / ".cache")) / "zed-blood"
    repo_dir = cache_root / f"grammar-{rev}" / "src"
    if not (repo_dir / "src" / "parser.c").is_file():
        repo_dir.parent.mkdir(parents=True, exist_ok=True)
        if not repo_dir.exists():
            subprocess.run(
                ["git", "clone", "--depth", "1", grammar["repository"], str(repo_dir)],
                check=True,
                capture_output=True,
                text=True,
            )
        subprocess.run(
            ["git", "-C", str(repo_dir), "fetch", "--depth", "1", "origin", rev],
            check=True,
            capture_output=True,
            text=True,
        )
        subprocess.run(
            ["git", "-C", str(repo_dir), "checkout", "--force", rev],
            check=True,
            capture_output=True,
            text=True,
        )
    return repo_dir


def run_query(grammar_dir: Path, query_path: Path, source_path: Path) -> tuple[int, str, str]:
    proc = subprocess.run(
        ["tree-sitter", "query", str(query_path), str(source_path)],
        cwd=grammar_dir,
        capture_output=True,
        text=True,
    )
    return proc.returncode, proc.stdout, proc.stderr


def resolve_zed_highlights(stdout: str) -> dict[tuple[int, int, int, int, str], str]:
    """Simulate Zed's last-pattern-wins highlight precedence per token span."""
    best: dict[tuple[int, int, int, int, str], tuple[int, str]] = {}
    current_pattern = -1
    for raw in stdout.splitlines():
        pm = PATTERN_LINE_RE.match(raw)
        if pm:
            current_pattern = int(pm.group(1))
            continue
        cm = CAPTURE_LINE_RE.search(raw)
        if not cm:
            continue
        cap, sr, sc, er, ec, text = cm.groups()
        key = (int(sr), int(sc), int(er), int(ec), text)
        prev = best.get(key)
        if prev is None or current_pattern >= prev[0]:
            best[key] = (current_pattern, cap)
    return {k: v[1] for k, v in best.items()}


def captures_for_text(resolved: dict[tuple[int, int, int, int, str], str], needle: str) -> set[str]:
    return {cap for (_, _, _, _, text), cap in resolved.items() if text == needle}


class TestBloodQueries(unittest.TestCase):
    grammar_dir: Path

    @classmethod
    def setUpClass(cls) -> None:
        cls.grammar_dir = ensure_grammar_checkout()

    def test_all_scm_queries_compile_cleanly(self) -> None:
        scm_files = sorted(LANG_DIR.glob("*.scm"))
        self.assertGreaterEqual(len(scm_files), 7)
        for scm in scm_files:
            rc, _out, err = run_query(self.grammar_dir, scm, FIXTURE_SHOWCASE)
            self.assertEqual(rc, 0, f"{scm.name} failed to compile/run:\n{err}")

    def test_fixtures_parse_with_zero_errors(self) -> None:
        for path in [FIXTURE_SHOWCASE, FIXTURE_MANIFEST, *sorted((ROOT / "src").glob("*.blood"))]:
            proc = subprocess.run(
                ["tree-sitter", "parse", "-q", str(path)],
                cwd=self.grammar_dir,
                capture_output=True,
                text=True,
            )
            self.assertEqual(proc.returncode, 0, f"Parse error in {path}:\n{proc.stdout}\n{proc.stderr}")

    def test_vscode_highlight_parity_on_showcase(self) -> None:
        rc, out, err = run_query(self.grammar_dir, LANG_DIR / "highlights.scm", FIXTURE_SHOWCASE)
        self.assertEqual(rc, 0, err)
        resolved = resolve_zed_highlights(out)

        # Comments
        self.assertIn("comment.doc", captures_for_text(resolved, "/// Maximum lines permitted per order."))
        self.assertIn("comment", captures_for_text(resolved, "// Syntax highlighting showcase covering Blood v0.0.23 constructs."))

        # Attributes preserve inner derived trait types
        self.assertIn("attribute", captures_for_text(resolved, "derive"))
        self.assertIn("type", captures_for_text(resolved, "Copy"))
        self.assertIn("type", captures_for_text(resolved, "Show"))
        self.assertIn("attribute", captures_for_text(resolved, "overflow"))

        # Item declarations (struct, enum, type, service, layer, bundle, const)
        self.assertIn("type", captures_for_text(resolved, "Line"))
        self.assertIn("type", captures_for_text(resolved, "Status"))
        self.assertIn("type", captures_for_text(resolved, "Percent"))
        self.assertIn("type", captures_for_text(resolved, "AuditLog"))
        self.assertIn("type", captures_for_text(resolved, "Silent"))
        self.assertIn("type", captures_for_text(resolved, "QuietHost"))
        self.assertIn("constant", captures_for_text(resolved, "MAX_LINES"))

        # Companion method `fn Line.subtotal` highlights owner as @type and method as @function
        self.assertIn("function", captures_for_text(resolved, "subtotal"))
        self.assertIn("function.method", captures_for_text(resolved, "subtotal"))

        # Effect & failure clause types and catch pattern constructors
        self.assertIn("type", captures_for_text(resolved, "LimitError"))
        self.assertIn("constructor", captures_for_text(resolved, "LimitError"))
        self.assertIn("constructor", captures_for_text(resolved, "IoError"))

        # Scalars, numbers, chars, raw/block strings, escapes, interpolations
        self.assertIn("type.builtin", captures_for_text(resolved, "u64"))
        self.assertIn("type.builtin", captures_for_text(resolved, "str"))
        self.assertIn("type.builtin", captures_for_text(resolved, "u8"))
        self.assertIn("number", captures_for_text(resolved, "0x9E37_79B9_7F4A_7C15u64"))
        self.assertIn("number", captures_for_text(resolved, "0b1010_0101u64"))
        self.assertIn("number", captures_for_text(resolved, "0o755u64"))
        self.assertIn("number", captures_for_text(resolved, "0.25_f64"))
        self.assertIn("string", captures_for_text(resolved, "','"))
        self.assertIn("string", captures_for_text(resolved, 'r#"sku="raw"\\n"#'))
        self.assertIn("string.special", captures_for_text(resolved, "$raw_tag"))
        self.assertIn("string.escape", captures_for_text(resolved, r"\n"))

        # Variants, constructors, constants, wildcards, spread, namespaces, test titles, raw identifiers
        self.assertIn("variant", captures_for_text(resolved, ".Open"))
        self.assertIn("variant", captures_for_text(resolved, "Flagged"))
        self.assertIn("constructor", captures_for_text(resolved, "Some"))
        self.assertIn("constant", captures_for_text(resolved, "MAX"))
        self.assertIn("variable", captures_for_text(resolved, "r#type"))
        self.assertIn("variable.special", captures_for_text(resolved, "_"))
        self.assertIn("punctuation.special", captures_for_text(resolved, ".."))
        self.assertIn("type", captures_for_text(resolved, "showcase"))
        self.assertIn("string.special", captures_for_text(resolved, '"showcase summarizes paid line"'))

    def test_edge_syntax_parity(self) -> None:
        snippet = """#!/usr/bin/env blood
namespace edge

@#deadbeef1234
pub fn run_all(buf_in: buf<u8>, vec_in: simd<f32, 4>) -> Self needs { std.tasks.Tasks } {
    let b = b"raw\\x41"
    let c = c"nul\\0"
    let scope = 1
    let msg = "val=${scope + 2} $$ \\u{1F600}"
    scope(max_concurrency = 2) {
        let _ = fork { 1 }
        let _ = all { 1, 2 }
        let _ = race { 1, 2 }
        let _ = race_ok { 1, 2 }
        let _ = with_timeout(10) { 1 }
    }
    let pair = (1u64, 2u64)
    let first = pair.0
    let _ = (b, c, msg, buf_in, vec_in, first)
    self
}
"""
        with tempfile.NamedTemporaryFile("w", suffix=".blood", delete=False) as tf:
            tf.write(snippet)
            tmp_path = Path(tf.name)
        try:
            rc, out, err = run_query(self.grammar_dir, LANG_DIR / "highlights.scm", tmp_path)
            self.assertEqual(rc, 0, err)
            resolved = resolve_zed_highlights(out)
            self.assertIn("comment", captures_for_text(resolved, "#!/usr/bin/env blood"))
            self.assertIn("attribute", captures_for_text(resolved, "@#deadbeef1234"))
            self.assertIn("type.builtin", captures_for_text(resolved, "buf"))
            self.assertIn("type.builtin", captures_for_text(resolved, "simd"))
            self.assertIn("type.builtin", captures_for_text(resolved, "Self"))
            self.assertIn("variable.special", captures_for_text(resolved, "self"))
            self.assertIn("string", captures_for_text(resolved, 'b"raw\\x41"'))
            self.assertIn("string", captures_for_text(resolved, 'c"nul\\0"'))
            self.assertIn("string.escape", captures_for_text(resolved, "$$"))
            self.assertIn("string.escape", captures_for_text(resolved, r"\u{1F600}"))
            self.assertIn("keyword", captures_for_text(resolved, "scope"))
            self.assertIn("variable", captures_for_text(resolved, "scope"))
            self.assertIn("keyword", captures_for_text(resolved, "fork"))
            self.assertIn("keyword", captures_for_text(resolved, "race_ok"))
            self.assertIn("keyword", captures_for_text(resolved, "with_timeout"))
            self.assertIn("property", captures_for_text(resolved, "0"))
            self.assertIn("variable.special", captures_for_text(resolved, "_"))
        finally:
            tmp_path.unlink(missing_ok=True)

    def test_manifest_outline_and_runnables(self) -> None:
        rc, out, err = run_query(self.grammar_dir, LANG_DIR / "highlights.scm", FIXTURE_MANIFEST)
        self.assertEqual(rc, 0, err)
        resolved = resolve_zed_highlights(out)
        self.assertIn("constructor", captures_for_text(resolved, "Package"))
        self.assertIn("variant", captures_for_text(resolved, ".Env"))

        rc, out, err = run_query(self.grammar_dir, LANG_DIR / "runnables.scm", FIXTURE_SHOWCASE)
        self.assertEqual(rc, 0, err)
        self.assertIn("BLOOD_TEST_NAME", out)
        self.assertIn("showcase summarizes paid line", out)
        self.assertIn("text: `main`", out)

        rc, out, err = run_query(self.grammar_dir, LANG_DIR / "outline.scm", FIXTURE_SHOWCASE)
        self.assertEqual(rc, 0, err)
        self.assertIn("text: `subtotal`", out)
        self.assertIn("text: `AuditLog`", out)
        self.assertIn("text: `pub`", out)
        self.assertIn("text: `Flagged`", out)

        rc, out, err = run_query(self.grammar_dir, LANG_DIR / "indents.scm", FIXTURE_SHOWCASE)
        self.assertEqual(rc, 0, err)
        self.assertIn("- indent", out)
        self.assertIn("- end", out)

    def test_seeded_prng_fuzz_generated_blood_modules(self) -> None:
        rng = random.Random(20261225)
        scalars = ["u8", "u16", "u32", "u64", "i32", "i64", "f32", "f64", "bool", "str"]
        keywords_safe_vars = ["alpha", "beta", "gamma", "delta", "count", "scope", "fork"]
        with tempfile.TemporaryDirectory() as tmp:
            for i in range(40):
                t_name = f"Type{i}"
                fn_name = f"compute_{i}"
                sc = rng.choice(scalars)
                var = rng.choice(keywords_safe_vars)
                num = rng.randint(0, 9999)
                body = (
                    f"/// Generated module {i}\n"
                    f"namespace fuzz.m{i}\n\n"
                    f"@derive(Copy, Eq, Show)\n"
                    f"pub struct {t_name} {{ pub {var}: {sc} }}\n\n"
                    f"pub fn {t_name}.{fn_name}(v: {t_name}) -> u64 {{\n"
                    f"    let msg = \"id=${{v.{var}}} n={num} $$ \\n\"\n"
                    f"    let _ = msg\n"
                    f"    {num}u64\n"
                    f"}}\n\n"
                    f"test \"fuzz case {i}\" {{\n"
                    f"    assert {num} == {num}\n"
                    f"}}\n"
                )
                f = Path(tmp) / f"fuzz_{i}.blood"
                f.write_text(body, encoding="utf-8")
                parse = subprocess.run(
                    ["tree-sitter", "parse", "-q", str(f)],
                    cwd=self.grammar_dir,
                    capture_output=True,
                    text=True,
                )
                self.assertEqual(parse.returncode, 0, f"Fuzz parse failure on #{i}:\n{body}")
                rc, out, err = run_query(self.grammar_dir, LANG_DIR / "highlights.scm", f)
                self.assertEqual(rc, 0, err)
                resolved = resolve_zed_highlights(out)
                self.assertIn("type", captures_for_text(resolved, t_name))
                self.assertIn("function", captures_for_text(resolved, fn_name))


if __name__ == "__main__":
    unittest.main()
