test "audit panel priority and total reset" {
    let s = empty_state()
    let names = "info,status,search,saved,schedule,manage,people,meetings,tabs,gif,file,forward".split(",")
    for mask in 0..4096u64 {
        s.info_panel_open = mask % 2 == 1
        s.status_panel_open = mask / 2 % 2 == 1
        s.search_panel_open = mask / 4 % 2 == 1
        s.saved_panel_open = mask / 8 % 2 == 1
        s.schedule_panel_open = mask / 16 % 2 == 1
        s.manage_panel_open = mask / 32 % 2 == 1
        s.people_panel_open = mask / 64 % 2 == 1
        s.meetings_panel_open = mask / 128 % 2 == 1
        s.tabs_panel_open = mask / 256 % 2 == 1
        s.gif_panel_open = mask / 512 % 2 == 1
        s.file_preview_panel_open = mask / 1024 % 2 == 1
        if mask >= 2048 { s.forward_msg_id = .Some(1) }
        let bits = mask
        let ix = 0u64
        while bits > 0 && bits % 2 == 0 {
            ix += 1
            bits = bits / 2
        }
        assert has_open_panel(s) == (mask != 0)
        if mask == 0 { assert active_panel(s).is_empty() }
        else { assert active_panel(s) == names[ix] }
        close_all_panels(mut s)
        assert !has_open_panel(s) && active_panel(s).is_empty()
    }
}

test "audit receipt partition" {
    let m = probe_room(1,"A").messages[0].clone()
    for mask in 0..8u64 {
        m.from_me = mask % 2 == 0
        m.deleted = mask / 2 % 2 == 1
        m.delivery_state = (mask / 4).to_u8()
        for arrival in 0..3u64 {
            m.arrival_ms = arrival.to_i64()
            assert message_row(m,1).read == (mask == 0 && arrival == 1)
        }
    }
}

test "audit timer order" {
    for x in 0..3u64 {
        for y in 0..3u64 {
            for z in 0..3u64 {
                let t = Timers {}
                t.after(x,.SyncTick)
                t.after(y,.AuthTick)
                t.after(z,.SyncTick)
                let first = if x < z { x } else { z }
                assert t.pending.len() == 2
                t.auth_only = true
                assert t.wait_ms() == y
                t.auth_only = false
                assert t.wait_ms() == (if first < y { first } else { y })
                t.now = 2
                if first <= y {
                    assert t.due() is .Some(.SyncTick)
                    assert t.due() is .Some(.AuthTick)
                } else {
                    assert t.due() is .Some(.AuthTick)
                    assert t.due() is .Some(.SyncTick)
                }
                assert t.due().is_none()
            }
        }
    }
    let t = Timers {now: std.u64.MAX - 1}
    t.after(2,.AuthTick)
    assert t.wait_ms() == 1
}

test "audit image permutations" {
    provide { std.sys.Host, auth.MacNative } {
        let names = "A,B,C,D".split(",")
        let checked = 0u64
        let wrong = 0u64
        for permutation in 0..256u64 {
            let seen = Vec.filled<u64>(4,0u64)
            let order = Vec.new<u64>()
            let code = permutation
            for _i in 0..4u64 {
                seen[code % 4] += 1
                order.push(code % 4)
                code = code / 4
            }
            if seen[0] != 1 || seen[1] != 1 || seen[2] != 1 || seen[3] != 1 { continue }
            for origin in 0..4u64 {
                let s = probe_state("A","B")
                s.rooms.push(probe_room(3,"C"))
                s.rooms.push(probe_room(4,"D"))
                s.next_room_id = 5
                s.selected_room = origin
                let t = on(mut s,.PickImage,Timers {})
                assert s.media_sync.phase == .Discover
                let next = Vec.new<teams.Room>()
                for i in 0..4u64 { next.push(probe_room(i+1,names[order[i]])) }
                merge_rooms(mut s,move next)
                assert s.rooms[s.selected_room].remote_id == names[origin]
                for i in 0..4u64 { assert room_index(s,order[i]+1) == .Some(i) }
                for _i in 0..3u64 { t = on(mut s,.MediaTick,move t) }
                assert s.outbox.jobs.len() == 1
                assert s.outbox.jobs[0].chat_id == names[origin]
                if s.outbox.jobs[0].chat_id != names[origin] { wrong += 1 }
                checked += 1
            }
        }
        assert checked == 96 && wrong == 0
        let missing = probe_state("A","B")
        let t = on(mut missing,.PickImage,Timers {})
        let remaining = Vec.new<teams.Room>()
        remaining.push(probe_room(2,"B"))
        merge_rooms(mut missing,move remaining)
        for _i in 0..3u64 { t = on(mut missing,.MediaTick,move t) }
        assert missing.outbox.jobs.is_empty() && missing.status_banner.contains("unavailable")
        let ambiguous = probe_state("A","A")
        assert unique_chat(ambiguous,"A").is_none()
    }
}

test "audit saved list scope" {
    provide { std.sys.Host, auth.MacNative } {
        let s = probe_state("A","B")
        probe_event(mut s,.ToggleSaveMessage(1))
        assert s.saved_entries[0].message_id == "101" && s.saved_entries[0].root_id == "101"
        probe_event(mut s,.ControlsTick)
        s.rooms[1].messages[0].remote_id = "101"
        probe_event(mut s,.SelectRoom(2))
        probe_event(mut s,.ToggleSaveMessage(1))
        assert s.saved_entries.len() == 2
        probe_event(mut s,.ControlsTick)
        probe_event(mut s,.ToggleSaveMessage(1))
        assert s.saved_entries.len() == 1 && s.saved_entries[0].chat_id == "A" && s.rooms[0].messages[0].saved
    }
}

test "audit busy controls" {
    provide { std.sys.Host, auth.MacNative } {
        let s = probe_state("A","B")
        probe_event(mut s,.ToggleMuteRoom(1))
        assert s.controls_sync.op == .MuteChat
        probe_event(mut s,.TogglePinRoom(2))
        assert !s.rooms[1].pinned && !s.status_banner.is_empty() && s.controls_sync.op == .MuteChat
        probe_event(mut s,.ControlsTick)
        assert !s.rooms[1].pinned && !s.status_banner.is_empty() && s.controls_sync.op == .Idle
    }
}

test "audit meeting boundaries" {
    provide { std.sys.Host, auth.MacNative } {
        let sess = auth.TeamsSession {graph_token:"synthetic"}
        let ws = workspace.WorkspaceSync {}
        assert !ws.start_create_meeting(sess,"Demo",0,0)
        assert !ws.start_create_meeting(sess,"Demo",0,481)
        assert !ws.start_create_meeting(sess,"Demo",253402300740000,1)
        assert ws.start_create_meeting(sess,"Demo",253402300739999,1)
        assert !ws.start_create_meeting(sess,"Demo",0,1)
    }
}
