#!/usr/bin/env python3
"""Install the offline simulator host alongside Telegram's other test apps."""

import argparse
from pathlib import Path
import shutil


def install(checkout: Path) -> None:
    project = Path(__file__).resolve().parent
    package = checkout / "Tests/ComposerHarness"
    context = package / "AppContext"
    generated = context / "HarnessSharedAccountContext+Generated.swift"
    shared = context / "HarnessSharedAccountContext.swift"
    source = generated.read_text(encoding="utf-8")
    behaviours = {
        "presentationData": ".single(self.currentPresentationData.with { $0 })",
        "automaticMediaDownloadSettings": ".single(.defaultSettings)",
        "callManager": "nil",
        "enablePreloads": "Promise(false)",
        "currentGroupCallController": "nil",
        "activeAccountsWithInfo": ".single((primary: nil, accounts: []))",
        "activeAccountContexts": ".single((primary: nil, accounts: [], currentAuth: nil))",
    }
    for property_name, expression in behaviours.items():
        trap = f'fatalError("harness: SharedAccountContext.{property_name} is not provided")'
        if trap not in source:
            raise SystemExit(f"The upstream harness changed its {property_name} stub.")
        source = source.replace(trap, f"return {expression}", 1)

    # This Bazel package already has access to Postbox for its offline fixtures.
    harness = project / "Harness"
    shutil.copytree(harness, package / "ChatGroupingHarness", ignore=shutil.ignore_patterns("BUILD"))
    build = package / "BUILD"
    with build.open("a", encoding="utf-8") as file:
        file.write("\n\n" + (harness / "BUILD").read_text(encoding="utf-8"))
    generated.write_text(source, encoding="utf-8")

    # Keep the host window in the native scene. The chat list presents through the window host.
    source = shared.read_text(encoding="utf-8")
    original = "public var mainWindow: Window1? {\n        return nil"
    source = source.replace(original, "public weak var demoWindow: Window1?\n\n    public var mainWindow: Window1? {\n        return self.demoWindow", 1)
    if "self.demoWindow" not in source:
        raise SystemExit("The upstream harness changed its window stub.")
    shared.write_text(source, encoding="utf-8")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("checkout", type=Path)
    install(parser.parse_args().checkout.resolve())
