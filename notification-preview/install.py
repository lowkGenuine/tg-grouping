#!/usr/bin/env python3
"""Install the foreground notification preview into the pinned Telegram iOS checkout."""

import argparse
from pathlib import Path
import shutil
import subprocess


ROOT = Path(__file__).resolve().parent

SHARED_CONTEXT = {
    "presentationData": "return .single(self.currentPresentationData.with { $0 })",
    "currentAutomaticMediaDownloadSettings": "return .defaultSettings",
    "automaticMediaDownloadSettings": "return .single(self.currentAutomaticMediaDownloadSettings)",
    "callManager": "return nil",
    "currentGroupCallController": "return nil",
    "enablePreloads": "return Promise(false)",
    "activeAccountsWithInfo": "return .single((primary: nil, accounts: []))",
    "activeAccountContexts": "return .single((primary: nil, accounts: [], currentAuth: nil))",
    "mediaManager": "return self.demoMediaManager!",
    "hasGroupCallOnScreen": "return .single(false)",
    "immediateHasOngoingCall": "return false",
    "deviceContactPhoneNumbers": "return Promise(Set<String>())",
    "currentMediaInputSettings": "return Atomic(value: .defaultSettings)",
    "currentInAppNotificationSettings": "return Atomic(value: .defaultSettings)",
    "contactDataManager": "return nil",
    "peerHasInfoController": "return true",
}
ACCOUNT_CONTEXT = {
    "prefetchManager": "return nil",
    "liveLocationManager": "return nil",
    "wallpaperUploadManager": "return nil",
    "starsContext": "return nil",
    "tonContext": "return nil",
    "animatedEmojiStickers": "return .single([:])",
    "additionalAnimatedEmojiStickers": "return .single([:])",
    "premiumGiftStickers": "return .single([:])",
    "premiumGiftStickersValue": "return [:]",
    "tonGiftStickers": "return .single([:])",
    "tonGiftStickersValue": "return [:]",
    "availableReactions": "return .single(nil)",
    "availableMessageEffects": "return .single(nil)",
    "chatLocationInput": "return .peer(peerId: location.peerId!, threadId: nil)",
    "chatLocationOutgoingReadState": "return .single(nil)",
    "chatLocationUnreadCount": "return .single(0)",
    "isFrozen": "return false",
    "imageCache": "return nil",
}


def replace(path: Path, old: str, new: str) -> None:
    text = path.read_text(encoding="utf-8")
    if text.count(old) != 1:
        raise SystemExit(f"The upstream declaration changed in {path.name}: {old}")
    path.write_text(text.replace(old, new, 1), encoding="utf-8")


def install(checkout: Path, harness: bool) -> None:
    patch = ROOT / "integration.patch"
    subprocess.run(["git", "apply", "--check", str(patch)], cwd=checkout, check=True)
    subprocess.run(["git", "apply", str(patch)], cwd=checkout, check=True)
    if not harness:
        return

    package = checkout / "Tests/ComposerHarness"
    for context, replacements in [
        ("SharedAccountContext", SHARED_CONTEXT),
        ("AccountContext", ACCOUNT_CONTEXT),
    ]:
        generated = package / "AppContext" / f"Harness{context}+Generated.swift"
        for name, result in replacements.items():
            replace(generated, f'fatalError("harness: {context}.{name} is not provided")', result)

    replace(
        package / "AppContext/HarnessSharedAccountContext.swift",
        "    public var mainWindow: Window1? {\n        return nil",
        "    public var demoMediaManager: MediaManager?\n    public weak var demoWindow: Window1?\n\n"
        "    public var mainWindow: Window1? {\n        return self.demoWindow",
    )
    replace(
        checkout / "submodules/TelegramUI/Sources/MediaManager.swift",
        "    init(accountManager: AccountManager<TelegramAccountManagerTypes>, inForeground:",
        "    public init(accountManager: AccountManager<TelegramAccountManagerTypes>, inForeground:",
    )
    # Same offline chat-list setup as the repository's chat-screen-reference capture.
    chat_list = checkout / "submodules/ChatListUI/Sources/ChatListController.swift"
    replace(
        chat_list,
        "enableDebugActions: Bool, isSideList: Bool = false) {",
        "enableDebugActions: Bool, isSideList: Bool = false, enableGlobalControlPanels: Bool = true) {",
    )
    replace(
        chat_list,
        "            mediaPlayback: true,\n            liveLocationMode: .all,\n"
        "            groupCalls: groupCallPanelSource,\n            chatListNotices: chatListNotices",
        "            mediaPlayback: enableGlobalControlPanels,\n"
        "            liveLocationMode: enableGlobalControlPanels ? .all : nil,\n"
        "            groupCalls: enableGlobalControlPanels ? groupCallPanelSource : nil,\n"
        "            chatListNotices: enableGlobalControlPanels && chatListNotices",
    )
    # The app normally has AccountContextImpl. The offline fixture has the same
    # AccountContext protocol and no account phone number or country inventory.
    history = checkout / "submodules/TelegramUI/Sources/ChatHistoryListNode.swift"
    for property_name in ("availableReactions", "availableMessageEffects"):
        replace(history, f"(context as! AccountContextImpl).{property_name}", f"context.{property_name}")
    replace(
        history,
        "(context as! AccountContextImpl).countriesConfiguration",
        "((context as? AccountContextImpl)?.countriesConfiguration ?? .single(CountriesConfiguration(countries: [])))",
    )
    shutil.copytree(ROOT / "Harness", package / "NotificationPreviewHarness", ignore=shutil.ignore_patterns("BUILD"))
    with (package / "BUILD").open("a", encoding="utf-8") as build:
        build.write("\n\n" + (ROOT / "Harness/BUILD").read_text(encoding="utf-8"))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("checkout", type=Path)
    parser.add_argument("--harness", action="store_true")
    args = parser.parse_args()
    install(args.checkout.resolve(), args.harness)
