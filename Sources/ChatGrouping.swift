import Foundation
import TelegramCore

struct ChatGroupingGroup: Codable, Equatable {
    let id: UUID
    var title: String
    var members: Set<Int64>
    var notificationsEnabled: Bool
    var position: Int32
}

// Each root chat-list node owns one store. Rendering and UI actions may arrive on different queues.
final class ChatGroupingStore {
    private let lock = NSLock()
    private let storageKey: String
    private let defaults: UserDefaults?
    private var groups: [ChatGroupingGroup]
    private var expanded = Set<UUID>()
    private var visiblePositions: [Int64: Int32] = [:]
    private var latestCloudMessageIds: [Int64: Int32] = [:]

    init(accountId: Int64, persist: Bool = true) {
        let storageKey = "ChatListGrouping.v1.\(accountId)"
        let defaults = persist ? UserDefaults.standard : nil
        self.storageKey = storageKey
        self.defaults = defaults
        self.groups = defaults?.data(forKey: storageKey)
            .flatMap { try? JSONDecoder().decode([ChatGroupingGroup].self, from: $0) } ?? []
    }

    func availableGroups() -> [ChatGroupingGroup] {
        self.lock.lock()
        defer { self.lock.unlock() }
        return self.groups
    }

    func canGroup(_ peerIds: Set<EnginePeer.Id>) -> Bool {
        self.lock.lock()
        defer { self.lock.unlock() }
        return peerIds.count >= 2 && peerIds.allSatisfy { self.visiblePositions[$0.toInt64()] != nil }
    }

    @discardableResult
    func add(_ peerIds: Set<EnginePeer.Id>, to groupId: UUID?, title: String? = nil) -> UUID? {
        self.lock.lock()
        defer { self.lock.unlock() }
        let members = Set(peerIds.map { $0.toInt64() }.filter { self.visiblePositions[$0] != nil })
        guard !members.isEmpty else {
            return nil
        }
        let destination: UUID
        if let groupId {
            guard let index = self.groups.firstIndex(where: { $0.id == groupId }) else {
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
        if let defaults = self.defaults, let data = try? JSONEncoder().encode(self.groups) {
            defaults.set(data, forKey: self.storageKey)
        }
    }

    func arrange(_ entries: [ChatListNodeEntry], accountPeerId: EnginePeer.Id) -> [ChatListNodeEntry] {
        self.lock.lock()
        defer { self.lock.unlock() }
        var membership: [Int64: Int] = [:]
        for (index, group) in self.groups.enumerated() {
            for id in group.members {
                membership[id] = index
            }
        }
        var children: [Int: [ChatListNodeEntry.PeerEntryData]] = [:]
        var root: [ChatListNodeEntry] = []
        var orderChanged = false
        self.visiblePositions.removeAll(keepingCapacity: true)
        for entry in entries {
            guard case var .PeerEntry(peer) = entry, case let .chatList(index) = peer.index,
                  index.pinningIndex == nil, peer.promoInfo == nil, peer.peer.peerId != accountPeerId else {
                root.append(entry)
                continue
            }
            let peerId = peer.peer.peerId.toInt64()
            self.visiblePositions[peerId] = index.messageIndex.timestamp

            if let message = peer.messages.filter({ $0.id.namespace == Namespaces.Message.Cloud }).max(by: { $0.id.id < $1.id.id }) {
                let previousId = self.latestCloudMessageIds[peerId]
                if message.id.id > (previousId ?? 0) {
                    self.latestCloudMessageIds[peerId] = message.id.id
                    if previousId != nil, message.flags.contains(.Incoming), let groupIndex = membership[peerId],
                       self.groups[groupIndex].notificationsEnabled, peer.readState?.isMuted == false,
                       peer.readState?.isUnread == true, message.timestamp > self.groups[groupIndex].position {
                        self.groups[groupIndex].position = message.timestamp
                        orderChanged = true
                    }
                }
            }
            if let groupIndex = membership[peerId] {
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
                index: .chatList(.init(pinningIndex: nil, messageIndex: anchor)),
                presentationData: last.presentationData,
                isExpanded: self.expanded.contains(group.id),
                isEditing: last.editing,
                previewPeers: members.suffix(4).reversed().map {
                    EngineChatList.GroupItem.Item(peer: $0.peer, isUnread: $0.readState?.isUnread ?? false)
                },
                latestMessage: last.messages.first,
                unreadCount: members.reduce(0) { $0 + Int($1.readState?.count ?? 0) }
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
