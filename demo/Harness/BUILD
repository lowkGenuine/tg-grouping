# Appended to Tests/ComposerHarness/BUILD by install_harness.py.
swift_library(
    name = "ChatGroupingHarnessLib",
    srcs = ["ChatGroupingHarness/App.swift"],
    deps = [
        ":HarnessAppContext",
        "//submodules/AccountContext",
        "//submodules/AppBundle",
        "//submodules/ChatListUI",
        "//submodules/ContextUI",
        "//submodules/Display",
        "//submodules/Postbox",
        "//submodules/SSignalKit/SwiftSignalKit",
        "//submodules/TabBarUI",
        "//submodules/TelegramCore",
        "//submodules/TelegramPresentationData",
        "//submodules/TelegramUI/Components/ContextControllerImpl",
    ],
)

ios_application(
    name = "ChatGroupingHarness",
    bundle_id = "org.telegram.ChatGroupingHarness",
    families = ["iphone"],
    infoplists = ["ChatGroupingHarness/Info.plist"],
    linkopts = ["-framework", "MediaPlayer"],
    minimum_os_version = "15.0",
    resources = [
        "//Telegram:AppStringResources",
        "//Telegram:GeneratedPresentationStrings/Resources/PresentationStrings.data",
        "//submodules/LegacyComponents:LegacyComponentsAssets",
        "//submodules/LegacyComponents:LegacyComponentsResources",
        "//submodules/TelegramUI:TelegramUIAssets",
        "//submodules/TelegramUI:TelegramUIResources",
    ],
    deps = [":ChatGroupingHarnessLib", "//Tests/Common:Main"],
)
