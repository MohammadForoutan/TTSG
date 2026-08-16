#!/usr/bin/env python3
from __future__ import annotations

import argparse
import os
import subprocess
import sys
from pathlib import Path


ROOT = Path(__file__).resolve().parent
BUILD_DIR = ROOT / "builddir"
APP_NAME = "vala-tts-gnome"


def run(cmd: list[str]) -> None:
    print("+", " ".join(cmd))
    subprocess.run(cmd, cwd=ROOT, check=True)


def build() -> None:
    if not BUILD_DIR.exists():
        run(["meson", "setup", "builddir"])
    run(["meson", "compile", "-C", "builddir"])


def run_app() -> None:
    exe = BUILD_DIR / APP_NAME
    if not exe.exists():
        build()
    subprocess.run([str(exe)], cwd=ROOT, check=True)


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(description="Project helper commands")
    sub = parser.add_subparsers(dest="command", required=True)

    sub.add_parser("build", help="Configure and compile the app")
    sub.add_parser("run", help="Build if needed, then launch the app")

    args = parser.parse_args(argv)

    if args.command == "build":
        build()
    elif args.command == "run":
        run_app()

    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
