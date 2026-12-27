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
    auth.write_line("delete=${s.outbox.jobs[0].chat_id} undo=${s.outbox.jobs[1].chat_id} B now=${s.rooms[0].messages[0].body}")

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
    let files_test = probe_state("A","B")
    probe_event(mut files_test, .PickFile)
    auth.write_line("text file: ${files_test.status_banner}")

    let d = probe_state("A","B")
    d.scheduled_drafts.push(schedule.Draft { id:"77", chat_id:"A", client_id:"7", send_at_ms:4102444800123i64, content:"scheduled" })
    probe_event(mut d, .ToggleSchedulePanel)
    probe_event(mut d, .ScheduleDraftFieldChange("new draft"))
    probe_event(mut d, .CreateScheduledDraft(3600000i64))
    probe_event(mut d, .DeleteScheduledDraft("77"))
    let list = d.sched_sync.pending == .List
    auth.write_line("busy schedule list still pending=${list} field length=${d.schedule_field.value.len()} drafts remaining=${d.scheduled_drafts.len()}")

    let y = probe_state("A","B")
    probe_event(mut y, .ToggleSchedulePanel)
    probe_event(mut y, .ScheduleTick)
    probe_event(mut y, .ScheduleDraftFieldChange("draft for A"))
    probe_event(mut y, .SelectRoom(2))
    probe_event(mut y, .ToggleSchedulePanel)
    probe_event(mut y, .ScheduleTick)
    auth.write_line("scheduled text after switching to B: ${y.schedule_field.value}")
    probe_event(mut y, .CreateScheduledDraft(3600000i64))

    let p = probe_state("A","B")
    p.composer.set("original")
    probe_event(mut p, .SendMessage)
    probe_event(mut p, .StartEdit(200))
    probe_event(mut p, .EditFieldChange("changed"))
    probe_event(mut p, .CommitEdit)
    probe_event(mut p, .React(200, "heart"))
    probe_event(mut p, .OpenThread(200))
    probe_event(mut p, .ThreadComposerChange("reply"))
    probe_event(mut p, .SendThreadReply)
    probe_event(mut p, .DeleteMsg(200))
    auth.write_line("pending edit react reply delete jobs=${p.outbox.jobs.len()} text=${p.outbox.jobs[0].text} deleted=${p.rooms[0].messages[1].deleted} reactions=${p.rooms[0].messages[1].reactions.len()} reply state=${p.rooms[0].messages[1].replies[0].delivery_state}")

    probe_event(mut p, .WriteTick)
    probe_event(mut p, .WriteTick)
    auth.write_line("pending after original acknowledged: root remote=${p.rooms[0].messages[1].remote_id} deleted=${p.rooms[0].messages[1].deleted} reply state=${p.rooms[0].messages[1].replies[0].delivery_state} jobs=${p.outbox.jobs.len()}")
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
    auth.write_line("retry B failures A=${r.outbox.jobs[0].failed} B=${r.outbox.jobs[1].failed} A card=${r.rooms[0].messages[0].delivery_state}")
    let u = probe_state("delay","B")
    probe_event(mut u, .DeleteMsg(1))
    probe_event(mut u, .WriteTick)
    probe_event(mut u, .WriteTick)
    probe_event(mut u, .UndoDeleteMsg)
    probe_event(mut u, .WriteTick)
    probe_event(mut u, .WriteTick)
    let older = u.outbox.jobs[0].kind == .DeleteMsg
    auth.write_line("503 delete then successful undo: remaining delete=${older} attempts=${u.outbox.jobs[0].attempts} visible deleted=${u.rooms[0].messages[0].deleted}")
    auth.MacNative.sleep_ms(2050u32)
    probe_event(mut u, .WriteTick)
    probe_event(mut u, .WriteTick)
    auth.write_line("delete retried successfully jobs=${u.outbox.jobs.len()} visible deleted=${u.rooms[0].messages[0].deleted}")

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
    auth.write_line("history replaced on return: job failed=${f.outbox.jobs[0].failed} count=${f.rooms[0].messages.len()} only row state=${f.rooms[0].messages[0].delivery_state}")

    let n = probe_state("no-start","B")
    n.composer.set("local failure")
    probe_event(mut n, .SendMessage)
    probe_event(mut n, .WriteTick)
    auth.write_line("start failure: job failed=${n.outbox.jobs[0].failed} pending=${n.outbox.has_pending()} visible state=${n.rooms[0].messages[1].delivery_state}")

    let e = probe_state("A","B")
    probe_event(mut e, .SelectRoom(1))
    probe_event(mut e, .StartEdit(1))
    probe_event(mut e, .EditFieldChange("edited A-101"))
    probe_event(mut e, .SyncTick)
    probe_event(mut e, .CommitEdit)
    auth.write_line("edit opened A-101 after history change targets A-${e.outbox.jobs[0].remote_msg_id}")
    let a = probe_state("A","B")
    probe_event(mut a, .RenameFieldChange("renamed"))
    probe_event(mut a, .ConfirmRenameGroup)
    if !a.action_sync.pending { return 20u8 }
    probe_event(mut a, .DeleteCurrentChat)
    probe_event(mut a, .ActionsTick)
    auth.write_line("Rename then busy delete, after rename left ${a.rooms.len()} first ${a.rooms[0].remote_id}")

    let b = probe_state("A","B")
    probe_event(mut b, .LeaveGroup)
    if !b.action_sync.pending { return 21u8 }
    probe_event(mut b, .SyncTick)
    probe_event(mut b, .SyncTick)
    probe_event(mut b, .ActionsTick)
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
    auth.write_line("Accepted parent ${parent_key(w,200)} stored ${w.reply_drafts[0].parent} restored length ${w.thread_composer.value.len()}")
    let x = probe_state("A","B")
    probe_event(mut x, .TranslateMsg(1))
    if x.extras_sync.pending != .Translate { return 22u8 }
    probe_event(mut x, .SyncTick)
    probe_event(mut x, .SyncTick)
    probe_event(mut x, .ExtrasTick)
    auth.write_line("Translation on ${x.rooms[0].remote_id} reads ${x.rooms[0].messages[0].translated_body}")
    let ctrl = auth.AuthController {live_mode: true, tier: .Live}
    ctrl.sign_out()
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
