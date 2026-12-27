fn probe_room(n: u64, key: str) -> teams.Room {
    let room = teams.Room {
        id: n, remote_id: key.clone(), title: key.clone(), initials: "D", topic: "", kind: .Direct, avatar_rgb: 0
        unread: 0, messages: Vec.new<teams.Message>(), messages_loaded: true
    }
    room.messages.push(teams.Message {
        id: 1, remote_id: "10${n}", sender: "You", initials: "Y", time: "now", body: "body-${key}"
        from_me: true, likes: 0, liked_by_me: false, replies: Vec.new<teams.Reply>()
    })
    move room
}

fn probe_state(a: str, b: str) -> State {
    let s = empty_state()
    s.auth_ctrl = auth.AuthController { tier: .Live, session: .Some(auth.TeamsSession {
        csa_base: "https://teams.cloud.microsoft/api/csa/amer", csa_token: "fake", directory_token: "fake", account_id: "demo", messaging_token: "fake", messaging_base: "https://example.invalid"
    }) }
    s.rooms.push(probe_room(1, a))
    s.rooms.push(probe_room(2, b))
    s.next_room_id = 3
    move s
}

fn probe_event(mut s: State, move e: Msg) needs { auth.MacNative, std.sys.Env, std.sys.Fs } {
    let _ = on(mut s, move e, Timers {})
}

fn delivery_cases() -> u8 needs { auth.MacNative, std.sys.Env, std.sys.Fs, std.sys.Stdio } {
    let s = probe_state("A", "B")
    probe_event(mut s, .DeleteMsg(1))
    probe_event(mut s, .SyncTick)
    probe_event(mut s, .SyncTick)
    probe_event(mut s, .SelectRoom(2))
    let undo_visible = view_json(s).contains("\"show_undo\":true")
    auth.write_line("undo visible in B=${undo_visible}")
    probe_event(mut s, .UndoDeleteMsg)
    if undo_visible || s.outbox.jobs.len() != 1 || s.outbox.jobs[0].chat_id != "A" ||
       s.rooms[0].messages[0].body != "body-B" || s.status_banner.is_empty() { return 70u8 }
    auth.write_line("Wrong-chat undo stopped, B now=${s.rooms[0].messages[0].body}")

    let m = probe_state("A", "B")
    probe_event(mut m, .PickImage)
    probe_event(mut m, .MediaTick)
    probe_event(mut m, .SyncTick)
    probe_event(mut m, .SyncTick)
    probe_event(mut m, .MediaTick)
    probe_event(mut m, .MediaTick)
    if m.outbox.jobs.is_empty() { auth.write_line("image failure ${m.status_banner}")
        return 1u8 }
    auth.write_line("image intended A selected=${m.rooms[m.selected_room].remote_id} queued=${m.outbox.jobs[0].chat_id}")

    probe_event(mut m, .WriteTick)
    if m.outbox.jobs[0].chat_id != "A" { return 60u8 }
    let files_test = probe_state("A","B")
    files_test.auth_ctrl.session = .Some(auth.TeamsSession {account_id:"aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa",graph_token:"synthetic"})
    files_test.rooms[0].member_mris.push("8:orgid:bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb")
    probe_event(mut files_test, .PickFile)
    if files_test.file_sync.phase != .Upload { return 61u8 }
    probe_event(mut files_test, .FileTick)
    if files_test.file_sync.phase != .Invite { return 62u8 }
    let swapped = Vec.new<teams.Room>()
    swapped.push(probe_room(2,"B"))
    swapped.push(probe_room(1,"A"))
    merge_rooms(mut files_test, move swapped)
    probe_event(mut files_test, .FileTick)
    if files_test.outbox.jobs.len() != 1 || files_test.outbox.jobs[0].chat_id != "A" || !files_test.outbox.jobs[0].files_json.contains("sample.txt") { return 63u8 }
    auth.write_line("text file: ${files_test.status_banner}")

    let d = probe_state("A","B")
    d.scheduled_drafts.push(schedule.Draft { id:"77", chat_id:"A", client_id:"7", send_at_ms:4102444800123i64, content:"scheduled" })
    probe_event(mut d, .ToggleSchedulePanel)
    probe_event(mut d, .ScheduleDraftFieldChange("new draft"))
    probe_event(mut d, .CreateScheduledDraft(3600000i64))
    probe_event(mut d, .DeleteScheduledDraft("77"))
    let list = d.sched_sync.pending == .List
    if !list || d.schedule_field.value != "new draft" || d.scheduled_drafts.len() != 1 || d.status_banner.is_empty() { return 64u8 }
    auth.write_line("busy schedule list still pending=${list} field length=${d.schedule_field.value.len()} drafts remaining=${d.scheduled_drafts.len()}")

    let y = probe_state("A","B")
    probe_event(mut y, .ToggleSchedulePanel)
    probe_event(mut y, .ScheduleTick)
    probe_event(mut y, .ScheduleDraftFieldChange("draft for A"))
    probe_event(mut y, .SelectRoom(2))
    probe_event(mut y, .ToggleSchedulePanel)
    probe_event(mut y, .ScheduleTick)
    if !y.schedule_field.value.is_empty() { return 65u8 }
    probe_event(mut y, .CreateScheduledDraft(3600000i64))
    if y.sched_sync.pending != .Idle { return 66u8 }
    probe_event(mut y, .SelectRoom(1))
    if y.schedule_field.value != "draft for A" { return 67u8 }
    auth.write_line("Scheduled text stays with A")
    probe_event(mut y, .CreateScheduledDraft(3600000i64))

    probe_event(mut y, .ScheduleDraftFieldChange("newer text"))
    probe_event(mut y, .ScheduleTick)
    if y.schedule_field.value != "newer text" { return 68u8 }

    let p = probe_state("A","B")
    p.composer.set("original")
    probe_event(mut p, .SendMessage)
    probe_event(mut p, .StartEdit(200))
    if p.editing_msg_id.is_some() || p.status_banner.is_empty() { return 81u8 }
    probe_event(mut p, .EditFieldChange("changed"))
    probe_event(mut p, .CommitEdit)
    probe_event(mut p, .React(200, "heart"))
    probe_event(mut p, .OpenThread(200))
    probe_event(mut p, .ThreadComposerChange("reply"))
    probe_event(mut p, .SendThreadReply)
    probe_event(mut p, .DeleteMsg(200))
    if p.outbox.jobs.len() != 1 || p.outbox.jobs[0].text != "original" || p.rooms[0].messages[1].body != "original" ||
       p.rooms[0].messages[1].deleted || !p.rooms[0].messages[1].reactions.is_empty() ||
       !p.rooms[0].messages[1].replies.is_empty() || p.thread_composer.value != "reply" || p.status_banner.is_empty() { return 71u8 }
    auth.write_line("Pending edit, reaction, reply and deletion refused. Reply draft kept.")

    probe_event(mut p, .WriteTick)
    probe_event(mut p, .WriteTick)
    if p.rooms[0].messages[1].remote_id != "777" || !p.outbox.jobs.is_empty() || p.thread_composer.value != "reply" { return 72u8 }
    probe_event(mut p, .SendThreadReply)
    if p.outbox.jobs.len() != 1 || p.outbox.jobs[0].parent_remote_id != "777" || p.outbox.jobs[0].text != "reply" { return 73u8 }
    auth.write_line("Resubmitted reply targets accepted root 777.")
    let r = probe_state("fail","fail-b")
    probe_event(mut r, .React(1, "heart"))
    probe_event(mut r, .WriteTick)
    probe_event(mut r, .WriteTick)
    probe_event(mut r, .SelectRoom(2))
    probe_event(mut r, .React(1, "heart"))
    probe_event(mut r, .WriteTick)
    probe_event(mut r, .WriteTick)
    auth.write_line("reaction failures A=${r.outbox.jobs[0].failed} B=${r.outbox.jobs[1].failed}")
    probe_event(mut r, .RetryFailed(1))
    if !r.outbox.jobs[0].failed || r.outbox.jobs[1].failed || r.rooms[0].messages[0].delivery_state != 2u8 ||
        r.rooms[1].messages[0].delivery_state != 1u8 { return 74u8 }
    auth.write_line("Retry B left A failed.")
    let u = probe_state("delay","B")
    probe_event(mut u, .DeleteMsg(1))
    probe_event(mut u, .WriteTick)
    probe_event(mut u, .UndoDeleteMsg)
    if !u.rooms[0].messages[0].deleted || u.status_banner.is_empty() { return 82u8 }
    probe_event(mut u, .WriteTick)
    if u.outbox.jobs[0].attempts != 1 { return 83u8 }
    probe_event(mut u, .UndoDeleteMsg)
    probe_event(mut u, .WriteTick)
    probe_event(mut u, .WriteTick)
    if !u.outbox.jobs.is_empty() || u.rooms[0].messages[0].deleted || u.rooms[0].messages[0].body != "body-delay" { return 75u8 }
    auth.write_line("Undo replaced delayed Delete and completed.")
    auth.MacNative.sleep_ms(2050u32)
    probe_event(mut u, .WriteTick)
    probe_event(mut u, .WriteTick)
    if !u.outbox.jobs.is_empty() || u.rooms[0].messages[0].deleted { return 76u8 }
    auth.write_line("After backoff no stale Delete remained.")

    let c = probe_state("A","B")
    c.composer.set("for A")
    probe_event(mut c, .SendMessage)
    probe_event(mut c, .WriteTick)
    probe_event(mut c, .SelectRoom(2))
    probe_event(mut c, .WriteTick)
    auth.write_line("switch during send: selected=${c.rooms[c.selected_room].remote_id} A new ID=${c.rooms[0].messages[1].remote_id} B count=${c.rooms[1].messages.len()}")

    let f = probe_state("fail","B")
    f.composer.set("for fail")
    probe_event(mut f, .SendMessage)
    probe_event(mut f, .WriteTick)
    probe_event(mut f, .SelectRoom(2))
    probe_event(mut f, .SelectRoom(1))
    probe_event(mut f, .SyncTick)
    probe_event(mut f, .WriteTick)
    if !f.outbox.jobs[0].failed || f.rooms[0].messages.len() != 2 || f.rooms[0].messages[1].body != "for fail" ||
        f.rooms[0].messages[1].delivery_state != 2u8 || f.rooms[0].messages[0].delivery_state != 0u8 { return 77u8 }
    auth.write_line("Failed send survived history replacement beside refreshed row.")

    let incoming = probe_room(3,"other").messages.clone()
    incoming[0].id = 200
    replace_history(mut f,0,move incoming)
    if f.rooms[0].messages.len() != 2 || f.rooms[0].messages[0].id == 200 ||
       f.rooms[0].messages[1].id != 200 || f.rooms[0].messages[1].delivery_state != 2u8 { return 87u8 }

    let channel = probe_state("channel","B")
    channel.rooms[0].team_id = "t"
    channel.rooms[0].channel_id = "channel"
    channel.chan_sync.pending = .Posts
    probe_event(mut channel,.OpenThread(1))
    probe_event(mut channel,.ThreadComposerChange("later"))
    probe_event(mut channel,.SendThreadReply)
    if channel.thread_composer.value != "later" || !channel.rooms[0].messages[0].replies.is_empty() ||
       channel.status_banner.is_empty() || channel.chan_sync.pending != .Posts { return 88u8 }

    let n = probe_state("no-start","B")
    n.composer.set("local failure")
    probe_event(mut n, .SendMessage)
    probe_event(mut n, .WriteTick)
    if !n.outbox.jobs[0].failed || n.outbox.has_pending() || n.rooms[0].messages[1].delivery_state != 2u8 ||
        n.status_banner.is_empty() { return 78u8 }
    auth.write_line("HTTP startup failure marked row failed and showed error.")

    let e = probe_state("A","B")
    probe_event(mut e, .SelectRoom(1))
    probe_event(mut e, .StartEdit(1))
    probe_event(mut e, .EditFieldChange("edited A-101"))
    probe_event(mut e, .SyncTick)
    probe_event(mut e, .CommitEdit)
    if !e.outbox.jobs.is_empty() || e.edit_field.value != "edited A-101" || e.status_banner.is_empty() ||
       e.rooms[0].messages[0].remote_id != "103" || e.rooms[0].messages[0].body != "newer" { return 79u8 }
    auth.write_line("Edit A-101 stopped when missing. Draft kept and A-103 unchanged.")
    let a = probe_state("A","B")
    probe_event(mut a, .RenameFieldChange("renamed"))
    probe_event(mut a, .ConfirmRenameGroup)
    if !a.action_sync.pending { return 20u8 }
    probe_event(mut a, .DeleteCurrentChat)
    if a.pending_delete_room.is_some() || a.status_banner.is_empty() { return 69u8 }
    probe_event(mut a, .ActionsTick)
    if a.rooms.len() != 2 { return 70u8 }
    auth.write_line("Rename then busy delete, after rename left ${a.rooms.len()} first ${a.rooms[0].remote_id}")

    let b = probe_state("A","B")
    probe_event(mut b, .LeaveGroup)
    if !b.action_sync.pending { return 21u8 }
    probe_event(mut b, .SyncTick)
    probe_event(mut b, .SyncTick)
    probe_event(mut b, .ActionsTick)
    if b.rooms.len() != 1 || b.rooms[0].remote_id != "B" { return 71u8 }
    auth.write_line("Leave A then reorder, after success left ${b.rooms.len()} first ${b.rooms[0].remote_id}")

    let w = probe_state("A","B")
    w.composer.set("parent")
    probe_event(mut w, .SendMessage)
    probe_event(mut w, .OpenThread(200))
    probe_event(mut w, .ThreadComposerChange("my reply"))
    probe_event(mut w, .CloseThread)
    probe_event(mut w, .WriteTick)
    probe_event(mut w, .WriteTick)
    probe_event(mut w, .OpenThread(200))
    if parent_key(w,200) != "777" || !w.reply_drafts.is_empty() || w.thread_composer.value != "my reply" { return 80u8 }
    auth.write_line("Accepted parent 777 restored local draft once.")
    let x = probe_state("A","B")
    probe_event(mut x, .TranslateMsg(1))
    if x.extras_sync.pending != .Translate { return 22u8 }
    probe_event(mut x, .SyncTick)
    probe_event(mut x, .SyncTick)
    probe_event(mut x, .ExtrasTick)
    if !x.rooms[0].messages[0].translated_body.is_empty() || x.rooms[1].messages[0].translated_body != "translation of A" { return 72u8 }
    auth.write_line("Translation follows A, B unchanged")
    let ctrl = auth.AuthController {live_mode: true, tier: .Live}
    ctrl.sign_out()
    if ctrl.tier != .SignedOut || ctrl.session.is_some() || !ctrl.status_detail.contains("Could not remove") { return 55u8 }
    auth.write_line("Simulated removal failed, status ${ctrl.status_detail}")
    return 0u8
}

pub fn main() -> u8 {
    provide { std.sys.Host, auth.MacNative } {
        let result = sync_cases()
        if result != 0u8 { return result }
        delivery_cases()
    }
}
