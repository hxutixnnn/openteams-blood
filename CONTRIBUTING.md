# Contributing to OpenTeams Blood

Start with the [source build](README.md#build-from-source). Run the commands below from the repository root. Use sample conversations for tests and screenshots.

## Find the code

When you press a key or click a button, AppKit sends an action to Blood. Blood updates the workspace and returns the fields the window needs to draw.

| If you need to change | Start here |
| --- | --- |
| Window layout, navigation history, or shortcuts | [OTApp.m](native/OTApp.m) |
| Chat list, sidebar tabs, or filters | [OTSidebar.m](native/OTSidebar.m) |
| Message bubbles, threads, or the editor | [OTConversation.m](native/OTConversation.m) |
| Search, account settings, and conversation tools | [OTInspector.m](native/OTInspector.m) |
| Native action decoding and state changes | [events.blood](events.blood) and [main.blood](main.blood) |
| Fields sent to AppKit | [view_model.blood](view_model.blood) |
| Event loop and timers | [desktop.blood](desktop.blood) |
| Chat history, synchronization, and outgoing messages | [teams.blood](teams.blood) and [messaging.blood](messaging.blood) |
| Microsoft sign-in and platform services | [auth.blood](auth.blood) and [openteams_mac.m](native/openteams_mac.m) |

Keep credentials and session objects out of the view model. For an asynchronous change, test what happens when a refresh reorders the chats before a request finishes. The result must reach the original chat or stop with an explanation.

## Check a change

Run the compiler and both test engines. Disable the verdict cache to run every selected test again.

```sh
export PATH="$HOME/.blood/bin:$PATH"
export BLOOD_NO_VERDICT_CACHE=1
blood check
blood lint
blood test --engine vm
blood test --engine native
```

### Test the native window

Use a logged-in macOS desktop session. These tests create AppKit views with sample data. They do not require a Teams account.

The conversation suite covers scrolling, message reuse, editing, thread attachments, keyboard focus, and accessibility settings.

```sh
mkdir -p build
clang -fobjc-arc -Wall -Werror -framework AppKit -framework QuartzCore -I native \
	scripts/test_conversation.m native/OTConversation.m -o build/test_conversation
build/test_conversation
```

The navigation suite covers sidebar destinations, search results, compact windows, sign-in, and recovery.

```sh
mkdir -p build
clang -fobjc-arc -Wall -Werror -framework AppKit -framework QuartzCore -I native \
	scripts/test_navigation.m native/OTSidebar.m native/OTInspector.m \
	native/OTConversation.m -o build/test_navigation
build/test_navigation
```

### Test the service integrations

Rebuild the executable after changing Blood or Objective-C code. The scripts use local mock services. The authentication test opens temporary WebKit windows and uses a disposable Keychain entry. Some scripts write PNG files in the working directory.

```sh
blood build openteams_blood.main --release -o ./openteams-blood
for test in scripts/e2e_p0_*.py; do
	python3 "$test" || exit 1
done
```

These checks exercise the client. They cannot confirm live delivery or permissions in a Microsoft tenant.

### Recheck the formal models

Install [uv](https://docs.astral.sh/uv/getting-started/installation/) and run the strict audit. The first run can download Z3. The audit uses temporary copies for the offline replays and deliberate code changes.

```sh
uv run --no-project --with z3-solver==4.13.4.0 python -B verification/audit.py --strict
```

Read the [verification report](verification/REPORT.md) for the assumptions behind each model. Investigate a failed replay before you update its expected output. Add a regression test for the smallest sequence that reproduces a new bug.

## Check a visual change

To capture sign-in without opening a visible window or resuming a saved session, use the app bundle from the source build.

```sh
"build/OpenTeams Blood.app/Contents/MacOS/openteams-blood" --headless-render build/sign-in.png --theme light
```

For signed-in layouts, the [sample workspace](scripts/render_workspace.m) renders twelve PNGs with fictional chats and contacts. It uses the same AppKit views as the app and needs no account.

```sh
mkdir -p build
clang -fobjc-arc -Wall -Werror -framework AppKit -framework QuartzCore -I native \
    scripts/render_workspace.m native/OTSidebar.m native/OTInspector.m \
    native/OTConversation.m -o build/render_workspace
build/render_workspace build/previews
```

Check both appearances and include the window width in your report. The previews show an inactive window with gray window buttons. Round buttons such as Back use a solid background in offline renders. Check the colors, hover symbols, click targets and glass effects in a running window.

Hide the sidebar before entering full screen. Back should use the left margin as soon as the window expands and stay there through a theme change. When you leave full screen, Back should clear the green button as soon as it appears. Repeat with the sidebar visible and hide it after entering full screen. Also try starting with a window that already fills the screen.

Open Saved Messages with a 270-point sidebar. Enter and leave full screen without changing the sidebar width. The heading should recenter when the window buttons hide and clear the green button when they return. Repeat with an offline banner. Reconnect should line up with the window buttons with the sidebar open or closed.

In a wide window, toggle the sidebar. The chat title, Find and Close thread should stay level with the window buttons. In a compact window, return to Chats and check that Search and the filters keep their side margins throughout the transition.

In a compact Chats window, check the gap between the sidebar and the window edge. It should stay 5 points wide around all four corners. Scroll the list and open Account. The scroll bar should stay inside the outline and stop just above the tabs. Repeat with **Show scroll bars** set to **Always**.

- Below 700 points, the window shows one destination at a time.
- Below 671 points of conversation width, a thread replaces the chat.
- If an inspector leaves less than 360 points for the chat, the sidebar hides.

Check the solid controls with **Reduce Transparency** or **Increase Contrast**. Check transitions with **Reduce Motion** enabled.

## Report a problem

Include the macOS version, `blood --version`, the steps to reproduce, and the actual and expected results. Use a sample account name. Omit tokens, real messages, company URLs, and account identifiers.

If custom emoji are missing, check whether Microsoft allows the [custom emoji catalog](https://learn.microsoft.com/en-us/graph/api/teamworkmessaging-list-customemojis?view=graph-rest-beta). The app skips the optional request when the returned permissions exclude `TeamworkCustomEmoji.Read`. Standard emoji and reactions remain available.
