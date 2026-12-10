# Telegram iOS Chat Groups

Read `AGENTS.md` and `CLAUDE.md` in the upstream Telegram checkout before editing the integration. The native `ChatListController`, its `ChatListNode`, and the Bazel build are the source of truth.

- Start from the existing repository. Reuse its view, layout, theme, fonts, assets, strings, accessibility, and animation code. Follow the exact call sites in `agents/AGENTS.md`.
- When the necessary UI primitive, asset, or interaction pattern cannot be found, report the gap to the requester in this chat and include the paths searched. Get direction before adding a new visual primitive.
- Run the native simulator on macOS and review the recorded frames for clipping, layout jumps, and unfinished transitions. Keep demo fixtures and input automation in the capture target.

## Communication and completion

- Give the reader full credit for their intelligence. Speak plainly and include the context they need to understand or use the result.
- Deliver the work once the checks needed to confirm it are complete. Repeat a check only when a change or new evidence makes it relevant.
