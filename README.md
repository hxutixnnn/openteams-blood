# OpenTeams Blood for macOS

OpenTeams Blood is an unofficial Microsoft Teams client. Blood handles sessions, synchronization, the message outbox and application state. AppKit provides the window, controls, menus, text editing and accessibility. Microsoft sign-in still uses WebKit.

## Build and try

Use a Mac with Blood and the Xcode command line tools. The bundle targets macOS 13 or later. These commands build and sign a separate local copy. They leave Applications untouched.

```sh
blood build openteams_blood.main --release -o ./openteams-blood
scripts/build_app_bundle.sh --skip-build --sign-identity -
"build/OpenTeams Blood.app/Contents/MacOS/openteams-blood" --signed-out
```

The sidebar groups pinned conversations, chats and channels. The floating People, Chats and Account tabs switch the left pane while keeping the conversation in place. Open Saved Messages from Chats or Account. Open Meetings and change appearance in Account. The pencil starts a new chat. Reduce Motion skips navigation transitions and sliding selection.

Click Search or press ⌘K for local chat matches, Teams messages and people in the left pane. Use ⇧⌘F to filter the current list instead. The conversation magnifying glass finds text in the loaded chat or thread. Click the conversation title to browse files and links in loaded messages. More contains conversation actions.

For supported non-image chat files up to 10 MiB, the client uploads to the root of your OneDrive and requests signed-in read access for other known chat members. It queues a file card after all requested grants match. If sharing fails, check OneDrive before retrying. An uploaded file and partial permissions may remain.

The paperclip opens attachments, GIFs, scheduling and message importance. Each message menu includes thread replies and reactions. Below 671 points of conversation width, an open thread replaces the chat. When an inspector would leave less than 360 points for the chat, the sidebar hides temporarily. Below 700 points the window shows one destination at a time. Use Back to return to the previous screen. Right-click a chat to pin, mute or change its read state. Thread drafts and scroll positions are remembered during the session.

On macOS 26 or later with a matching or newer SDK, the window backdrop, floating tab bar, sign-in, segmented controls, conversation actions and editors use Liquid Glass. Message bubbles stay solid and follow the selected appearance. Reduce Transparency and Increase Contrast switch the custom controls to solid surfaces. Older systems and SDKs use the solid layout.

A normal launch attempts to resume your saved session. If renewal fails, the app opens Microsoft sign-in and pauses sending. Closing sign-in keeps the existing workspace offline. Choose Reconnect to try again. On restart the saved account and organization identify the local chat list, previews and message drafts. Full history and thread drafts only stay in memory. Switching accounts resets the workspace. Sign Out closes the workspace and reports if the saved login could not be removed from Keychain. Use `--signed-out` to skip automatic login. Use `--headless-render /tmp/openteams.png --theme light` to capture the signed-out content without opening a visible window. Both modes leave the saved session in place.

The [Microsoft Graph custom emoji catalog](https://learn.microsoft.com/en-us/graph/api/teamworkmessaging-list-customemojis?view=graph-rest-beta) requires `TeamworkCustomEmoji.Read`. OpenTeams skips this optional request when the returned Graph permissions exclude it. Older sessions without permission metadata can still ask Graph. If Graph refuses access, the emoji picker explains the restriction and keeps standard emoji and reactions available.

## Keyboard

| Shortcut | Action |
| --- | --- |
| ⌘F | Find in the current chat or thread. Return goes to the previous match, Shift-Return to the next |
| ⇧⌘F | Filter conversations on this Mac |
| ⌘[ / ⌘] | Back / forward |
| ⌘I | Conversation info |
| ⌘J | Latest message |
| ⌘K | Search Teams |
| ⌘N | New chat |
| ⌘L | Focus the message editor |
| Return / Shift-Return | Send / insert a line break |
| ⌘1 through ⌘9 | Jump by visible sidebar order |
| ⌥↑ / ⌥↓ | Previous / next visible conversation |
| ⇧⌥↑ / ⇧⌥↓ | Previous / next visible unread conversation |
| ⌘\\ | Toggle sidebar |
| ⇧⌘L | Switch light and dark appearance |
| Esc | Cancel editing, close a panel or leave a thread |

## Where to change a screen

- `desktop.blood` runs the main thread and schedules work. While idle, AppKit waits for an event or the next Blood deadline.
- `events.blood` maps native actions to the messages handled by `main.blood`. A new action needs an explicit mapping here.
- `view_model.blood` selects display fields. Keep session objects and service credentials out of this boundary. Edits in the message, reply and edit fields send a small update back to AppKit unless another visible change needs a full refresh.
- `native/OTApp.m` owns the window, split view and menu. `OTSidebar.m`, `OTConversation.m` and `OTInspector.m` render the chat list, conversation and destination pages. App navigation uses the sidebar. Chat tools use the right inspector. `native/openteams_mac.m` provides platform services.

## Check

The [verification report](verification/REPORT.md) maps 46 historical failures to their regression tests and formal models. Run the strict audit on macOS with sample data and a disposable build.

```sh
uv run --no-project --with z3-solver==4.13.4.0 python -B verification/audit.py --strict
```

```sh
blood check
blood lint
blood test
blood test --engine vm
```

Run the native timeline regression test on macOS. It checks scrolling and offscreen rows, switches between rooms with the same row heights, verifies button targets, and exercises thread and empty states. It also checks the compact menu and verifies that switching between glass and solid controls preserves the draft, selection and focus. All messages are synthetic.

```sh
mkdir -p build
clang -fobjc-arc -Wall -Werror -framework AppKit -framework QuartzCore -I native \
  scripts/test_conversation.m native/OTConversation.m -o build/test_conversation
build/test_conversation
```

Run the navigation test to check all inspector close actions, a full repaint with Search open, keyboard focus across material changes, compact widths, empty filters and sign-in. It uses local sample data.

```sh
mkdir -p build
clang -fobjc-arc -Wall -Werror -framework AppKit -framework QuartzCore -I native \
  scripts/test_navigation.m native/OTSidebar.m native/OTInspector.m \
  native/OTConversation.m -o build/test_navigation
build/test_navigation
```

After building the binary, run the integration scripts from the repository root on a Mac with a window session. They use mock services. The authentication script opens temporary WebKit windows and tests a disposable Keychain entry. Render checks write local PNG files.

```sh
for test in scripts/e2e_p0_*.py; do python3 "$test" || exit 1; done
```

The mock checks do not verify a real Microsoft account or live message delivery.
