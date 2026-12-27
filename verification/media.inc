
priv fn fake_media_state() -> State {
    let s = empty_state()
    s.auth_ctrl.tier = .Live
    s.auth_ctrl.session = .Some(auth.TeamsSession { directory_token: "synthetic", messaging_token: "synthetic", graph_token: "synthetic" })
    s.rooms.push(teams.Room { id: 1, remote_id: "A", title: "A", initials: "A", topic: "", kind: .Direct, avatar_rgb: 0, unread: 0, messages: Vec.new<teams.Message>() })
    s.rooms.push(teams.Room { id: 2, remote_id: "B", title: "B", initials: "B", topic: "", kind: .Direct, avatar_rgb: 0, unread: 0, messages: Vec.new<teams.Message>() })
    s.next_room_id = 3
    s
}

test "audit media state cross chat preview" {
    provide { std.sys.Host, auth.MacNative } {
        let s = fake_media_state()
        s.preview_sync.urlp_base = "https://urlp.asm.skype.com"
        let t = on(mut s, .ComposerChange("https://example.org/a"), Timers {})
        t = on(mut s, .FetchComposerPreview("https://example.org/a"), move t)
        assert s.preview_sync.phase == .Lookup
        t = on(mut s, .SelectRoom(2), move t)
        t = on(mut s, .ComposerChange("Hello"), move t)
        t = on(mut s, .PreviewTick, move t)
        t = on(mut s, .SendMessage, move t)
        assert s.outbox.jobs[0].chat_id == "B" && s.outbox.jobs[0].text == "Hello"
        assert s.outbox.jobs[0].links_json.contains("example.org/a")
    }
}

test "audit media state wrong file preview" {
    provide { std.sys.Host, auth.MacNative } {
        let s = fake_media_state()
        let t = on(mut s, .OpenFilePreview("A.txt", "https://example.sharepoint.com/A.txt"), Timers {})
        assert s.file_sync.phase == .Preview
        t = on(mut s, .OpenFilePreview("B.txt", "https://example.sharepoint.com/B.txt"), move t)
        assert !s.preview_file_error.is_empty()
        t = on(mut s, .FileTick, move t)
        assert s.preview_file_name == "B.txt" && s.preview_file_text == "contents of A" && s.preview_file_error.is_empty()
    }
}

test "audit media state custom emoji" {
    provide { std.sys.Host, auth.MacNative } {
        let s = fake_media_state()
        s.custom_emojis.push(custom_emoji.CustomEmoji { id: "one", display_name: "rocket", content_type: "image/png" })
        let t = on(mut s, .InsertCustomEmoji("rocket"), Timers {})
        t = on(mut s, .SendMessage, move t)
        assert s.outbox.jobs[0].text == "🚀" && s.outbox.jobs[0].html_content.is_empty()
    }
}
