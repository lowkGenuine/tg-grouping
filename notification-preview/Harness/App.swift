import AccountContext
import ChatListUI
import ChatMessageNotificationItem
import ContextControllerImpl
import ContextUI
import Display
import HarnessAppContext
import NavigationBarNode
import Postbox
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import TelegramUI
import UIKit

@main
public final class NotificationPreviewAppDelegate: NSObject, UIApplicationDelegate {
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
    var keyboardWindow: UIWindow? { nil }
    var keyboardView: UIView? { nil }
    var isApplicationInForeground: Bool { self.scene?.activationState != .background }
}

@objc(NotificationPreviewSceneDelegate)
public final class SceneDelegate: NSObject, UIWindowSceneDelegate {
    public var window: UIWindow?
    private var displayWindow: Window1?
    private var statusBarHost: DemoStatusBarHost?
    private var accountLoad: Disposable?
    private var messageLoad = MetaDisposable()
    private var messageTimer: Foundation.Timer?
    private let temporaryDirectory = URL(fileURLWithPath: NSTemporaryDirectory())

    public func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene else {
            return
        }
        let (window, hostView) = nativeWindowHostView()
        window.windowScene = scene
        let statusBarHost = DemoStatusBarHost()
        statusBarHost.scene = scene
        let displayWindow = Window1(hostView: hostView, statusBarHost: statusBarHost)
        self.window = window
        self.displayWindow = displayWindow
        self.statusBarHost = statusBarHost
        window.makeKeyAndVisible()

        defaultNavigationBarImpl = { NavigationBarNode(presentationData: $0) }
        makeContextControllerImpl = { context, presentationData, configuration, recognizer, gesture, legacy, disableScreenshots, hideReactionPanelTail in
            return ContextControllerImpl(
                context: context, presentationData: presentationData, configuration: configuration,
                recognizer: recognizer, gesture: gesture, workaroundUseLegacyImplementation: legacy,
                disableScreenshots: disableScreenshots, hideReactionPanelTail: hideReactionPanelTail
            )
        }
        makeContextControllerActionsStackNodeImpl = { context, getController, requestDismiss, requestUpdate in
            return ContextControllerActionsStackNodeImpl(
                context: context, getController: getController, requestDismiss: requestDismiss, requestUpdate: requestUpdate
            )
        }
        makeContextControllerActionsListStackItemImpl = { id, items, reactionItems, previewReaction, tip, tipSignal, dismissed in
            return ContextControllerActionsListStackItem(
                id: id, items: items, reactionItems: reactionItems, previewReaction: previewReaction, tip: tip,
                tipSignal: tipSignal, dismissed: dismissed
            )
        }

        TempBox.initializeShared(basePath: NSTemporaryDirectory(), processType: "notification-preview", launchSpecificId: Int64.random(in: 1 ... Int64.max))
        let load = HarnessAccount.make()
        |> mapToSignal { harness in
            return harness.account.postbox.transaction { transaction -> HarnessAccount in
                DemoMessages.seed(transaction, ownPeerId: harness.account.peerId)
                return harness
            }
        }
        self.accountLoad = (load |> deliverOnMainQueue).start(next: { [weak self, weak displayWindow] harness in
            guard let self, let displayWindow else {
                return
            }
            let context = HarnessAccountContext(account: harness, settings: HarnessSettings())
            guard let sharedContext = context.sharedContext as? HarnessSharedAccountContext else {
                return
            }
            sharedContext.demoWindow = displayWindow
            sharedContext.demoMediaManager = MediaManagerImpl(
                accountManager: sharedContext.accountManager,
                inForeground: sharedContext.applicationBindings.applicationInForeground,
                presentationData: sharedContext.presentationData
            )
            let presentationData = sharedContext.currentPresentationData.with { $0 }
            let navigation = NavigationController(mode: .automaticMasterDetail, theme: NavigationControllerTheme(presentationTheme: presentationData.theme))
            navigation.statusBarHost = displayWindow.statusBarHost
            let chats = ChatListControllerImpl(
                context: context, location: .chatList(groupId: .root), controlsHistoryPreload: false,
                hideNetworkActivityStatus: true, enableDebugActions: false, enableGlobalControlPanels: false
            )
            let notifications = NotificationContainerController(context: context)
            navigation.globalOverlayControllersUpdated = { [weak navigation, weak notifications] in
                notifications?.updateIsTemporaryHidden(navigation?.globalOverlayControllers.contains(where: { $0 is ContextController }) ?? false)
            }
            navigation.setViewControllers([chats], animated: false)
            displayWindow.viewController = navigation
            displayWindow.topLevelOverlayControllers = [notifications]
            self.writeEvent("ready")
            self.listen(context: context, navigation: navigation, notifications: notifications, chats: chats)
        })
    }

    private func listen(
        context: HarnessAccountContext, navigation: NavigationController,
        notifications: NotificationContainerController, chats: ChatListControllerImpl
    ) {
        let command = self.temporaryDirectory.appendingPathComponent("incoming-message")
        self.messageTimer = Foundation.Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self, weak navigation, weak notifications, weak chats] _ in
            guard let self, let navigation, let notifications, let chats,
                  FileManager.default.fileExists(atPath: command.path) else {
                return
            }
            try? FileManager.default.removeItem(at: command)
            let messageId = MessageId(peerId: DemoMessages.senderId, namespace: Namespaces.Message.Cloud, id: 3)
            let load = context.account.postbox.transaction { transaction -> Message? in
                DemoMessages.insert(transaction, id: messageId, authorId: DemoMessages.senderId, age: 0, text: "The final frames are ready.", incoming: true)
                transaction.resetIncomingReadStates([DemoMessages.senderId: [
                    Namespaces.Message.Cloud: .idBased(maxIncomingReadId: 2, maxOutgoingReadId: 2, maxKnownId: 3, count: 1, markedUnread: false)
                ]])
                return transaction.getMessage(messageId)
            }
            self.messageLoad.set((load |> deliverOnMainQueue).start(next: { [weak self] message in
                guard let self, let message else {
                    return
                }
                let presentationData = context.sharedContext.currentPresentationData.with { $0 }
                let location: ChatLocation = .peer(id: DemoMessages.senderId)
                let openChat: () -> Void = { [weak navigation] in
                    navigation?.pushViewController(ChatControllerImpl(context: context, chatLocation: location), animated: true)
                }
                notifications.enqueue(ChatMessageNotificationItem(
                    context: context, strings: presentationData.strings, dateTimeFormat: presentationData.dateTimeFormat,
                    nameDisplayOrder: presentationData.nameDisplayOrder, messages: [message], threadData: nil,
                    tapAction: {
                        openChat()
                        return false
                    },
                    expandAction: { _ in openChat() },
                    previewAction: { [weak self, weak navigation, weak chats] source, gesture, dismissed in
                        guard let self, let navigation, let chats, navigation.topViewController === chats else {
                            return false
                        }
                        let presented = presentChatNotificationPreview(
                            context: context, navigationController: navigation, chatLocation: location,
                            messageId: messageId, sourceNode: source, gesture: gesture,
                            openChat: { openChat() },
                            dismissed: {
                                dismissed()
                                self.writeEvent(navigation.topViewController === chats ? "same-screen" : "screen-changed")
                            }
                        )
                        if presented {
                            self.writeEvent("preview")
                        }
                        return presented
                    }
                ))
                self.writeEvent("banner")
            }))
        }
    }

    private func writeEvent(_ name: String) {
        let file = self.temporaryDirectory.appendingPathComponent(name)
        try? Data().write(to: file)
    }
}

private enum DemoMessages {
    static func peerId(_ id: Int64) -> PeerId {
        return PeerId(namespace: Namespaces.Peer.CloudUser, id: ._internalFromInt64Value(id))
    }

    static let senderId = DemoMessages.peerId(101)

    static func seed(_ transaction: Transaction, ownPeerId: PeerId) {
        for group in [PeerGroupId.root, .group(1)] {
            for hole in transaction.allChatListHoles(groupId: group) {
                transaction.replaceChatListHole(groupId: group, index: hole.index, hole: nil)
            }
        }
        let peers = [
            (peerId(100), "Amelia", "Stone", "See you at ten."),
            (senderId, "Maya", "Chen", "I uploaded the cover options."),
            (peerId(102), "Leo", "Martin", "The first draft is ready."),
            (peerId(103), "Nina", "Park", "I will send the references.")
        ]
        for (index, peer) in peers.enumerated() {
            addUser(transaction, id: peer.0, firstName: peer.1, lastName: peer.2)
            transaction.updatePeerChatListInclusion(peer.0, inclusion: .ifHasMessagesOrOneOf(groupId: .root, pinningIndex: nil, minTimestamp: nil))
            insert(transaction, id: MessageId(peerId: peer.0, namespace: Namespaces.Message.Cloud, id: 1), authorId: peer.0, age: 180 + Int32(index) * 60, text: peer.3, incoming: true)
        }
        addUser(transaction, id: ownPeerId, firstName: "Alex", lastName: nil)
        insert(transaction, id: MessageId(peerId: senderId, namespace: Namespaces.Message.Cloud, id: 2), authorId: ownPeerId, age: 120, text: "Perfect, send the final version here.", incoming: false)
        for peer in peers {
            transaction.resetIncomingReadStates([peer.0: [
                Namespaces.Message.Cloud: .idBased(maxIncomingReadId: 2, maxOutgoingReadId: 2, maxKnownId: 2, count: 0, markedUnread: false)
            ]])
        }
    }

    static func addUser(_ transaction: Transaction, id: PeerId, firstName: String, lastName: String?) {
        let user = TelegramUser(id: id, accessHash: nil, firstName: firstName, lastName: lastName, username: nil, phone: nil, photo: [], botInfo: nil, restrictionInfo: nil, flags: [], emojiStatus: nil, usernames: [], storiesHidden: nil, nameColor: nil, backgroundEmojiId: nil, profileColor: nil, profileBackgroundEmojiId: nil, subscriberCount: nil, verificationIconFileId: nil)
        transaction.updatePeersInternal([user], update: { _, updated in updated })
    }

    static func insert(_ transaction: Transaction, id: MessageId, authorId: PeerId, age: Int32, text: String, incoming: Bool) {
        let timestamp = Int32(Date().timeIntervalSince1970) - age
        let message = StoreMessage(id: .Id(id), customStableId: nil, globallyUniqueId: nil, groupingKey: nil, threadId: nil, timestamp: timestamp, flags: incoming ? [.Incoming] : [], tags: [], globalTags: [], localTags: [], forwardInfo: nil, authorId: authorId, text: text, attributes: [], media: [])
        let _ = transaction.addMessages([message], location: .UpperHistoryBlock)
    }
}
