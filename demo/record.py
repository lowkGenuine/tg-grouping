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


def wait_for(predicate, name, timeout=45):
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

    def find(self, label, *, starts=False, region=None, min_y=0):
        for node in self.tree():
            text = node.get("AXLabel") or ""
            if not isinstance(text, str) or not (text.startswith(label) if starts else text == label):
                continue
            frame = node["frame"]
            x = frame["x"] + frame["width"] / 2
            y = frame["y"] + frame["height"] / 2
            if frame["width"] <= 0 or frame["height"] <= 0 or not (0 < x < self.bounds[0] and 0 < y < self.bounds[1]):
                continue
            if y <= min_y:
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

    def tap(self, label, *, id=None, hold=0.05, **kwargs):
        x, y = self.wait(label, **kwargs)
        self.tap_at(x, y, id=id or label, hold=hold)

    def tap_at(self, x, y, *, id, hold=0.05):
        event = {"id": id, "time": time.monotonic() - self.start, "x": x, "y": y, "type": "tap"}
        command(
            "baguette", "tap", "--udid", self.simulator,
            "--x", str(round(x)), "--y", str(round(y)),
            "--width", str(self.bounds[0]), "--height", str(self.bounds[1]),
            "--duration", str(hold),
        )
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

    def checkpoint(self, name):
        self.simctl("io", self.simulator, "screenshot", str(self.run / f"{name}.png"))
        self.checkpoints.append({"name": name, "time": time.monotonic() - self.start})

    def scene(self):
        group_name = "Old Job"
        members = ("Nikita old friend", "Anna old friend")
        added_chat = "Vlad"
        self.tap("Edit", id="create.edit", region="top")
        for index, name in enumerate(members, start=1):
            self.tap(name, id=f"create.select_{index}", starts=True)
        self.tap("Group", id="create.group", region="bottom")
        time.sleep(0.5)
        self.type_name(group_name, group_name)
        self.tap("Done", id="create.save", region="dialog")
        self.wait(group_name, starts=True)
        if self.find("Done", region="top") is not None:
            self.tap("Done", id="create.exit_edit", region="top")
        self.wait("Edit", region="top")
        wait_for(
            lambda: all(self.find(name, starts=True) is None for name in members),
            "both chats hidden inside the collapsed group",
        )
        self.checkpoint("01-collapsed")
        time.sleep(0.65)

        folder = "Personal"
        folder_tab_y = self.wait(folder)[1]
        self.tap(group_name, id="menu.open", starts=True, hold=0.7)
        for action in ("Mark as Read", "Pin", "Mute Notifications", "Archive", "Rename Group", "Add to Folder", "Ungroup Chats"):
            self.wait(action)
        self.checkpoint("02-group-menu")
        time.sleep(0.8)
        self.tap("Add to Folder", id="folder.open")
        self.wait("Back")
        self.checkpoint("02-folder-picker")
        self.tap(folder, id="folder.choose", min_y=folder_tab_y + 12)
        wait_for(
            lambda: self.find("Back") is None and self.find(group_name, starts=True),
            "the chat list after adding the group to Personal",
        )

        self.tap(added_chat, id="add.open", starts=True, hold=0.7)
        self.wait("Add to Folder")
        self.tap("Add to Group", id="add.choose_group")
        self.wait("Create New Group")
        self.checkpoint("03-add-submenu")
        self.tap(group_name, id="add.existing_group")
        wait_for(
            lambda: self.find("Create New Group") is None and self.find(added_chat, starts=True) is None,
            "Vlad hidden inside the collapsed group",
        )
        self.checkpoint("04-collapsed-with-three")

        self.tap(folder, id="folder.view")
        wait_for(
            lambda: self.find(group_name, starts=True) and self.find("Mom", starts=True)
            and self.find("EGOR", starts=True) is None,
            "Old Job and Mom together in Personal",
        )
        self.checkpoint("04-personal")
        self.tap(group_name, id="expand", starts=True)
        group_y = self.wait(group_name, starts=True)[1]
        for name in (*members, added_chat):
            if self.wait(name, starts=True)[1] <= group_y:
                raise RuntimeError(f"{name} is not below the expanded group")
        self.checkpoint("05-expanded")
        time.sleep(1.35)

    def record(self):
        driver = self.run / "showtime-typing.dylib"
        sdk = command("xcrun", "--sdk", "iphonesimulator", "--show-sdk-path", capture=True).strip()
        command("xcrun", "--sdk", "iphonesimulator", "clang", "-target", "arm64-apple-ios15.0-simulator",
                "-isysroot", sdk, "-fobjc-arc", "-dynamiclib", "-framework", "Foundation", "-framework", "UIKit",
                str(self.showtime / "scripts/simulator/typing-driver.m"), "-o", str(driver))
        self.simctl("install", self.simulator, str(self.app))
        bundle = "org.telegram.ChatGroupingHarness"
        env = os.environ | {"SIMCTL_CHILD_DYLD_INSERT_LIBRARIES": str(driver)}
        stdout = self.run / "app-stdout.log"
        stderr = self.run / "app-stderr.log"
        self.simctl(
            "launch", f"--stdout={stdout}", f"--stderr={stderr}", self.simulator,
            bundle, "-AppleLanguages", "(en)", "-AppleLocale", "en_US", env=env,
        )
        self.tmp = Path(self.simctl("get_app_container", self.simulator, bundle, "data", capture=True).strip()) / "tmp"

        def chats_are_ready():
            if stderr.exists():
                for line in stderr.read_text(encoding="utf-8", errors="replace").splitlines():
                    if "Fatal error:" in line:
                        raise RuntimeError(line)
            return self.find("EGOR", starts=True)

        wait_for(chats_are_ready, "the native Chats screen", timeout=120)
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
                time.sleep(0.4)
            finally:
                if recorder.poll() is None:
                    recorder.send_signal(signal.SIGINT)
                    recorder.wait(timeout=20)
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
    parser.add_argument("--capture-only", action="store_true", help="Save the simulator capture and tap journal without rendering")
    args = parser.parse_args()
    args.output.mkdir(parents=True, exist_ok=True)
    demo = Demo(args.simulator, args.app.resolve(), args.output.resolve(), args.showtime.resolve())
    demo.record()
    if not args.capture_only:
        demo.render()
