fn sync_cases() -> u8 needs { auth.MacNative, std.sys.Env, std.sys.Fs, std.sys.Stdio } {
    let s = empty_state()
    s.auth_ctrl.tier = .Live
    s.auth_ctrl.session = .Some(auth.TeamsSession { account_id: "me", graph_token:"fake", messaging_token:"fake", messaging_base:"https://invalid.test" })
    merge_rooms(mut s, teams.parse_chats_json(r#"{"items":[{"id":"A"},{"id":"B"}]}"#, "me"))
    s.rooms[1].last_arrival_ms = 100
    s.rooms[1].last_client_msg_id = "100_0"
    s.rooms[1].muted = true
    s.rt = realtime.probe_client()
    for i in 0..3u64 {
        let _ = on(mut s, .RealtimeTick, Timers {})
        if s.rooms[1].unread != 1 || s.rooms[1].last_arrival_ms <= 100 || s.rooms[1].last_client_msg_id != "200_0" { return 41u8 }
        auth.write_line("Realtime step ${i}: unread ${s.rooms[1].unread} arrival ${s.rooms[1].last_arrival_ms} preview ${s.rooms[1].preview}")
    }
    s.rooms[1].unread = 3
    s.sync.last_sync_unix = 10000
    let _ = on(mut s, .MarkRead(s.rooms[1].id), Timers {})
    if !s.sync.mark_read_in_flight { return 10u8 }
    let _ = on(mut s, .SyncTick, Timers {})
    if s.rooms[1].unread != 3 || s.sync.last_error.is_empty() || s.status_banner.is_empty() { return 42u8 }
    auth.write_line("MarkRead HTTP 500: unread ${s.rooms[1].unread}, error '${s.sync.last_error}', banner '${s.status_banner}'")
    s.pres_sync.entries.push(presence.PresenceEntry { mri:"8:orgid:me", availability:"Busy", note:"Old" })
    s.presence_last_fetch_secs = 10000
    let _ = on(mut s, .SetOwnAvailability("Away"), Timers {})
    if !s.pres_sync.pending { return 11u8 }
    let _ = on(mut s, .PresenceTick, Timers {})
    if s.own_availability != "Away" || s.pres_sync.status != 204i32 { return 43u8 }
    auth.write_line("Set away HTTP ${s.pres_sync.status}: actual ${s.own_availability}")
    let _ = on(mut s, .StatusNoteChange("New"), Timers {})
    let _ = on(mut s, .SaveOwnStatusNote, Timers {})
    if !s.pres_sync.pending { return 12u8 }
    let _ = on(mut s, .PresenceTick, Timers {})
    if s.own_status_note != "New" || s.own_availability != "Away" || s.pres_sync.status != 204i32 { return 44u8 }
    auth.write_line("Set note New HTTP ${s.pres_sync.status}: actual ${s.own_status_note}")
    s.work_location = .Some(.Office)
    let _ = on(mut s, .SetWorkLocation(.Remote), Timers {})
    let _ = on(mut s, .PeopleTick, Timers {})
    if s.work_location != .Some(.Office) || s.people_sync.status != 500i32 { return 45u8 }
    auth.write_line("Set Remote from Office: ${s.status_banner}, still shows Office")
    s.rooms[0].remote_id = "19:A"
    s.chat_tabs.push(workspace.ChatTab { id:"one", display_name:"One", web_url:"", app_name:"" })
    s.chat_tabs.push(workspace.ChatTab { id:"two", display_name:"Two", web_url:"", app_name:"" })
    let _ = on(mut s, .DeleteChatTab("one"), Timers {})
    if s.pending_delete_tab_id != "one" { return 13u8 }
    let _ = on(mut s, .DeleteChatTab("two"), Timers {})
    if s.pending_delete_tab_id != "one" || s.status_banner.is_empty() { return 73u8 }
    auth.write_line("Double delete pending id '${s.pending_delete_tab_id}'")
    let _ = on(mut s, .WorkspaceTick, Timers {})
    if s.chat_tabs.len() != 1 || s.chat_tabs[0].id != "two" { return 74u8 }
    auth.write_line("Delete HTTP ${s.ws_sync.status}: ${s.status_banner}, tabs left ${s.chat_tabs.len()}")
    let _ = on(mut s, .StartChatWith("8:orgid:ada","Ada"), Timers {})
    if s.search_sync.pending != .CreateChat { return 14u8 }
    let _ = on(mut s, .StartChatWith("8:orgid:bea","Bea"), Timers {})
    let _ = on(mut s, .SearchTick, Timers {})
    if s.rooms[s.selected_room].title != "Ada" { return 75u8 }
    auth.write_line("Create Ada, competing Bea: room ${s.rooms[s.selected_room].remote_id} title ${s.rooms[s.selected_room].title}")
    s.rooms[0].draft = "important"
    let old_count = s.rooms.len()
    s.sync.chats_in_flight = true
    let _ = on(mut s, .SyncTick, Timers {})
    if s.rooms.len() != old_count || s.rooms[0].draft != "important" || s.sync.last_error.is_empty() { return 46u8 }
    auth.write_line("Chats HTTP 200 {}: rooms ${s.rooms.len()} error '${s.sync.last_error}'")
    let legacy = try {
        std.json.decode<cache.CachedRoom>(r#"{"remote_id":"ch|t|c","title":"Channel","preview":"","draft":"legacy","muted":true,"unread":0}"#)?
    } catch { std.json.Bad { .. } => return 56u8 }
    if legacy.pinned || legacy.draft != "legacy" || !legacy.muted { return 57u8 }
    let ch = Vec.new<channels.ChannelEntry>()
    ch.push(channels.ChannelEntry { team_id:"t",team_name:"Team",id:"c",name:"Channel" })
    let a = empty_state()
    let session = auth.TeamsSession {account_id:"account",tenant_id:"tenant"}
    a.auth_ctrl.tier = .Live
    a.auth_ctrl.session = .Some(session.clone())
    merge_channel_rooms(mut a, channels.channels_to_rooms(ch))
    a.rooms[0].draft = "important"
    a.rooms[0].pinned = true
    a.rooms[0].muted = true
    persist_cache(a)
    merge_channel_rooms(mut a, channels.channels_to_rooms(ch))
    if !a.rooms[0].pinned || !a.rooms[0].muted { return 47u8 }
    auth.write_line("Channel refresh retained pin and mute")
    let b = empty_state()
    hydrate_cache(mut b,session)
    if b.rooms.len() != 1 { return 15u8 }
    merge_channel_rooms(mut b, channels.channels_to_rooms(ch))
    if b.rooms.len() != 1 || b.rooms[0].remote_id != "ch|t|c" || b.rooms[0].id != 1 || b.rooms[0].draft != "important" || !b.rooms[0].pinned || !b.rooms[0].muted { return 48u8 }
    auth.write_line("Hydrated then channels first: one row ${b.rooms[0].remote_id}/${b.rooms[0].id}")
    let c = empty_state()
    hydrate_cache(mut c,session)
    merge_rooms(mut c, teams.parse_chats_json(r#"{"items":[{"id":"A"}]}"#, "me"))
    merge_channel_rooms(mut c, channels.channels_to_rooms(ch))
    if c.rooms.len() != 2 || c.rooms[0].remote_id != "ch|t|c" || c.rooms[0].draft != "important" || !c.rooms[0].pinned || !c.rooms[0].muted { return 49u8 }
    auth.write_line("Hydrated then chats first: channel draft '${c.rooms[0].draft}'")
    let d = empty_state()
    d.auth_ctrl.tier = .Live
    d.auth_ctrl.session = .Some(session.clone())
    merge_rooms(mut d, teams.parse_chats_json(r#"{"items":[{"id":"A"},{"id":"B"}]}"#, "me"))
    replace_history(mut d,0,teams.project_threads(teams.parse_messages_json(r#"{"messages":[{"id":"old","from":"8:orgid:me","content":"Old"},{"id":"target","from":"8:orgid:me","content":"Target"}]}"#,"me")))
    let _ = on(mut d,.StartEdit(2),Timers {})
    let _ = on(mut d,.EditFieldChange("Target revised"),Timers {})
    replace_history(mut d,0,teams.project_threads(teams.parse_messages_json(r#"{"messages":[{"id":"target","from":"8:orgid:me","content":"Target"},{"id":"new","from":"8:orgid:me","content":"New"}]}"#,"me")))
    let _ = on(mut d,.CommitEdit,Timers {})
    if d.outbox.jobs.len() != 1 || d.outbox.jobs[0].remote_msg_id != "target" ||
        d.rooms[0].messages[0].body != "Target revised" || d.rooms[0].messages[1].body != "New" { return 84u8 }
    auth.write_line("Edit followed target to its new row and left new message unchanged.")
    replace_history(mut d,1,teams.project_threads(teams.parse_messages_json(r#"{"messages":[{"id":"different","from":"8:orgid:me","content":"Different"}]}"#,"me")))
    let _ = on(mut d,.DeleteMsg(1),Timers {})
    merge_rooms(mut d, teams.parse_chats_json(r#"{"items":[{"id":"B"},{"id":"A"}]}"#, "me"))
    if d.outbox.jobs.len() != 2 || d.outbox.jobs[1].chat_id != "A" || d.outbox.jobs[1].remote_msg_id != "target" ||
        !view_json(d).contains("\"show_undo\":true") { return 86u8 }
    let _ = on(mut d,.UndoDeleteMsg,Timers {})
    if d.outbox.jobs.len() != 1 || d.rooms[1].messages[0].deleted || d.rooms[1].messages[0].body != "Target revised" ||
        d.rooms[0].messages[0].body != "Different" { return 85u8 }
    auth.write_line("Undo after reorder canceled the unsent Delete in A. B unchanged.")
    let old_history = d.rooms[1].messages.len()
    d.sync.msgs_in_flight = true
    d.sync.msgs_target_room = "A"
    d.sync.last_sync_unix = 10000
    let _ = on(mut d,.SyncTick,Timers {})
    if !d.rooms[1].messages_loaded || d.rooms[1].messages.len() != old_history || old_history == 0 || d.sync.last_error.is_empty() { return 50u8 }
    auth.write_line("Messages HTTP 200 {}: A retained ${d.rooms[1].messages.len()} messages")
    let e = empty_state()
    e.auth_ctrl.tier = .Live
    e.auth_ctrl.session = .Some(auth.TeamsSession {account_id:"me", graph_token:"fake"})
    merge_channel_rooms(mut e, channels.channels_to_rooms(ch))
    let _ = on(mut e,.SelectRoom(e.rooms[0].id),Timers {})
    if e.chan_sync.pending != .Posts { return 16u8 }
    let _ = on(mut e,.ComposerChange("My post"),Timers {})
    let _ = on(mut e,.SendMessage,Timers {})
    if e.chan_sync.pending != .Posts { return 17u8 }
    if e.composer.value != "My post" || e.rooms[0].draft != "My post" || e.status_banner.is_empty() || !e.rooms[0].messages.is_empty() { return 51u8 }
    auth.write_line("Send while fetching channel: composer '${e.composer.value}', messages ${e.rooms[0].messages.len()}, queued ${e.outbox.jobs.len()}")
    let _ = on(mut e,.ChannelTick,Timers {})
    if !e.chan_sync.ok || e.chan_sync.pending != .Idle { return 18u8 }
    if e.composer.value != "My post" || e.rooms[0].draft != "My post" || !e.rooms[0].messages.is_empty() { return 52u8 }
    auth.write_line("Fetch complete, channel idle: composer '${e.composer.value}', messages ${e.rooms[0].messages.len()}, banner '${e.status_banner}'")
    let _ = on(mut e,.SendMessage,Timers {})
    if e.chan_sync.pending != .CreatePost { return 53u8 }
    let _ = on(mut e,.ChannelTick,Timers {})
    if e.chan_sync.ok || e.composer.value != "My post" || e.rooms[0].draft != "My post" { return 54u8 }
    0u8
}
