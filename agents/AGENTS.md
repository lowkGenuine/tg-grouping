# Native UI sources

| Surface | Telegram source |
| --- | --- |
| Chats and selection | `submodules/ChatListUI/Sources/ChatListController.swift`, `Sources/Node/ChatListNode.swift` |
| Edit actions | `GlassControlPanelComponent`, `GlassControlGroupComponent`, `ChatListControllerNode.swift`, `TabBarContollerNode.swift` |
| Chat rows and hierarchy | `ChatListItem.swift` and the existing chat-list row geometry |
| Group header | `ChatListItem`, `ChatListItemNode`, `AnimatedAvatarSetNode`, native chat-list theme and unread badge |
| Group picker and actions | `ActionSheetController`, `ActionSheetButtonItem`, and the chat list’s anchored `ContextController` for long press |
| Group name | `AlertScreen`, `AlertInputFieldComponent`, `QuickReplyNameAlertController` as a reference |

Verify each UI decision against the source in the checkout. If a necessary visual building block is absent, post the gap in the current chat before designing it. Use the same feature source for the account integration and the simulator recording. For animation review, follow the upstream `AGENTS.md` and inspect timestamped frames of expansion, collapse and movement after a new message.
