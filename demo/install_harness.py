#!/usr/bin/env python3
"""Install the offline simulator host alongside Telegram's other test apps."""

import argparse
from pathlib import Path
import shutil


def replace_required(source: str, original: str, replacement: str, description: str) -> str:
    if source.count(original) != 1:
        raise SystemExit(f"The upstream harness changed {description}.")
    return source.replace(original, replacement, 1)


def install_context_behaviours(path: Path, protocol: str, behaviours: dict[str, str]) -> None:
    source = path.read_text(encoding="utf-8")
    for property_name, expression in behaviours.items():
        name = f"{protocol}.{property_name}"
        trap = f'fatalError("harness: {name} is not provided")'
        source = replace_required(source, trap, f"return {expression}", name)
    path.write_text(source, encoding="utf-8")


def configure_offline_chat_list(checkout: Path) -> None:
    controller = checkout / "submodules/ChatListUI/Sources/ChatListController.swift"
    source = controller.read_text(encoding="utf-8")
    source = replace_required(
        source,
        "enableDebugActions: Bool, isSideList: Bool = false) {",
        "enableDebugActions: Bool, isSideList: Bool = false, isOfflineDemo: Bool = false) {",
        "the chat-list initializer",
    )
    source = replace_required(
        source,
        "    private let hideNetworkActivityStatus: Bool\n",
        "    private let hideNetworkActivityStatus: Bool\n    fileprivate let isOfflineDemo: Bool\n",
        "the offline chat-list setting",
    )
    source = replace_required(
        source,
        "        self.hideNetworkActivityStatus = hideNetworkActivityStatus\n",
        "        self.hideNetworkActivityStatus = hideNetworkActivityStatus\n        self.isOfflineDemo = isOfflineDemo\n",
        "the offline chat-list setting assignment",
    )
    # Keep header controls in sync with edit mode while leaving network activity hidden.
    source = replace_required(
        source,
        """            if !hideNetworkActivityStatus {
                self.titleDisposable = combineLatest(queue: .mainQueue(),
                    networkState,""",
        """            if !hideNetworkActivityStatus || parentController.isOfflineDemo {
                let headerNetworkState: Signal<AccountNetworkState, NoError> = hideNetworkActivityStatus
                    ? .single(.online(proxy: nil))
                    : networkState
                self.titleDisposable = combineLatest(queue: .mainQueue(),
                    headerNetworkState,""",
        "the chat-list header subscription",
    )
    # The offline account has no player, live locations or server notices.
    # The capture app opts out of these panels while using the native chat list.
    source = replace_required(
        source,
        """            mediaPlayback: true,
            liveLocationMode: .all,
            groupCalls: groupCallPanelSource,
            chatListNotices: chatListNotices""",
        """            mediaPlayback: !isOfflineDemo,
            liveLocationMode: isOfflineDemo ? nil : .all,
            groupCalls: isOfflineDemo ? nil : groupCallPanelSource,
            chatListNotices: !isOfflineDemo && chatListNotices""",
        "the chat-list control-panel setup",
    )
    controller.write_text(source, encoding="utf-8")


def install(checkout: Path) -> None:
    project = Path(__file__).resolve().parent
    package = checkout / "Tests/ComposerHarness"
    context = package / "AppContext"
    shared = context / "HarnessSharedAccountContext.swift"
    install_context_behaviours(context / "HarnessSharedAccountContext+Generated.swift", "SharedAccountContext", {
        "presentationData": ".single(self.currentPresentationData.with { $0 })",
        "automaticMediaDownloadSettings": ".single(.defaultSettings)",
        "callManager": "nil",
        "enablePreloads": "Promise(false)",
        "currentGroupCallController": "nil",
        "activeAccountsWithInfo": ".single((primary: nil, accounts: []))",
        "activeAccountContexts": ".single((primary: nil, accounts: [], currentAuth: nil))",
    })
    install_context_behaviours(context / "HarnessAccountContext+Generated.swift", "AccountContext", {
        # The chat list prepares a greeting sticker when its display node loads.
        "prefetchManager": "nil",
        "isFrozen": "false",
    })
    configure_offline_chat_list(checkout)

    # This Bazel package already has access to Postbox for its offline fixtures.
    harness = project / "Harness"
    shutil.copytree(harness, package / "ChatGroupingHarness", ignore=shutil.ignore_patterns("BUILD"))
    build = package / "BUILD"
    with build.open("a", encoding="utf-8") as file:
        file.write("\n\n" + (harness / "BUILD").read_text(encoding="utf-8"))
    # Keep the host window in the native scene. The chat list presents through the window host.
    source = shared.read_text(encoding="utf-8")
    original = "public var mainWindow: Window1? {\n        return nil"
    source = replace_required(
        source, original,
        """public weak var demoWindow: Window1?
    public var demoMakeChatListController: ((AccountContext, ChatListControllerLocation, Bool, Bool, Bool, Bool, Bool) -> ChatListController)?

    public var mainWindow: Window1? {
        return self.demoWindow""",
        "the window stub",
    )
    shared.write_text(source, encoding="utf-8")
    generated_context = context / "HarnessSharedAccountContext+Generated.swift"
    source = generated_context.read_text(encoding="utf-8")
    source = replace_required(
        source,
        'fatalError("harness: SharedAccountContext.makeChatListController is not provided")',
        """guard let makeController = self.demoMakeChatListController else {
            fatalError("harness: SharedAccountContext.makeChatListController is not provided")
        }
        return makeController(context, location, controlsHistoryPreload, hideNetworkActivityStatus, previewing, enableDebugActions, isSideList)""",
        "the Archive screen factory",
    )
    generated_context.write_text(source, encoding="utf-8")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("checkout", type=Path)
    install(parser.parse_args().checkout.resolve())
