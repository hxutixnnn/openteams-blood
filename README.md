<p align="center">
  <img src="docs/images/icon.png" width="104" height="104" alt="">
</p>

<h1 align="center">OpenTeams Blood</h1>

<p align="center">
  An unofficial Microsoft Teams client for macOS, built with AppKit and <a href="https://github.com/anomalyco/blood">Blood</a>.
</p>

<p align="center">
  <a href="#build-from-source">Build from source</a> ·
  <a href="#keyboard-shortcuts">Keyboard shortcuts</a> ·
  <a href="CONTRIBUTING.md">Contribute</a> ·
  <a href="verification/REPORT.md">Verification report</a>
</p>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/chat-dark.png">
  <img src="docs/images/chat-light.png" width="100%" alt="OpenTeams Blood with Saved Messages in the sidebar and a sample design review conversation open beside it.">
</picture>

## Keep your place in a conversation

Check **Saved Messages** without closing the chat you’re writing in. If you jump to another conversation, your draft stays with the first one.

- **Search across Teams.** Find a person, chat, or message in the sidebar. Use Find to search only the messages loaded in the current conversation.
- **Follow a thread.** Read replies beside the chat in a wide window. In a narrow window, the thread fills the chat pane.
- **Catch up on unread chats.** Pin conversations, mute busy channels, or jump straight to the next unread conversation.
- **Send later.** Open the paperclip menu to schedule a message. The menu also contains attachments, GIFs, and message importance.

## Build from source

Use an Apple silicon Mac running macOS 15 or later. Install the Xcode Command Line Tools and [Blood](https://github.com/anomalyco/blood#get-started). The build below was tested with Blood `0.0.23`.

```sh
git clone --branch feat/appkit-client https://github.com/hxutixnnn/openteams-blood.git
cd openteams-blood
export PATH="$HOME/.blood/bin:$PATH"
blood build openteams_blood.main --release -o ./openteams-blood
scripts/build_app_bundle.sh --skip-build --sign-identity -
```

This builds a locally signed app in `build/` and leaves `/Applications` untouched. The clone command selects the AppKit branch from [PR #2](https://github.com/hxutixnnn/openteams-blood/pull/2). Once that change lands on `main`, omit `--branch feat/appkit-client` to build the default branch.

To inspect the sign-in screen without resuming a saved session, run the following command.

```sh
"build/OpenTeams Blood.app/Contents/MacOS/openteams-blood" --signed-out
```

Open **OpenTeams Blood** in the **build** folder to resume a saved session. On first launch, sign in with Microsoft to load your chats.

Liquid Glass requires macOS 26 or later and a build with the macOS 26 SDK or newer. Earlier versions use solid controls. The app respects **Reduce Motion**, **Reduce Transparency**, and **Increase Contrast**.

## Keyboard shortcuts

| To do this | Press |
| --- | --- |
| Search chats, messages, and people | `⌘K` |
| Filter the local chat list | `⇧⌘F` |
| Find text in a chat or thread | `⌘F` |
| Start a chat | `⌘N` |
| Jump to a visible chat in the list or search results | `⌘1` through `⌘9` |
| Move to the previous or next unread chat | `⇧⌥↑` or `⇧⌥↓` |
| Focus the message editor | `⌘L` |
| Go back or forward | `⌘[` or `⌘]` |

<details>
<summary>More shortcuts</summary>

| To do this | Press |
| --- | --- |
| Move to the previous or next chat | `⌥↑` or `⌥↓` |
| Go to the previous or next match in Find | `Return` or `Shift-Return` |
| Send a message or insert a line break | `Return` or `Shift-Return` |
| Show conversation info, files, and links | `⌘I` |
| Jump to the latest message | `⌘J` |
| Toggle the sidebar | `⌘\` |
| Open account and status settings | `⌘,` |
| Switch between light and dark appearance | `⇧⌘L` |
| Cancel an edit, close a panel, or leave a thread | `Esc` |

</details>

## Sign-in, local data, and file sharing

OpenTeams Blood uses Keychain for your saved login. If renewal fails, sending pauses and Microsoft sign-in opens. Close the sign-in window to browse cached chats, or choose **Reconnect** to try again.

The chat list, previews, and message drafts can survive a restart. Full history and thread drafts stay in memory for the current session. Switching accounts resets the workspace. **Sign Out** reports any failure to remove the saved login.

> [!IMPORTANT]
> For supported non-image chat files up to 10 MiB, the app uploads a copy to the root of your OneDrive. It requests signed-in read access for the other known chat members. If sharing fails, check OneDrive before retrying. The file and some permissions can remain.

## Contribute

Found a bug? [Open an issue](https://github.com/hxutixnnn/openteams-blood/issues/new) with your macOS version, steps to reproduce, and what you expected. Remove private messages, account details, and tokens before sharing logs or screenshots.

The [contributor guide](CONTRIBUTING.md) maps the source files and explains how to test with sample data. The [verification report](verification/REPORT.md) pairs 46 historical failures with regression tests and describes the limits of the formal models.
