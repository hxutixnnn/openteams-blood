# OpenTeams Blood verification of the 46 audit findings

**The original wrong-chat replays now stay in the initiating chat.** With four distinct rooms, the old implementation misdirected 72 of 96 simulated image deliveries. The repaired implementation misdirected zero. The test covers all 24 orderings from each of four starting rooms. It measures a constructed test domain, not real-world incident frequency.

[Product snapshot](https://github.com/hxutixnnn/openteams-blood/tree/1a4ec243e2e81135eb30c0c4269bc7e9e6ae24a9) · [Original audit and witnesses](https://github.com/hxutixnnn/openteams-blood/blob/987d7d4e0df94e91bfda2aba3510c23e8f1eb8ab/verification/REPORT.md) · [Draft PR #2](https://github.com/hxutixnnn/openteams-blood/pull/2)

## What the evidence establishes

**Model the Domain.** A chat's server ID, its local row number and its position on screen have different lifetimes. Accepted work carries its own target. A single busy worker cannot take ownership of a second operation. A message without a server ID can retain a draft until the server acknowledges the original.

**Prove It Works.** The four new proof files contain 38 checks covering the 46 findings, with shared rules for related cases. The eight existing checks cover the old index theorem and baseline properties of timers, layout, meetings, retry limits, tabs and event delivery. Z3 found the negation of each of the 46 claims unsatisfiable under its stated assumptions. A deliberately broken alternative to each produced a counterexample. A solver timeout, unknown result or unexpected control result fails the run.

The checks are manually written models of individual decisions. The implementation is checked separately. There is no machine-checked equivalence between the models and compiled Blood or AppKit. A model over every valid integer index can be stronger than a replay and still omit real event sequences. Treat both layers as necessary.

The original audit was replayed at `987d7d4` before changing the assertions. The new harness checks actual reducer outcomes, mock requests and all 40 lines of `verification/observations.txt`. It also exercises real AppKit views with synthetic data. Eight deliberate source mutations in a scratch copy triggered eight named failures. The fresh copy passed 21 audit tests. The test for image routing inspects the queued job, and a separate replay parses the captured image permissions, conversation ID and scheduled text.

The current harness adds a 22nd audit test for lookup feedback. It covers an unavailable result, a rejected request, a service error, a retry and a late response after the user changes the query. A separate delivery warning must survive these transitions.

## Finding map

R refers to `proof_routes.py`, D to `proof_delivery.py`, S to `proof_sync.py` and M to `proof_media.py`. The replay column identifies files under `verification/` unless a different path is given. O numbers identify lines of the current transcript.

| ID | Behavior after the fix | Model and replay |
|---|---|---|
| 01 | Resolve the original image chat after a refresh. A missing or ambiguous target cannot redirect the job. | R01, R01b · domain.inc, O22, captured requests |
| 02 | Attach a preview only to the requesting chat and the URL still in its composer. | M02 · media.inc |
| 03 | Undo requires the original conversation and message. | D03/04 · O16, O20–21 |
| 04 | Edit finds the original message after a reorder. A missing target leaves the edit available. | D03/04 · O15, O35 |
| 05 | Retry changes failed jobs only for the chosen chat and local message. | D05 · O28–29 |
| 06 | Translation follows both remote IDs. | R01, R06 · O39 |
| 07 | A replaced message cannot inherit the previous URL card. | M07 · media.inc |
| 08 | A competing preview cannot rename the file being loaded. | M08 · media.inc |
| 09 | Schedule text follows its chat through switches. A later draft survives an earlier acknowledgement. | R09 · O25, captured request |
| 10 | A second request cannot overwrite an accepted new chat title. | R10/12/13 · O10 |
| 11 | Leave removes the accepted chat even after refresh. | R01, R11 · O37 |
| 12 | A refused Delete cannot turn a successful Rename into removal. | R10/12/13 · O36 |
| 13 | A second tab deletion cannot clear the active tab target. | R10/12/13 · O8–9 |
| 14 | Busy scheduling preserves input and rows and explains how to retry. | R09, R14/28 · O24 |
| 15 | Keep the channel draft until a successful matching post. Refuse competing work visibly. | S1 · O18–19, delivery.inc |
| 16 | Reject mutations on pending messages. Retain the reply for resubmission after acknowledgement. | D16 · O26–27 |
| 17 | Preserve pending and failed roots across a history replacement. | D17 · O32–33 |
| 18 | A failed request start moves the corresponding row to failed. | D18 · O34 |
| 19 | Undo cancels an outstanding delayed Delete. A Delete already in flight blocks Undo until resolved. | D19 · O16, O30–31 |
| 20 | Move a local parent’s reply draft to its confirmed key once. | D20 · O38 |
| 21 | Hydrate channel identity before merging, avoiding a second room. | S2 · O13 |
| 22 | Transfer the cached draft in either refresh order. | S2, S3 · O13–14 |
| 23 | Transfer pin and mute with the channel. | S3 · O12 |
| 24 | A malformed chat page cannot empty the existing list. | S4 · O11 |
| 25 | A malformed history page cannot empty loaded messages. | S4 · O17 |
| 26 | Store the remote message ID for Saved. | R26/27 · domain.inc |
| 27 | Unsave uses the chat as well as the message ID. | R26/27 · domain.inc |
| 28 | A busy worker cannot create a false pin. | R14/28 · domain.inc |
| 29 | Repeated realtime envelopes increment unread once per observed key in a workspace. | S5 · O1–2 |
| 30 | An older read receipt cannot clear a newer arrival. | S6 · O3 |
| 31 | A failed Mark Read keeps unread and reports failure. | S7 · O4 |
| 32 | Keep the confirmed availability instead of replacing it with stale presence. | S8 · O5 |
| 33 | Keep the confirmed status note. | S8 · O6 |
| 34 | A failed location update keeps the previous location. | S8 · O7 |
| 35 | Report failed Keychain removal separately from signing out locally. | S9 · O40 |
| 36 | Start a chat file upload using the session’s Graph token. Queue the card only after matching read grants. | R01, R36 · O23, offline.c, files.blood |
| 37 | Preserve a matching custom shortcode in messages and replies when a standard name collides. | M37 · media.inc |
| 38 | A refused custom reaction cannot change the local flag. | M38 · content.inc |
| 39 | Plain text bypasses HTML cleanup. Angle brackets, indentation and all 216 three-character samples survive. | M39 · content.inc |
| 40 | Distinguish GIF and image labels and destinations. | M40 · content.inc |
| 41 | Keep reply attachment names and URLs through projection. Render files inside the narrow thread too. | M41 · content.inc, scripts/test_conversation.m |
| 42 | Suppress disabled preview metadata. | M42 · content.inc |
| 43 | Keep balanced closing parentheses and the destination of labeled HTML links. | M43 · content.inc |
| 44 | Resolve a message link to its loaded target after selecting the chat. | M44 · content.inc |
| 45 | Conversation shortcuts follow visible chat results. Clicking and pressing the first shortcut both select room 4 in the fixture. | R45 · navigation.m |
| 46 | Back restores each search query and tab. The two fixtures recover Jordan, then Plan. | R46 · navigation.m |

## Proof boundaries and remaining risks

- R01 starts with an empty prefix. For every scanned row, zero hits give no index, one hit gives a matching index and two or more reject. The model treats early rejection as permanent. R01b applies the invariant after reordering. P1 still explains why the old positional rule failed. D03/04 bounds the scan to four message slots. D17 assumes fresh local IDs. D19 assumes at most one outstanding Delete per target. R45 assumes chat results have IDs. R46 models two retained searches in a 64-entry stack, with both rooms still available.
- S2 and S3 assume a valid channel key and a refresh containing that channel. S4 assumes the parser correctly classifies the response. S5 retains observed message keys in memory until workspace reset. A long session can grow that set. S7 models a single read completion. S9 checks the reported native result, without proving what remains on disk. Controls and custom reactions are checked at request acceptance.
- Chat files up to 10 MiB use the signed-in user's OneDrive root, request rename on conflict and request signed-in read access for the known other members without invitation email. The client compares canonical sorted recipient IDs to distinct read grants. It rejects partial success, missing, duplicate or unexpected users and wrong roles. This assumes a current membership list, valid identifiers and a supported work or school drive. A failed share can leave a file or permissions on the drive. No rollback or service-side deletion is assumed. See Microsoft’s [upload](https://learn.microsoft.com/en-us/graph/api/driveitem-put-content?view=graph-rest-1.0), [conflict behavior](https://learn.microsoft.com/en-us/graph/api/resources/driveitem?view=graph-rest-1.0) and [invitation response](https://learn.microsoft.com/en-us/graph/api/driveitem-invite?view=graph-rest-1.0) documentation.
- Media models treat parsed fields as opaque values. Tests exercise representative wire formats. Custom names require a loaded catalog and stay as shortcode text. Inline rendering of a custom glyph by Teams is unverified. Deep links cover loaded messages. These checks cannot establish network delivery, arbitrary HTML behavior, every restart or interleaving, or production Microsoft permissions.

## Reproduce on macOS

From the feature branch with the macOS SDK, AppKit session, Blood and uv available, run the following commands. The solver dependency may need downloading.

```sh
export PATH="$HOME/.blood/bin:$PATH"
export BLOOD_NO_VERDICT_CACHE=1
blood check
blood lint
blood test --engine vm
blood test --engine native
uv run --no-project --with z3-solver==4.13.4.0 python -B verification/audit.py --strict --self-test
```

A zero exit means the models, controls, fixtures and transcript match. Any failure requires investigation before updating expectations. The README has the native build and integration commands. Both engines passed 18 tests each. Both native suites and all 11 local integration suites passed. A release build and an ad hoc signed application bundle passed local signature verification. No live Teams send, real file upload, live installation or notarization was performed.
