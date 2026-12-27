
priv fn replay_wire(text: str, html: str, links_json: str) -> Vec<teams.RawMessage> {
    let message = messaging.build_root_message_body(auth.TeamsSession {}, messaging.RootMessageArgs {
        chat_id: "chat", client_id: "1", text: text.clone(), html_content: html.clone(), iso_now: "", links_json: links_json.clone()
    })
    teams.parse_messages_json("{\"messages\":[${message}]}", "")
}

test "audit media replay plain text" {
    let rows = replay_wire("2 < 3 and 5 > 4", "", "")
    assert rows.len() == 1 && rows[0].body == "2 < 3 and 5 > 4"
    assert replay_wire("<demo>", "", "")[0].body == "<demo>"
    assert replay_wire("a\n    b", "", "")[0].body == "a\n    b"
    let alphabet = "<,>,&,a, ,😀".split(",")
    for a in alphabet {
        for b in alphabet {
            for c in alphabet {
                let sample = "${a}${b}${c}"
                assert replay_wire(sample, "", "")[0].body == sample
            }
        }
    }
}

test "audit media replay rich text" {
    let g = gif.build_gif_html(gif.Gif { src: "https://media.giphy.com/laugh.gif", preview: "", title: "Laugh", width: 100, height: 100, rating: .Strict })
    let i = media.build_image_html("pic", "https://eu.asm.skype.com/views/pic", "demo.png")
    assert !g.is_empty() && !i.is_empty()
    let rows = replay_wire("[GIF] Laugh", g, "")
    let images = replay_wire("[Image] demo.png", i, "")
    assert rows.len() == 1 && images.len() == 1
    let gif_row = message_row(teams.project_threads(rows)[0], 0)
    let image_row = message_row(teams.project_threads(images)[0], 0)
    assert gif_row.attachments[0] == "GIF: Laugh" && gif_row.url == "https://media.giphy.com/laugh.gif"
    assert image_row.attachments[0] == "Image: demo.png" && image_row.url == "https://eu.asm.skype.com/views/pic"
}

test "audit media replay file on reply" {
    let raw = teams.parse_messages_json(r#"{"messages":[{"id":"1","content":"root"},{"id":"2","parentMessageId":"1","properties":{"files":[{"fileName":"budget.txt","objectUrl":"https://example.org/budget.txt"}]}}]}"#, "")
    assert raw[1].file_attachments[0].name == "budget.txt"
    let rows = teams.project_threads(raw)
    assert rows.len() == 1 && rows[0].replies.len() == 1
    assert rows[0].replies[0].body == "[Attachment]"
    let reply = std.json.encode(message_row(rows[0], 0).replies[0])
    assert reply.contains("budget.txt") && reply.contains("https://example.org/budget.txt")
}

test "audit media replay hidden preview" {
    let u = "https://example.org/a"
    let p = preview.Preview { url: u.clone(), enabled: false, title: "Suppressed", description: "Card" }
    let rows = replay_wire(u, "", preview.build_preview_links_json(p))
    let .Some(card) = rows[0].link_preview else { assert false; return }
    assert !card.enabled
    assert !preview.build_preview_links_json(p).contains("Suppressed")
    let row = message_row(teams.project_threads(rows)[0], 0)
    assert row.link_preview.title.is_empty() && row.link_preview.url.is_empty() && row.url == u
    let .Some(hidden) = preview.parse_received_preview(r#"{"links":[{"url":"https://example.org/a","previewenabled":false,"preview":{"title":"Suppressed","description":"Card"}}]}"#) else { assert false; return }
    assert hidden.title.is_empty() && !hidden.enabled
}

test "audit media replay links" {
    let u = "https://example.org/wiki/Name_(topic)"
    assert links.extract_first_url(u) == .Some(u.clone())
    assert links.extract_first_url("(${u}).") == .Some(u.clone())
    assert links.extract_first_url("https://example.org/a_(b(c))).") == .Some("https://example.org/a_(b(c))")
    let rows = replay_wire("", r#"<a href="https://example.org/wiki">Read docs</a>"#, "")
    let row = message_row(teams.project_threads(rows)[0], 0)
    assert row.body == "Read docs" && row.url == "https://example.org/wiki"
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
        assert row.url == "https://example.org/b" && row.link_preview.url.is_empty()
        t = on(mut s, .FetchMsgPreview(1, "https://example.org/b"), move t)
        t = on(mut s, .PreviewTick, move t)
        assert message_row(s.rooms[0].messages[0], 0).link_preview.url == row.url
        t = on(mut s, .FetchMsgPreview(1, "https://example.org/b"), move t)
        replace_history(mut s, 0, teams.project_threads(teams.parse_messages_json(r#"{"messages":[{"id":"other","content":"https://example.org/b"},{"id":"new","content":"https://example.org/b"}]}"#, "")))
        t = on(mut s, .PreviewTick, move t)
        assert s.rooms[0].messages[0].link_preview.is_none()
        assert message_row(s.rooms[0].messages[1], 0).link_preview.url == row.url
    }
}

test "audit lookup notice lifetime" {
    provide { std.sys.Host, auth.MacNative } {
        let s = empty_state()
        let t = on(mut s, .OpenNewChat, Timers {})
        t = on(mut s, .StartChatWith("alice", "Alice"), move t)
        assert view_json(s).contains("Sign in to start a chat")
        t = on(mut s, .SetSearchTab(2), move t)
        assert !view_json(s).contains("Sign in to start a chat")
        t = on(mut s, .SetSearchTab(0), move t)
        t = on(mut s, .ServerSearchChange("design"), move t)
        t = on(mut s, .RunServerSearch, move t)
        assert view_json(s).contains("Sign in to search Teams")
        t = on(mut s, .ServerSearchChange("review"), move t)
        assert !view_json(s).contains("Sign in to search Teams")
        t = on(mut s, .JumpToHit("missing","42"), move t)
        assert view_json(s).contains("Conversation unavailable")
        s.status_banner = "Delivery failed"
        t = on(mut s, .ShowConversation, move t)
        assert !view_json(s).contains("Conversation unavailable") && s.status_banner == "Delivery failed"
        t = on(mut s, .ToggleSavedPanel, move t)
        t = on(mut s, .JumpToHit("missing","42"), move t)
        assert view_json(s).contains("Conversation unavailable") && s.status_banner == "Delivery failed"
        t = on(mut s, .EscapeKey, move t)
        assert !view_json(s).contains("Conversation unavailable") && s.status_banner == "Delivery failed"
        s.auth_ctrl.tier = .Live
        s.auth_ctrl.session = .Some(auth.TeamsSession {
            account_id: "me", messaging_token: "sample", directory_token: "sample"
            messaging_base: "https://lookup-failure.invalid", directory_base: "https://lookup-failure.invalid"
        })
        t = on(mut s, .OpenNewChat, move t)
        t = on(mut s, .RunServerSearch, move t)
        assert s.search_sync.pending == .Directory
        t = on(mut s, .RunServerSearch, move t)
        assert !view_json(s).contains("Could not start")
        t = on(mut s, .SearchTick, move t)
        assert s.search_sync.status == 503i32 && !s.search_sync.ok
        assert view_json(s).contains("Search failed")
        t = on(mut s, .RunServerSearch, move t)
        assert !view_json(s).contains("Search failed")
        t = on(mut s, .ServerSearchChange("new query"), move t)
        t = on(mut s, .SearchTick, move t)
        assert !view_json(s).contains("Search failed")
        t = on(mut s, .StartChatWith("alice","Alice"), move t)
        assert s.search_sync.pending == .CreateChat
        t = on(mut s, .StartChatWith("alice","Alice"), move t)
        assert !view_json(s).contains("Could not start")
        t = on(mut s, .SearchTick, move t)
        assert view_json(s).contains("Check Chats") && s.status_banner == "Delivery failed"
    }
}

test "audit media state deep link loses id" {
    provide { std.sys.Host, auth.MacNative } {
        let s = fake_media_state()
        replace_history(mut s, 1, teams.project_threads(teams.parse_messages_json(r#"{"messages":[{"id":"23","content":"first"},{"id":"24","content":"next"}]}"#, "")))
        let t = on(mut s, .OpenMsgUrl(links.build_message_link("B", "23")), Timers {})
        resolve_jump(mut s)
        assert s.selected_room == 1 && s.jump_ref == "" && s.jump_id == 1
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
        assert s.rooms[0].messages[0].reactions.is_empty()
        assert s.outbox.jobs.is_empty() && !s.status_banner.is_empty()
        let _ = on(mut s, .React(1, "test_cat"), Timers {})
        assert s.rooms[0].messages[0].reactions.is_empty()
        s.custom_emoji_sync.phase = .Idle
        s.rooms[0].messages[0].remote_id = ""
        let _ = on(mut s, .ReactCustom(1,0), Timers {})
        assert s.custom_emoji_sync.phase == .Idle && s.rooms[0].messages[0].reactions.is_empty()
        s.rooms[0].messages[0].remote_id = "old"
        let _ = on(mut s, .ReactCustom(1,0), Timers {})
        assert s.custom_emoji_sync.phase == .Reaction && s.rooms[0].messages[0].reactions[0].by_me
    }
}
