#!/usr/bin/env python3
"""Build the simulator application and keep the Actions log short."""

import argparse
from collections import deque
from pathlib import Path
import subprocess
import time


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--log", required=True, type=Path)
    parser.add_argument("command", nargs=argparse.REMAINDER)
    args = parser.parse_args()
    command = args.command[1:] if args.command[:1] == ["--"] else args.command
    if not command:
        parser.error("a build command is required")

    args.log.parent.mkdir(parents=True, exist_ok=True)
    started = time.monotonic()
    with args.log.open("wb") as output:
        with subprocess.Popen(command, stdout=output, stderr=subprocess.STDOUT) as build:
            while True:
                try:
                    status = build.wait(timeout=120)
                    break
                except subprocess.TimeoutExpired:
                    elapsed = int(time.monotonic() - started)
                    print(f"Bazel is still building ({elapsed // 60} min elapsed).", flush=True)

    if status:
        print(f"Bazel exited with status {status}. Last 250 lines of the build log:", flush=True)
        with args.log.open(encoding="utf-8", errors="replace") as output:
            print("".join(deque(output, maxlen=250)), end="", flush=True)
    else:
        print(f"Bazel build finished in {int(time.monotonic() - started)} s.", flush=True)
    return status


if __name__ == "__main__":
    raise SystemExit(main())
