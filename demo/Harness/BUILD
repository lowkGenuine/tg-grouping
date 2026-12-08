load("@build_bazel_rules_apple//apple:ios.bzl", "ios_application")
load("@build_bazel_rules_swift//swift:swift.bzl", "swift_library")

swift_library(
    name = "ChatGroupingHarnessLib",
    srcs = ["App.swift"],
    deps = [
        "//Tests/ComposerHarness:HarnessAppContext",
        "//submodules/AccountContext",
        "//submodules/ChatListUI",
        "//submodules/Display",
        "//submodules/Postbox",
        "//submodules/SSignalKit/SwiftSignalKit",
        "//submodules/TabBarUI",
        "//submodules/TelegramCore",
        "//submodules/TelegramPresentationData",
    ],
)

ios_application(
    name = "ChatGroupingHarness",
    bundle_id = "org.telegram.ChatGroupingHarness",
    families = ["iphone"],
    infoplists = ["Info.plist"],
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
