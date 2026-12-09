import UIKit
import AppBundle
import ChatListUI
import Display
import HarnessAppContext
import Postbox
import SwiftSignalKit
import TabBarUI
import TelegramCore
import TelegramPresentationData

@objc(Application)
public final class Application: UIApplication {}

@objc(AppDelegate)
public final class AppDelegate: NSObject, UIApplicationDelegate {
    public func application(
        _ application: UIApplication,
        configurationForConnecting session: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: "Default", sessionRole: session.role)
        configuration.delegateClass = SceneDelegate.self
        return configuration
    }
}

private final class DemoStatusBarHost: StatusBarHost {
    weak var scene: UIWindowScene?
    var statusBarFrame: CGRect { self.scene?.statusBarManager?.statusBarFrame ?? .zero }
    var keyboardWindow: UIWindow? {
        UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows).first { $0.classForCoder.description().contains("TextEffects") }
    }
    var keyboardView: UIView? { self.keyboardWindow?.subviews.first }
    var isApplicationInForeground: Bool { self.scene?.activationState != .background }
}

private final class DemoInactiveTab: ViewController {
    private let inactiveReady = Promise<Bool>()

    // Keep Chats selected while showing the original Telegram tab bar.
    override var ready: Promise<Bool> { self.inactiveReady }

    init(title: String, iconName: String) {
        super.init(navigationBarPresentationData: nil)
        let icon = UIImage(bundleImageName: iconName)
        self.tabBarItem.title = title
        self.tabBarItem.image = icon
        self.tabBarItem.selectedImage = icon
    }

    required init(coder: NSCoder) {
        fatalError("DemoInactiveTab must be created programmatically")
    }
}

@objc(SceneDelegate)
public final class SceneDelegate: NSObject, UIWindowSceneDelegate {
    public var window: UIWindow?
    private var displayWindow: Window1?
    private var statusBarHost: DemoStatusBarHost?
    private var accountLoad: Disposable?
    private var messageTimer: Foundation.Timer?

    public func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene else {
            return
        }
        let (window, hostView) = nativeWindowHostView()
        window.windowScene = scene
        window.overrideUserInterfaceStyle = .light
        hostView.containerView.backgroundColor = .white
        let statusBarHost = DemoStatusBarHost()
        statusBarHost.scene = scene
        let displayWindow = Window1(hostView: hostView, statusBarHost: statusBarHost)
        self.window = window
        self.displayWindow = displayWindow
        self.statusBarHost = statusBarHost
        window.makeKeyAndVisible()

        TempBox.initializeShared(basePath: NSTemporaryDirectory(), processType: "chat-grouping", launchSpecificId: Int64.random(in: 1 ... Int64.max))
        let load = HarnessAccount.make()
        |> mapToSignal { harness in
            return harness.account.postbox.transaction { transaction in
                DemoChats.seed(transaction, ownPeerId: harness.account.peerId)
            }
            |> mapToSignal { _ in
                return TelegramEngine(account: harness.account).peers.updateChatListFiltersInteractively { _ in
                    return [.allChats, DemoChats.workFolder]
                }
                |> map { _ in harness }
            }
        }
        self.accountLoad = (load |> deliverOnMainQueue).start(next: { [weak self, weak displayWindow] harness in
            guard let self, let displayWindow else {
                return
            }
            let context = HarnessAccountContext(account: harness, settings: HarnessSettings())
            (context.sharedContext as? HarnessSharedAccountContext)?.demoWindow = displayWindow
            let presentationData = context.sharedContext.currentPresentationData.with { $0 }
            let navigation = NavigationController(mode: .automaticMasterDetail, theme: NavigationControllerTheme(presentationTheme: presentationData.theme))
            let chats = ChatListControllerImpl(
                context: context,
                location: .chatList(groupId: .root),
                controlsHistoryPreload: false,
                hideNetworkActivityStatus: true,
                enableDebugActions: false,
                enableGlobalControlPanels: false
            )
            let tabs = TabBarControllerImpl(theme: presentationData.theme, strings: presentationData.strings)
            tabs.navigationPresentation = .master
            let strings = presentationData.strings
            let contacts = DemoInactiveTab(title: strings.Contacts_Title, iconName: "Chat List/Tabs/IconContacts")
            let calls = DemoInactiveTab(title: strings.Calls_TabTitle, iconName: "Chat List/Tabs/IconCalls")
            let settings = DemoInactiveTab(title: strings.Settings_Title, iconName: "Chat List/Tabs/IconSettings")
            tabs.setControllers([contacts, calls, chats, settings], selectedIndex: 2)
            navigation.setViewControllers([tabs], animated: false)
            displayWindow.viewController = navigation
            self.listenForDemoMessages(harness.account)
        })
    }

    private func listenForDemoMessages(_ account: Account) {
        let command = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("grouping-incoming.txt")
        self.messageTimer = Foundation.Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true, block: { _ in
            guard let text = try? String(contentsOf: command, encoding: .utf8), let step = Int32(text), step == 2 || step == 3 else {
                return
            }
            try? FileManager.default.removeItem(at: command)
            let _ = account.postbox.transaction { transaction in
                let peerId = DemoChats.peerId(101)
                let timestamp = Int32(Date().timeIntervalSince1970)
                DemoChats.insert(transaction, id: step, peerId: peerId, timestamp: timestamp,
                                 text: step == 2 ? "Sent the first review notes" : "Final frames are ready")
                transaction.resetIncomingReadStates([peerId: [
                    Namespaces.Message.Cloud: .idBased(maxIncomingReadId: 1, maxOutgoingReadId: 1, maxKnownId: step, count: step - 1, markedUnread: false)
                ]])
            }.startStandalone()
        })
    }
}

private enum DemoChats {
    static func peerId(_ id: Int64) -> PeerId {
        return PeerId(namespace: Namespaces.Peer.CloudUser, id: ._internalFromInt64Value(id))
    }

    static var workFolder: ChatListFilter {
        var includePeers = ChatListFilterIncludePeers()
        let workChatIds: [Int64] = [101, 102, 103]
        for id in workChatIds {
            _ = includePeers.addPeer(self.peerId(id))
        }
        return .filter(
            id: 2,
            title: ChatFolderTitle(text: "Work", entities: [], enableAnimations: true),
            emoticon: nil,
            data: ChatListFilterData(
                isShared: false,
                hasSharedLinks: false,
                categories: [],
                excludeMuted: false,
                excludeRead: false,
                excludeArchived: true,
                includePeers: includePeers,
                excludePeers: [],
                color: nil
            )
        )
    }

    static func seed(_ transaction: Transaction, ownPeerId: PeerId) {
        transaction.updatePreferencesEntry(key: PreferencesKeys.appConfiguration, { entry in
            var configuration = entry?.get(AppConfiguration.self) ?? .defaultValue
            var data: [String: JSON] = [:]
            if case let .dictionary(values)? = configuration.data {
                data = values
            }
            data["stories_posting"] = .string("enabled")
            configuration.data = .dictionary(data)
            return PreferencesEntry(configuration)
        })
        for group in [PeerGroupId.root, .group(1)] {
            for hole in transaction.allChatListHoles(groupId: group) {
                transaction.replaceChatListHole(groupId: group, index: hole.index, hole: nil)
            }
        }
        let chats: [(Int64, String, String, String)] = [
            (100, "Amelia", "Stone", "See you at 10"),
            (101, "Maya", "Chen", "I uploaded the cover options"),
            (102, "Leo", "Martin", "The first draft is ready"),
            (103, "Nina", "Park", "I will send the references"),
            (104, "Max", "Diaz", "That timing works for me"),
            (105, "Iris", "Shaw", "Thanks for the update. I’ll share it before the end of the day."),
            (106, "Evan", "Reed", "The files are ready whenever you have time to take a look."),
            (107, "Sofia", "Bell", "I moved tomorrow’s meeting to the afternoon."),
            (108, "Noah", "Kim", "I added the address and the details to the invite.")
        ]
        let now = Int32(Date().timeIntervalSince1970)
        for (index, chat) in chats.enumerated() {
            let id = self.peerId(chat.0)
            let user = TelegramUser(id: id, accessHash: nil, firstName: chat.1, lastName: chat.2, username: nil, phone: nil, photo: [], botInfo: nil, restrictionInfo: nil, flags: [], emojiStatus: nil, usernames: [], storiesHidden: nil, nameColor: nil, backgroundEmojiId: nil, profileColor: nil, profileBackgroundEmojiId: nil, subscriberCount: nil, verificationIconFileId: nil)
            transaction.updatePeersInternal([user], update: { _, updated in updated })
            transaction.updatePeerChatListInclusion(id, inclusion: .ifHasMessagesOrOneOf(groupId: .root, pinningIndex: nil, minTimestamp: nil))
            self.insert(transaction, id: 1, peerId: id, timestamp: now - 60 * Int32(index + 1), text: chat.3)
            transaction.resetIncomingReadStates([id: [
                Namespaces.Message.Cloud: .idBased(maxIncomingReadId: 1, maxOutgoingReadId: 1, maxKnownId: 1, count: 0, markedUnread: false)
            ]])
        }
        let own = TelegramUser(id: ownPeerId, accessHash: nil, firstName: "Alex", lastName: nil, username: nil, phone: nil, photo: [], botInfo: nil, restrictionInfo: nil, flags: [], emojiStatus: nil, usernames: [], storiesHidden: nil, nameColor: nil, backgroundEmojiId: nil, profileColor: nil, profileBackgroundEmojiId: nil, subscriberCount: nil, verificationIconFileId: nil)
        transaction.updatePeersInternal([own], update: { _, updated in updated })
    }

    static func insert(_ transaction: Transaction, id: Int32, peerId: PeerId, timestamp: Int32, text: String) {
        let message = StoreMessage(id: .Id(MessageId(peerId: peerId, namespace: Namespaces.Message.Cloud, id: id)), customStableId: nil, globallyUniqueId: nil, groupingKey: nil, threadId: nil, timestamp: timestamp, flags: [.Incoming], tags: [], globalTags: [], localTags: [], forwardInfo: nil, authorId: peerId, text: text, attributes: [], media: [])
        let _ = transaction.addMessages([message], location: .UpperHistoryBlock)
    }
}
