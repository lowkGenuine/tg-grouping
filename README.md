# Chat Groups for Telegram iOS

Keep related chats together in the main chat list. Select two chats under **Edit** at the top and tap **Group** beside **Archive** in the bottom action bar.

## What it does

- Name a new group or add the selected chats to an existing one.
- Tap a group to expand or collapse its chats. The entries use the native chat row and use the existing chat-row avatar-side inset inside the group.
- While editing, tap a group to rename it, change its notification setting, or return its chats to the main list.
- A new unread incoming message from an unmuted member can move a group up when the group has notifications enabled. A muted group keeps its sort position and updates its unread count.

## Try it in Telegram iOS

Apply the integration to the Telegram iOS source tree and build the app through Telegram's standard Bazel flow. The Actions workflow pins an upstream revision for reproducibility.

```sh
python3 demo/install.py /path/to/Telegram-iOS
```

| Piece | Path |
| --- | --- |
| Group membership, ordering, and persistence | `Sources/ChatGrouping.swift` |
| Native group row and name prompt | `Sources/ChatGroupingUI.swift` |
| Chat list, selection controls, and English strings | `integration.patch` |
| Offline simulator host with the native Chats tab and Telegram tab bar | `demo/Harness/` |
| Recording and encoding | `demo/record.py` |
| UI development guidance | `AGENTS.md`, `agents/AGENTS.md` |

This prototype groups unpinned chats in the main list. Each chat belongs to one group. Groups are stored per account on the device. Expansion resets on reopening, and the group notification setting controls position in the chat list. The simulator uses a disposable, offline Telegram Postbox with sample conversations.

## Video

[Native chat list and Showtime workflow](https://github.com/lowkGenuine/tg-grouping/actions/workflows/native-demo.yml). A successful recording uploads the MP4, native capture, action journal, and verification files as the `chat-grouping-simulator` artifact.

Presentation reference [Voice Message Transcript and AI Summary](https://github.com/patsoooo/telegram-voice-transcription). Video compositor [Showtime](https://github.com/mishanaer/showtime).
