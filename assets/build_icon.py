#!/usr/bin/env python3
"""Rebuild Zed Blood icons from assets/icon-shape.svg (108x108 inner SVG shapes)."""
from __future__ import annotations

import pathlib
import shutil
import subprocess
import sys

ASSETS = pathlib.Path(__file__).resolve().parent
SHAPE = ASSETS / "icon-shape.svg"
NAME = "zed-bloodicon"


def render_png(svg_path: pathlib.Path, png_path: pathlib.Path, size: int = 512) -> None:
    if shutil.which("resvg"):
        subprocess.run(
            ["resvg", "-w", str(size), "-h", str(size), str(svg_path), str(png_path)],
            check=True,
        )
        return
    if shutil.which("rsvg-convert"):
        subprocess.run(
            ["rsvg-convert", "-w", str(size), "-h", str(size), "-o", str(png_path), str(svg_path)],
            check=True,
        )
        return
    import resvg_py  # type: ignore[import-not-found]

    png = resvg_py.svg_to_bytes(svg_string=svg_path.read_text(encoding="utf-8"), width=size, height=size)
    png_path.write_bytes(bytes(png))


def main() -> None:
    inner = SHAPE.read_text(encoding="utf-8")
    svg = lambda color: (
        f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 108 108" '
        f'width="108" height="108" color="{color}">{inner}</svg>\n'
    )
    for suffix, color in (("", "#000"), ("-black", "#000"), ("-white", "#fff")):
        (ASSETS / f"{NAME}{suffix}.svg").write_text(svg(color), encoding="utf-8")
    render_png(ASSETS / f"{NAME}.svg", ASSETS / f"{NAME}.png", 512)
    print(ASSETS / f"{NAME}.svg")


if __name__ == "__main__":
    main()
