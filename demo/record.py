#!/usr/bin/env python3
"""Drive the native Chats screen and compose its simulator capture with Showtime."""

import argparse
import json
import os
from pathlib import Path
import signal
import subprocess
import time


def command(*args, capture=False, env=None):
    return subprocess.run(args, check=True, text=True, stdout=subprocess.PIPE if capture else None, env=env).stdout


def wait_for(predicate, name, timeout=16):
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        value = predicate()
        if value is not None and value is not False:
            return value
        time.sleep(0.18)
    raise RuntimeError(f"Timed out waiting for {name}")


def elements(tree):
    if isinstance(tree, list):
        for value in tree:
            yield from elements(value)
    elif isinstance(tree, dict):
        if isinstance(tree.get("frame"), dict):
            yield tree
        for value in tree.values():
            if isinstance(value, (list, dict)):
                yield from elements(value)


class Demo:
    def __init__(self, simulator, app, run, showtime):
        self.simulator = simulator
        self.app = app
        self.run = run
        self.showtime = showtime
        self.events = []
        self.checkpoints = []
        self.bounds = (402, 874)  # iPhone 18 Pro native points.
        self.last_tree = None

    def simctl(self, *args, **kwargs):
        return command("xcrun", "simctl", *args, **kwargs)

    def tree(self):
        try:
            raw = command("axe", "describe-ui", "--udid", self.simulator, capture=True)
            self.last_tree = json.loads(raw)
            return list(elements(self.last_tree))
        except (json.JSONDecodeError, subprocess.CalledProcessError):
            return []

    def find(self, label, *, starts=False, region=None):
        for node in self.tree():
            text = node.get("AXLabel") or ""
            if not isinstance(text, str) or not (text.startswith(label) if starts else text == label):
                continue
            frame = node["frame"]
            x = frame["x"] + frame["width"] / 2
            y = frame["y"] + frame["height"] / 2
            if frame["width"] <= 0 or frame["height"] <= 0 or not (0 < x < self.bounds[0] and 0 < y < self.bounds[1]):
                continue
            if region == "top" and y > 150:
                continue
            if region == "bottom" and y < 570:
                continue
            if region == "dialog" and not 150 < y < 750:
                continue
            return x, y
        return None

    def wait(self, label, **kwargs):
        return wait_for(lambda: self.find(label, **kwargs), label)

    def tap(self, label, *, id=None, **kwargs):
        x, y = self.wait(label, **kwargs)
        event = {"id": id or label, "time": time.monotonic() - self.start, "x": x, "y": y, "type": "tap"}
        command("axe", "tap", "-x", str(round(x)), "-y", str(round(y)), "--udid", self.simulator)
        self.events.append(event)
        time.sleep(0.26)

    def type_name(self, suffix, expected):
        result = self.tmp / "showtime-caption-result.json"
        result.unlink(missing_ok=True)
        pending = self.tmp / "showtime-caption.pending"
        pending.write_text(suffix, encoding="utf-8")
        pending.replace(self.tmp / "showtime-caption-command.txt")
        wait_for(result.is_file, "native text entry")
        actual = json.loads(result.read_text(encoding="utf-8")).get("value")
        if actual != expected:
            raise RuntimeError(f"Name field contains {actual!r}; expected {expected!r}")

    def inject_message(self, number):
        pending = self.tmp / "grouping-incoming.pending"
        pending.write_text(str(number), encoding="ascii")
        pending.replace(self.tmp / "grouping-incoming.txt")

    def select_two(self, first, second, stage):
        self.tap("Edit", id=f"{stage}.edit", region="top")
        self.tap(first, id=f"{stage}.first", starts=True)
        self.tap(second, id=f"{stage}.second", starts=True)
        self.wait("Archive", region="bottom")
        self.tap("Group", id=f"{stage}.group", region="bottom")

    def checkpoint(self, name):
        self.simctl("io", self.simulator, "screenshot", str(self.run / f"{name}.png"))
        self.checkpoints.append({"name": name, "time": time.monotonic() - self.start})

    def scene(self):
        self.select_two("Maya Chen", "Leo Martin", "create")
        self.tap("New Group", id="create.new")
        time.sleep(0.5)
        self.type_name("Studio", "Studio")
        self.tap("Done", id="create.save", region="dialog")
        self.wait("Studio", starts=True)
        self.checkpoint("01-collapsed")
        self.tap("Studio", id="expand", starts=True)
        child = self.wait("Maya Chen", starts=True)
        if child[1] <= self.wait("Studio", starts=True)[1]:
            raise RuntimeError("The expanded chat is not below its group")
        self.checkpoint("02-expanded")

        self.select_two("Nina Park", "Max Diaz", "append")
        self.tap("Studio", id="append.existing")
        self.wait("Edit", region="top")
        self.tap("Edit", id="rename.edit", region="top")
        self.tap("Studio", id="rename.open", starts=True)
        self.tap("Rename Group", id="rename.action")
        time.sleep(0.5)
        self.type_name(" Design", "Studio Design")
        self.tap("Done", id="rename.save", region="dialog")
        self.tap("Studio Design", id="mute.open", starts=True)
        self.tap("Mute Notifications", id="mute.action")
        self.tap("Done", id="mute.finish", region="top")

        before = self.wait("Studio Design", starts=True)[1]
        self.inject_message(2)
        self.wait("Studio Design", starts=True)
        wait_for(lambda: any("1 unread" in str(row.get("AXLabel", "")) or "1 unread" in str(row.get("AXValue", "")) for row in self.tree()), "first unread message")
        after = self.wait("Studio Design", starts=True)[1]
        if abs(before - after) > 2:
            raise RuntimeError(f"Muted group moved from y={before} to y={after}")
        self.checkpoint("03-muted-incoming")
        time.sleep(0.75)

        self.tap("Edit", id="unmute.edit", region="top")
        self.tap("Studio Design", id="unmute.open", starts=True)
        self.tap("Unmute Notifications", id="unmute.action")
        self.tap("Done", id="unmute.finish", region="top")
        self.inject_message(3)
        wait_for(
            lambda: (self.find("Studio Design", starts=True) or (0, 1000))[1] < (self.find("Amelia Stone", starts=True) or (0, 0))[1],
            "unmuted group above the latest standalone chat",
        )
        self.checkpoint("04-unmuted-incoming")
        time.sleep(1.3)

    def record(self):
        driver = self.run / "showtime-typing.dylib"
        sdk = command("xcrun", "--sdk", "iphonesimulator", "--show-sdk-path", capture=True).strip()
        command("xcrun", "--sdk", "iphonesimulator", "clang", "-target", "arm64-apple-ios15.0-simulator",
                "-isysroot", sdk, "-fobjc-arc", "-dynamiclib", "-framework", "Foundation", "-framework", "UIKit",
                str(self.showtime / "scripts/simulator/typing-driver.m"), "-o", str(driver))
        self.simctl("install", self.simulator, str(self.app))
        bundle = "org.telegram.ChatGroupingHarness"
        env = os.environ | {"SIMCTL_CHILD_DYLD_INSERT_LIBRARIES": str(driver)}
        self.simctl("launch", self.simulator, bundle, "-AppleLanguages", "(en)", "-AppleLocale", "en_US", env=env)
        self.tmp = Path(self.simctl("get_app_container", self.simulator, bundle, "data", capture=True).strip()) / "tmp"
        self.wait("Amelia Stone", starts=True)
        self.simctl("status_bar", self.simulator, "override", "--time", "9:41", "--dataNetwork", "wifi", "--wifiMode", "active", "--wifiBars", "3", "--cellularMode", "active", "--cellularBars", "4", "--batteryState", "unplugged", "--batteryLevel", "100")
        raw = self.run / "native-capture.mp4"
        log_path = self.run / "recorder.log"
        with log_path.open("w", encoding="utf-8") as log:
            recorder = subprocess.Popen(
                ["xcrun", "simctl", "io", self.simulator, "recordVideo", "--codec=h264", "--force", str(raw)],
                stdout=log, stderr=subprocess.STDOUT,
            )
            try:
                wait_for(lambda: "Recording started" in log_path.read_text(encoding="utf-8"), "simulator recorder")
                self.start = time.monotonic()
                time.sleep(0.6)
                self.scene()
                self.end = time.monotonic() - self.start
                self.simctl("status_bar", self.simulator, "override", "--time", "9:42")
                time.sleep(0.4)
            finally:
                if recorder.poll() is None:
                    recorder.send_signal(signal.SIGINT)
                    recorder.wait(timeout=20)
                self.simctl("status_bar", self.simulator, "clear")
                (self.run / "last-ax-tree.json").write_text(json.dumps(self.last_tree, indent=2), encoding="utf-8")
                (self.run / "checkpoints.json").write_text(json.dumps(self.checkpoints, indent=2), encoding="utf-8")
                self.save_events()

    def save_events(self):
        events = {"coordinate_space": dict(zip(("width", "height"), self.bounds)), "events": self.events}
        (self.run / "actions.json").write_text(json.dumps(events, indent=2), encoding="utf-8")

    def render(self):
        profiles = self.showtime / "profiles"
        catalog_path = self.showtime / "assets/showtime/phones.json"
        catalog = json.loads(catalog_path.read_text(encoding="utf-8"))
        device = next(phone for phone in catalog["phones"] if phone["id"] == "iphone-18-pro-silver")
        config = json.loads((profiles / "telegram-product.json").read_text(encoding="utf-8"))
        for parent, key in [(config["background"], "source"), (config["tap"], "sequence")]:
            parent[key] = str((profiles / parent[key]).resolve())
        config["device"].update(device | {
            "source": str(catalog_path.parent / device["source"]),
            "manifest": str(catalog_path),
        })
        config["layout"] = "full"
        profile = self.run / "profile.json"
        profile.write_text(json.dumps(config, indent=2), encoding="utf-8")
        scripts = self.showtime / "scripts"
        raw = self.run / "native-capture.mp4"
        duration = float(command("ffprobe", "-v", "error", "-show_entries", "format=duration",
                                 "-of", "default=noprint_wrappers=1:nokey=1", str(raw), capture=True))
        output = self.run / "chat-grouping.mp4"
        command("python3", str(scripts / "compose_pilot.py"), "--config", str(profile),
                "--work-dir", str(self.run / "render-work"), "render", "--layout", "full",
                "--capture", str(raw), "--events", str(self.run / "actions.json"), "--duration",
                str(min(duration, max(0, self.end - 0.1))), "--output", str(output))
        command("python3", str(scripts / "render_quality.py"), str(output),
                "--render-report", str(output.with_suffix(".render.json")),
                "--report", str(self.run / "render-quality.json"))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--simulator", required=True)
    parser.add_argument("--app", type=Path, required=True)
    parser.add_argument("--showtime", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    args.output.mkdir(parents=True, exist_ok=True)
    demo = Demo(args.simulator, args.app.resolve(), args.output.resolve(), args.showtime.resolve())
    demo.record()
    demo.render()
