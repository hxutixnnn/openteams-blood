
priv fn replay_wire(text: str, html: str, links_json: str) -> Vec<teams.RawMessage> {
    let message = messaging.build_root_message_body(auth.TeamsSession {}, messaging.RootMessageArgs {
        chat_id: "chat", client_id: "1", text: text.clone(), html_content: html.clone(), iso_now: "", links_json: links_json.clone()
    })
    teams.parse_messages_json("{\"messages\":[${message}]}", "")
}

test "audit media replay plain text" {
    let rows = replay_wire("2 < 3 and 5 > 4", "", "")
    assert rows.len() == 1 && rows[0].body == "2 4"
    assert replay_wire("<demo>", "", "").is_empty()
    assert replay_wire("a\n    b", "", "")[0].body == "a b"
}

test "audit media replay rich text" {
    let g = gif.build_gif_html(gif.Gif { src: "https://media.giphy.com/laugh.gif", preview: "", title: "Laugh", width: 100, height: 100, rating: .Strict })
    let i = media.build_image_html("pic", "https://eu.asm.skype.com/views/pic", "demo.png")
    assert !g.is_empty() && !i.is_empty()
    let rows = replay_wire("[GIF] Laugh", g, "")
    let images = replay_wire("[Image] demo.png", i, "")
    assert rows.len() == 1 && images.len() == 1
    assert rows[0].body == "[Attachment]" && rows[0].attachments[0] == "Image"
    assert std.json.encode(message_row(teams.project_threads(rows)[0], 0)) == std.json.encode(message_row(teams.project_threads(images)[0], 0))
}

test "audit media replay file on reply" {
    let raw = teams.parse_messages_json(r#"{"messages":[{"id":"1","content":"root"},{"id":"2","parentMessageId":"1","properties":{"files":[{"fileName":"budget.txt","objectUrl":"https://example.org/budget.txt"}]}}]}"#, "")
    assert raw[1].file_attachments[0].name == "budget.txt"
    let rows = teams.project_threads(raw)
    assert rows.len() == 1 && rows[0].replies.len() == 1
    assert rows[0].replies[0].body == "[Attachment]"
    assert !std.json.encode(message_row(rows[0], 0)).contains("budget.txt")
}

test "audit media replay hidden preview" {
    let u = "https://example.org/a"
    let p = preview.Preview { url: u.clone(), enabled: false, title: "Suppressed", description: "Card" }
    let rows = replay_wire(u, "", preview.build_preview_links_json(p))
    let .Some(card) = rows[0].link_preview else { assert false; return }
    assert !card.enabled
    assert message_row(teams.project_threads(rows)[0], 0).link_preview.title == "Suppressed"
}

test "audit media replay links" {
    let u = "https://example.org/wiki/Name_(topic)"
    assert links.extract_first_url(u) == .Some("https://example.org/wiki/Name_(topic")
    let rows = replay_wire("", r#"<a href="https://example.org/wiki">Read docs</a>"#, "")
    let row = message_row(teams.project_threads(rows)[0], 0)
    assert row.body == "Read docs" && row.url == ""
}


test "audit media state after history reload" {
    provide { std.sys.Host, auth.MacNative } {
        let s = fake_media_state()
        s.preview_sync.urlp_base = "https://urlp.asm.skype.com"
        replace_history(mut s, 0, teams.project_threads(teams.parse_messages_json(r#"{"messages":[{"id":"old","content":"https://example.org/a"}]}"#, "")))
        let t = on(mut s, .FetchMsgPreview(1, "https://example.org/a"), Timers {})
        assert s.preview_sync.phase == .Lookup
        replace_history(mut s, 0, teams.project_threads(teams.parse_messages_json(r#"{"messages":[{"id":"new","content":"https://example.org/b"}]}"#, "")))
        t = on(mut s, .PreviewTick, move t)
        let row = message_row(s.rooms[0].messages[0], 0)
        assert row.url == "https://example.org/b" && row.link_preview.url == "https://example.org/a"
    }
}

test "audit media state deep link loses id" {
    provide { std.sys.Host, auth.MacNative } {
        let s = fake_media_state()
        replace_history(mut s, 1, teams.project_threads(teams.parse_messages_json(r#"{"messages":[{"id":"23","content":"first"},{"id":"24","content":"next"}]}"#, "")))
        let t = on(mut s, .OpenMsgUrl(links.build_message_link("B", "23")), Timers {})
        resolve_jump(mut s)
        assert s.selected_room == 1 && s.jump_ref == "" && s.jump_id == 0
        t = on(mut s, .JumpToHit("B", "23"), move t)
        resolve_jump(mut s)
        assert s.jump_id == 1
    }
}

test "audit media state custom reaction busy" {
    provide { std.sys.Host, auth.MacNative } {
        let s = fake_media_state()
        replace_history(mut s, 0, teams.project_threads(teams.parse_messages_json(r#"{"messages":[{"id":"old","content":"hello"}]}"#, "")))
        s.custom_emojis.push(custom_emoji.CustomEmoji { id: "one", display_name: "test_cat", content_type: "image/png" })
        s.custom_emoji_sync.phase = .Reaction
        let _ = on(mut s, .ReactCustom(1,0), Timers {})
        assert s.rooms[0].messages[0].reactions[0].by_me
        assert s.outbox.jobs.is_empty() && s.status_banner == ""
    }
}
