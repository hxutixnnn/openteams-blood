---
name: verify-openteams
description: Recheck OpenTeams Blood chat and message identity, recovery, sync, delivery, previews, scheduling, AppKit routing and layout after changes to reducers, native bridges or data models.
---

# Verify OpenTeams Blood

Last mapped product commit `fae82c0f95dd517471132c61c192726f52233bfe`. Compare the working tree and untracked modules to that baseline. Review the mapping whenever a producer, callback, projection or decoder changes.

```sh
git diff fae82c0f95dd517471132c61c192726f52233bfe -- '*.blood' native scripts verification
PATH="$HOME/.blood/bin:$PATH" uv run --no-project --with z3-solver==4.13.4.0 python -B verification/audit.py --self-test
```

Run from the root on macOS with the SDK, an AppKit session, uv and Blood on PATH. See verification/REPORT.md for tool versions, assumptions and witnesses. Do not use a real account. All injected tests and mutations belong in temporary copies.

## Map the implementation

- P1 and domain.inc exercise main.blood on, merge_rooms, PickImage and MediaTick. Distinguish the original remote room from selected_room and the saved index. The mock POST check in audit.py follows upload permissions into messaging.WriteQueue.pump. A mismatch can address a different chat.
- P2 covers desktop.blood Timers.after and wait_ms. domain.inc also checks first and due, panel reset and active_panel in main.blood, message_row in view_model.blood, saved entries and competing controls. P5 checks src/workspace.blood start_create_meeting. P6 checks the failure branch of messaging.blood WriteQueue.pump. Bad bounds delay work, hide errors or create invalid meetings.
- P3 covers native/OTApp.m arrange and the sidebar clamp. P4 and frames.m cover native/OTConversation.m conversationFrames. P7 covers native/OTInspector.m search tab selection. P8 covers ot_app_next and desktop.read_event. navigation.m includes scripts/test_navigation.m to exercise OTApp enqueue and travel and OTSidebar roomForCommand. Watch for obscured content, incorrect history and duplicate events.
- domains.py checks slot declarations against native/openteams_mac.m, direct panel writes and main.blood Msg, local_during_recovery and native_message. identity.inc checks auth.blood changed_account and signin_interrupted. cache.inc checks cache.blood matches. Missing checks can mix workspaces or allow writes during recovery.
- sync.inc, frames.py and delivery.inc exercise main.blood on, hydrate_cache, merge_channel_rooms, replace_history and related service completions. Check teams, realtime, channels, controls, presence, people, search, actions, schedule, extras and workspace when results drift. The transcript in observations.txt records wrong targets, lost drafts and false confirmations.
- media.inc and content.inc exercise main.blood on, messaging.build_root_message_body, teams.parse_messages_json and project_threads, view_model.message_row, files, preview, links, emoji, custom_emoji, gif and media. Check for stale cards, wrong file contents or lost text.

## Interpret and maintain

1. In verification/proofs.py match the mathematical preconditions, integer ranges and step boundaries to the source. A satisfiable negation is a model witness. Replay it against the actual handler before declaring a product bug. Treat unknown or a timeout as unresolved.
2. Check offline.c response types, synthetic inputs and action reachability. A changed observation may be a fix, an unintended regression or a stale fixture. Trace the original target and compare the final row, queued job and serialized request separately. Keep the smallest differing trace.
3. Normal exit 0 reproduces evidence including known violations. Add `--strict` for exit 2 on the known violations. Other failures require investigation. Self-test must detect all eight named mutations in a separate copy and then reproduce the baseline on fresh sources. Never weaken an expected invariant to match a failure.
4. After an intended fix, keep the counterexample as a positive regression test. Change its assertion, transcript, mock POST expectations, counters, strict summary and report together as applicable. Check that reverting the fix only in a scratch copy trips its test. Rerun both Blood engines and affected native suites. Advance the mapped product commit only after matching the implementation and rechecking the evidence at that commit.
