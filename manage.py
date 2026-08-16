#!/usr/bin/env python3
from __future__ import annotations

import argparse
import importlib.util
import shutil
import subprocess
import sys
from pathlib import Path


ROOT = Path(__file__).resolve().parent
LINUX_BINARY = ROOT / "build" / "linux" / "x64" / "debug" / "bundle" / "ttsg"


def run(cmd: list[str]) -> None:
    print("+", " ".join(cmd))
    subprocess.run(cmd, cwd=ROOT, check=True)


def ensure_flutter() -> None:
    if shutil.which("flutter") is None:
        raise SystemExit("Flutter was not found in PATH.")


def check_tts() -> None:
    edge_tts = importlib.util.find_spec("edge_tts")
    pkg_config = shutil.which("pkg-config")

    if edge_tts:
        print("edge-tts: Python package found")
    else:
        print("edge-tts: missing. Install it with: python3 -m pip install -r requirements.txt")

    if pkg_config:
        result = subprocess.run(
            ["pkg-config", "--exists", "gstreamer-1.0"],
            cwd=ROOT,
            check=False,
        )
        if result.returncode == 0:
            print("Linux playback: GStreamer development package found")
        else:
            print("Linux playback: missing gstreamer-1.0 development package")
    else:
        print("Linux playback: pkg-config not found; cannot check GStreamer")


def install_python_deps() -> None:
    run([sys.executable, "-m", "pip", "install", "-r", "requirements.txt"])


def setup() -> None:
    ensure_flutter()
    check_tts()
    run(["flutter", "pub", "get", "--offline"])


def analyze() -> None:
    ensure_flutter()
    run(["flutter", "analyze", "--no-pub"])


def test() -> None:
    ensure_flutter()
    run(["flutter", "test", "--no-pub"])


def run_linux() -> None:
    setup()
    run(["flutter", "run", "-d", "linux", "--no-pub"])


def build_linux() -> None:
    setup()
    run(["flutter", "build", "linux", "--debug", "--no-pub"])
    print(f"Linux debug app: {LINUX_BINARY}")


def package_linux(target: str) -> None:
    ensure_flutter()
    run(["scripts/package-linux.sh", target])


def open_linux_binary() -> None:
    if not LINUX_BINARY.exists():
        build_linux()
    run([str(LINUX_BINARY)])


def clean() -> None:
    ensure_flutter()
    run(["flutter", "clean"])


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(description="TTSG Flutter helper commands")
    sub = parser.add_subparsers(dest="command", required=True)

    sub.add_parser("setup", help="Resolve Flutter packages offline and check Linux TTS")
    sub.add_parser("run", help="Run the app on Linux desktop")
    sub.add_parser("build-linux", help="Build the Linux debug bundle")
    sub.add_parser("package-linux", help="Build Linux tar.gz package")
    sub.add_parser("package-deb", help="Build Linux .deb package")
    sub.add_parser("package-rpm", help="Build Linux .rpm package")
    sub.add_parser("package-all", help="Build Linux tar.gz, .deb, and .rpm packages")
    sub.add_parser("open", help="Build if needed, then run the Linux binary directly")
    sub.add_parser("analyze", help="Run Flutter analyzer")
    sub.add_parser("test", help="Run Flutter tests")
    sub.add_parser("check-tts", help="Check edge-tts and native Linux playback")
    sub.add_parser("install-python-deps", help="Install Python dependencies for edge-tts")
    sub.add_parser("clean", help="Run flutter clean")

    args = parser.parse_args(argv)

    commands = {
        "setup": setup,
        "run": run_linux,
        "build-linux": build_linux,
        "package-linux": lambda: package_linux("tar"),
        "package-deb": lambda: package_linux("deb"),
        "package-rpm": lambda: package_linux("rpm"),
        "package-all": lambda: package_linux("all"),
        "open": open_linux_binary,
        "analyze": analyze,
        "test": test,
        "check-tts": check_tts,
        "install-python-deps": install_python_deps,
        "clean": clean,
    }
    commands[args.command]()
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
