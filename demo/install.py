#!/usr/bin/env python3
"""Apply the chat grouping source to a Telegram iOS checkout."""

import argparse
from pathlib import Path
import shutil
import subprocess


def install(checkout: Path) -> None:
    project = Path(__file__).resolve().parents[1]
    patch = project / "integration.patch"
    module = checkout / "submodules/ChatListUI/Sources"
    if not (module / "ChatListController.swift").is_file():
        raise SystemExit(f"Telegram iOS checkout not found: {checkout}")
    new_sources = sorted((project / "Sources").glob("*.swift"))
    for path in new_sources:
        if (module / path.name).exists():
            raise SystemExit(f"Source already exists: {module / path.name}")
    subprocess.run(["git", "apply", "--check", str(patch)], cwd=checkout, check=True)
    subprocess.run(["git", "apply", str(patch)], cwd=checkout, check=True)
    for path in new_sources:
        shutil.copyfile(path, module / path.name)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("checkout", type=Path)
    install(parser.parse_args().checkout.resolve())
