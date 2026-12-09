#!/usr/bin/env python3
"""Record the native notification and verify the navigation stack after dismissal."""

import argparse
from pathlib import Path
import signal
import subprocess
import time

BUNDLE = "org.telegram.NotificationPreviewHarness"


def wait_for(predicate, description, timeout=30):
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        if predicate():
            return
        time.sleep(0.1)
    raise RuntimeError(f"Timed out waiting for {description}")


def record(simulator, app, output):
    def simctl(*args, capture=False):
        result = subprocess.run(["xcrun", "simctl", *args], check=True, text=True, capture_output=capture)
        return result.stdout.strip() if capture else None

    def axe(*args):
        return subprocess.run(
            ["axe", *args, "--udid", simulator], check=True, text=True, stdout=subprocess.PIPE
        ).stdout

    simctl("install", simulator, str(app))
    simctl("launch", simulator, BUNDLE, "-AppleLanguages", "(en)", "-AppleLocale", "en_US")
    temporary = Path(simctl("get_app_container", simulator, BUNDLE, "data", capture=True)) / "tmp"
    wait_for((temporary / "ready").is_file, "native chat list")
    wait_for(lambda: "Amelia Stone" in axe("describe-ui"), "sample conversation on the chat list")
    simctl("status_bar", simulator, "override", "--time", "9:41", "--dataNetwork", "wifi", "--wifiMode", "active",
           "--wifiBars", "3", "--cellularMode", "active", "--cellularBars", "4", "--batteryState", "unplugged", "--batteryLevel", "100")
    video = output / "notification-long-press.mp4"
    log_path = output / "recorder.log"
    with log_path.open("w", encoding="utf-8") as log:
        process = subprocess.Popen(
            ["xcrun", "simctl", "io", simulator, "recordVideo", "--codec=h264", "--force", str(video)],
            stdout=log, stderr=subprocess.STDOUT,
        )
        try:
            wait_for(lambda: "Recording started" in log_path.read_text(encoding="utf-8"), "screen recorder")
            time.sleep(0.7)
            (temporary / "incoming-message").touch()
            wait_for((temporary / "banner").is_file, "incoming banner")
            time.sleep(0.7)
            simctl("io", simulator, "screenshot", str(output / "01-banner.png"))
            axe("touch", "-x", "200", "-y", "105", "--down", "--up", "--delay", "0.68")
            wait_for((temporary / "preview").is_file, "notification long press")
            wait_for(lambda: "Open Chat" in axe("describe-ui"), "native context menu")
            time.sleep(0.45)
            simctl("io", simulator, "screenshot", str(output / "02-preview.png"))
            time.sleep(3.2)
            axe("tap", "-x", "12", "-y", "820")
            wait_for((temporary / "same-screen").is_file, "dismissal on the original screen")
            wait_for(lambda: "Amelia Stone" in axe("describe-ui"), "original chat list after dismissal")
            time.sleep(0.75)
            simctl("io", simulator, "screenshot", str(output / "03-dismissed.png"))
            # Force an updated frame just after the settled view in the variable-rate capture.
            simctl("status_bar", simulator, "override", "--time", "9:42")
            (output / "verification.txt").write_text(
                "A real touch-and-hold opened Telegram's context menu.\n"
                "Background tap closed the menu with the original Chats controller still on top.\n",
                encoding="utf-8",
            )
        finally:
            if process.poll() is None:
                process.send_signal(signal.SIGINT)
                process.wait(timeout=20)
            simctl("status_bar", simulator, "clear")
    subprocess.run(
        ["ffprobe", "-v", "error", "-select_streams", "v:0", "-show_entries", "stream=codec_name,width,height", str(video)],
        check=True,
    )


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--simulator", required=True)
    parser.add_argument("--app", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    args.output.mkdir(parents=True, exist_ok=True)
    record(args.simulator, args.app, args.output)
