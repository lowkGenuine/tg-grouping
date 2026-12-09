# In-app notification preview for Telegram iOS

Hold a new-message banner while Telegram is open. The native context menu shows the conversation at the incoming message, using the same preview mode as a long press on a chat row. Tap the background to return to the current screen or choose **Open Chat** to navigate to the conversation. The preview keeps history reads disabled.

The patch targets Telegram iOS at `526846c6f3554a951760faa1896064ea02d211fb`. Apply it to that checkout with `python3 notification-preview/install.py /path/to/Telegram-iOS`.

The [Actions workflow](https://github.com/lowkGenuine/tg-grouping/actions/workflows/notification-preview.yml) builds the native code with Telegram's Bazel setup. Its offline simulator seeds sample messages and uses a real touch-and-hold. The `notification-long-press` artifact contains the recording and frame sheets. In the capture, the banner should settle before the hold. The chat card should enter over the current Chats tab with the incoming message visible. After touching the background, the same chat list should return without an intervening navigation transition.

This demo covers foreground banners drawn by Telegram. The sample uses a local Postbox and a simulated incoming message.
