import Foundation
import SwiftSignalKit
import TelegramCore

struct ChatGroupingGroup: Codable, Equatable {
    let id: UUID
    var title: String
    var members: Set<Int64>
    var notificationsEnabled: Bool
    var position: Int32
    // Optional so groups saved by earlier versions still decode.
    var archived: Bool? = nil
    var pinned: Bool? = nil
    var folderIds: Set<Int32>? = nil
}

// The main list and Archive share group state. Rendering and actions may arrive on different queues.
final class ChatGroupingStore {
    private final class WeakStore {
        weak var value: ChatGroupingStore?

        init(_ value: ChatGroupingStore) {
            self.value = value
        }
    }

    private static let storesLock = NSLock()
    private static var stores: [Int64: WeakStore] = [:]

    static func shared(accountId: Int64) -> ChatGroupingStore {
        self.storesLock.lock()
        defer { self.storesLock.unlock() }
        if let store = self.stores[accountId]?.value {
            return store
        }
        let store = ChatGroupingStore(accountId: accountId)
        self.stores = self.stores.filter { $0.value.value != nil }
        self.stores[accountId] = WeakStore(store)
        return store
    }

    private let lock = NSLock()
    private let storageKey: String
    private let defaults: UserDefaults?
    private var groups: [ChatGroupingGroup]
    private let folderMembers: ValuePromise<[Int32: Set<EnginePeer.Id>]>
    private var expanded = Set<UUID>()
    private var visiblePositions: [Int64: Int32] = [:]
    private var latestCloudMessageIds: [Int64: Int32] = [:]

    init(accountId: Int64, persist: Bool = true) {
        let storageKey = "ChatListGrouping.v1.\(accountId)"
        let defaults = persist ? UserDefaults.standard : nil
        self.storageKey = storageKey
        self.defaults = defaults
        let groups = defaults?.data(forKey: storageKey)
            .flatMap { try? JSONDecoder().decode([ChatGroupingGroup].self, from: $0) } ?? []
        self.groups = groups
        self.folderMembers = ValuePromise(Self.folderMembers(in: groups), ignoreRepeated: true)
    }

    func folderPeerIds(_ folderId: Int32) -> Signal<Set<EnginePeer.Id>, NoError> {
        return self.folderMembers.get()
        |> map { $0[folderId] ?? [] }
        |> distinctUntilChanged
    }

    private static func folderMembers(in groups: [ChatGroupingGroup]) -> [Int32: Set<EnginePeer.Id>] {
        var result: [Int32: Set<EnginePeer.Id>] = [:]
        for group in groups where group.archived != true {
            let members = group.members.map { EnginePeer.Id($0) }
            for folderId in group.folderIds ?? [] {
                result[folderId, default: []].formUnion(members)
            }
        }
        return result
    }

    func setFolder(_ folderId: Int32, included: Bool, for groupId: UUID) {
        self.mutate(groupId) { group in
            var folderIds = group.folderIds ?? []
            if included {
                folderIds.insert(folderId)
            } else {
                folderIds.remove(folderId)
            }
            group.folderIds = folderIds
        }
    }

    func availableGroups(excludingMembershipOf peerId: EnginePeer.Id? = nil) -> [ChatGroupingGroup] {
        self.lock.lock()
        defer { self.lock.unlock() }
        return self.groups.filter { group in
            group.archived != true && (peerId.map { !group.members.contains($0.toInt64()) } ?? true)
        }
    }

    func canGroup(_ peerIds: Set<EnginePeer.Id>) -> Bool {
        self.lock.lock()
        defer { self.lock.unlock() }
        return !peerIds.isEmpty && peerIds.allSatisfy { self.visiblePositions[$0.toInt64()] != nil }
    }

    @discardableResult
    func add(_ peerIds: Set<EnginePeer.Id>, to groupId: UUID?, title: String? = nil) -> UUID? {
        self.lock.lock()
        defer { self.lock.unlock() }
        let members = Set(peerIds.map { $0.toInt64() })
        guard !members.isEmpty, members.allSatisfy({ self.visiblePositions[$0] != nil }) else {
            return nil
        }
        let destination: UUID
        if let groupId {
            guard let index = self.groups.firstIndex(where: { $0.id == groupId && $0.archived != true }) else {
                return nil
            }
            destination = groupId
            self.groups[index].members.formUnion(members)
        } else if let title, !title.isEmpty {
            destination = UUID()
            let position = members.compactMap { self.visiblePositions[$0] }.max() ?? 0
            self.groups.append(ChatGroupingGroup(id: destination, title: title, members: members, notificationsEnabled: true, position: position))
        } else {
            return nil
        }
        for index in self.groups.indices where self.groups[index].id != destination {
            self.groups[index].members.subtract(members)
        }
        self.groups.removeAll(where: { $0.members.isEmpty })
        self.persist()
        return destination
    }

    func rename(_ id: UUID, to title: String) {
        self.mutate(id) { $0.title = title }
    }

    func setNotifications(_ id: UUID, enabled: Bool) {
        self.mutate(id) { $0.notificationsEnabled = enabled }
    }

    func setPinned(_ id: UUID, pinned: Bool) {
        self.mutate(id) { $0.pinned = pinned }
    }

    func move(_ id: UUID, archived: Bool) -> [EnginePeer.Id] {
        self.lock.lock()
        defer { self.lock.unlock() }
        guard let index = self.groups.firstIndex(where: { $0.id == id }),
              (self.groups[index].archived == true) != archived else {
            return []
        }
        self.groups[index].archived = archived
        self.expanded.remove(id)
        self.persist()
        return self.groups[index].members.map { EnginePeer.Id($0) }
    }

    func dissolve(_ id: UUID) {
        self.lock.lock()
        defer { self.lock.unlock() }
        self.groups.removeAll(where: { $0.id == id })
        self.expanded.remove(id)
        self.persist()
    }

    func toggleExpanded(_ id: UUID) {
        self.lock.lock()
        defer { self.lock.unlock() }
        if !self.expanded.insert(id).inserted {
            self.expanded.remove(id)
        }
    }

    private func mutate(_ id: UUID, _ change: (inout ChatGroupingGroup) -> Void) {
        self.lock.lock()
        defer { self.lock.unlock() }
        guard let index = self.groups.firstIndex(where: { $0.id == id }) else {
            return
        }
        change(&self.groups[index])
        self.persist()
    }

    private func persist() {
        self.folderMembers.set(Self.folderMembers(in: self.groups))
        if let defaults = self.defaults, let data = try? JSONEncoder().encode(self.groups) {
            defaults.set(data, forKey: self.storageKey)
        }
    }

    func arrange(_ entries: [ChatListNodeEntry], accountPeerId: EnginePeer.Id, archived: Bool, folderId: Int32?) -> [ChatListNodeEntry] {
        self.lock.lock()
        defer { self.lock.unlock() }
        var membership: [Int64: Int] = [:]
        for (index, group) in self.groups.enumerated() where (group.archived == true) == archived {
            if let folderId, group.folderIds?.contains(folderId) != true {
                continue
            }
            for id in group.members {
                membership[id] = index
            }
        }
        var children: [Int: [ChatListNodeEntry.PeerEntryData]] = [:]
        var root: [ChatListNodeEntry] = []
        var orderChanged = false
        let isMainList = !archived && folderId == nil
        if isMainList {
            self.visiblePositions.removeAll(keepingCapacity: true)
        }
        for entry in entries {
            guard case var .PeerEntry(peer) = entry, case let .chatList(index) = peer.index,
                  peer.promoInfo == nil, peer.peer.peerId != accountPeerId else {
                root.append(entry)
                continue
            }
            let peerId = peer.peer.peerId.toInt64()
            let groupIndex = membership[peerId]
            guard index.pinningIndex == nil || (folderId != nil && groupIndex != nil) else {
                root.append(entry)
                continue
            }
            if isMainList {
                self.visiblePositions[peerId] = index.messageIndex.timestamp
            }

            if folderId == nil, let message = peer.messages.filter({ $0.id.namespace == Namespaces.Message.Cloud }).max(by: { $0.id.id < $1.id.id }) {
                let previousId = self.latestCloudMessageIds[peerId]
                if message.id.id > (previousId ?? 0) {
                    self.latestCloudMessageIds[peerId] = message.id.id
                    if previousId != nil, message.flags.contains(.Incoming), let groupIndex,
                       self.groups[groupIndex].notificationsEnabled, peer.readState?.isMuted == false,
                       peer.readState?.isUnread == true, message.timestamp > self.groups[groupIndex].position {
                        self.groups[groupIndex].position = message.timestamp
                        orderChanged = true
                    }
                }
            }
            if let groupIndex {
                peer.isChatGroupMember = true
                children[groupIndex, default: []].append(peer)
            } else {
                root.append(entry)
            }
        }
        if orderChanged {
            self.persist()
        }

        for (groupIndex, members) in children {
            let group = self.groups[groupIndex]
            guard let last = members.last, case let .chatList(index) = last.index else {
                continue
            }
            let anchor = EngineMessage.Index(id: index.messageIndex.id, timestamp: group.position)
            root.append(.ChatGroupEntry(ChatGroupingEntry(
                group: group,
                index: .chatList(.init(pinningIndex: group.pinned == true ? UInt16(Int8.max - 1) : nil, messageIndex: anchor)),
                presentationData: last.presentationData,
                isExpanded: self.expanded.contains(group.id),
                isEditing: last.editing,
                previewPeers: members.suffix(4).reversed().map {
                    EngineChatList.GroupItem.Item(peer: $0.peer, isUnread: $0.readState?.isUnread ?? false)
                },
                latestMessage: last.messages.first,
                unreadCount: members.reduce(0) {
                    $0 + Int($1.readState?.isUnread == true ? max(1, $1.readState?.count ?? 0) : 0)
                }
            )))
        }
        guard !children.isEmpty else {
            return root
        }
        // The native list consumes lowest-to-highest order and reverses it for display.
        root.sort()
        let groupIndices = Dictionary(uniqueKeysWithValues: children.keys.map { (self.groups[$0].id, $0) })
        return root.flatMap { entry -> [ChatListNodeEntry] in
            if case let .ChatGroupEntry(header) = entry, header.isExpanded,
               let index = groupIndices[header.group.id], let members = children[index] {
                return members.map(ChatListNodeEntry.PeerEntry) + [entry]
            }
            return [entry]
        }
    }
}

public struct ChatGroupingEntry: Equatable {
    var group: ChatGroupingGroup
    var index: EngineChatList.Item.Index
    var presentationData: ChatListPresentationData
    var isExpanded: Bool
    var isEditing: Bool
    var previewPeers: [EngineChatList.GroupItem.Item]
    var latestMessage: EngineMessage?
    var unreadCount: Int

    public static func == (lhs: Self, rhs: Self) -> Bool {
        return lhs.group == rhs.group && lhs.index == rhs.index && lhs.presentationData === rhs.presentationData
            && lhs.isExpanded == rhs.isExpanded && lhs.isEditing == rhs.isEditing && lhs.unreadCount == rhs.unreadCount
            && lhs.previewPeers == rhs.previewPeers
            && lhs.latestMessage == rhs.latestMessage
    }
}
