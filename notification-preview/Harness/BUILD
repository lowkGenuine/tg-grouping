swift_library(
    name = "NotificationPreviewHarnessLib",
    srcs = ["NotificationPreviewHarness/App.swift"],
    deps = [
        ":HarnessAppContext",
        "//submodules/AccountContext",
        "//submodules/ChatListUI",
        "//submodules/ContextUI",
        "//submodules/Display",
        "//submodules/Postbox",
        "//submodules/SSignalKit/SwiftSignalKit",
        "//submodules/TelegramCore",
        "//submodules/TelegramPresentationData",
        "//submodules/TelegramUI",
        "//submodules/TelegramUI/Components/Chat/ChatMessageNotificationItem",
        "//submodules/TelegramUI/Components/ContextControllerImpl",
        "//submodules/TelegramUI/Components/NavigationBarNode",
    ],
)

ios_application(
    name = "NotificationPreviewHarness",
    bundle_id = "org.telegram.NotificationPreviewHarness",
    families = ["iphone"],
    infoplists = ["NotificationPreviewHarness/Info.plist"],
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
    deps = [":NotificationPreviewHarnessLib"],
)
