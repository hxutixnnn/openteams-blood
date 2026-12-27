"""Media routing and projection models. Identifier 0 is missing.

The models cover one handler step, not HTTP or HTML/JSON parsing. The fixtures
exercise the actual input and output encodings, including all 216 length-three
sequences over six representative characters.
"""

from proofs import prove
from z3 import And, Bools, If, Implies, Ints, Not, Or


def prove_all():
    # main.apply_preview. Assume unique remote IDs and one outstanding lookup.
    source, current, expected, actual, token = Ints(
        "source current expected actual token"
    )
    request, row, slot, old_slot = Ints("request row slot old_slot")
    deleted, active = Bools("deleted active")
    valid = And(source > 0, expected > 0, request > 0)
    same_room = source == current
    composer = And(same_room, token == expected, actual == expected)
    prove(
        "M02 only the requesting composer accepts a matching, still wanted URL",
        valid,
        Implies(composer, And(current == source, actual == token, token > 0)),
        Implies(actual == expected, And(current == source, actual == token, token > 0)),
    )
    match = And(same_room, request == row, actual == expected, Not(deleted))
    attached = If(match, row, 0)
    # A stale local index is neither sufficient nor required for attachment.
    prove(
        "M07 replacing or reordering rows cannot retarget a preview",
        valid,
        And(
            Implies(
                attached != 0,
                And(attached == request, source == current, expected == actual),
            ),
            Implies(And(match, slot != old_slot), attached == request),
            Implies(Or(deleted, row != request), attached == 0),
        ),
        Implies(slot == old_slot, And(current == source, request == row)),
    )
    # OpenFilePreview refuses a conflicting start before changing either field.
    old_name, old_url, new_name, new_url = Ints("old_name old_url new_name new_url")
    name = If(active, old_name, new_name)
    url = If(active, old_url, new_url)
    prove(
        "M08 active file metadata cannot be replaced by another request",
        active,
        And(name == old_name, url == old_url),
        And(new_name == old_name, new_url == old_url),
    )
    # emoji.expand_with_catalog assumes the matching catalog is loaded.
    catalog, known, old_flag, started, pending = Bools(
        "catalog known old_flag started pending"
    )
    code, glyph = Ints("code glyph")
    output = If(And(known, Not(catalog)), glyph, code)
    prove(
        "M37 an exact catalog shortcode survives a standard name collision",
        And(code != glyph, catalog),
        output != glyph,
        If(known, glyph, code) != glyph,
    )
    # main.send_custom_reaction, limited to admission (not later completion).
    next_flag = If(And(Not(pending), started), Not(old_flag), old_flag)
    prove(
        "M38 a refused or pending custom reaction leaves the flag unchanged",
        Or(pending, Not(started)),
        next_flag == old_flag,
        Not(old_flag) == old_flag,
    )

    # Integer labels represent entire strings or attachment collections.
    plain, rich, label, href, body_url, files = Ints(
        "plain rich label href body_url files"
    )
    text, gif, enabled = Bools("text gif enabled")
    prove(
        "M39 Text bypasses HTML normalization",
        text,
        If(text, plain, rich) == plain,
        rich == plain,
    )
    # teams.parse_html_content and project_threads. Assume two valid source URLs
    # recognized by the respective allowlists, with no earlier anchor.
    gif_url, image_url = Ints("gif_url image_url")
    source_url = If(gif, gif_url, image_url)
    open_url = If(source_url != 0, source_url, body_url)
    prove(
        "M40 images and GIFs retain distinct destinations",
        And(gif_url > 0, image_url > 0, gif_url != image_url),
        And((open_url == gif_url) == gif, (open_url == image_url) == Not(gif)),
        (body_url == gif_url) == gif,
    )
    # project_threads -> message_row -> native attachments on an ordinary reply.
    reply = If(deleted, 0, files)
    rendered = If(deleted, 0, reply)
    prove(
        "M41 visible replies preserve the received attachment collection",
        And(Not(deleted), files > 0),
        rendered == files,
        rendered == 0,
    )
    # preview.parse_received_preview_cursor then view_model.link_card.
    title = If(enabled, label, 0)
    visible_title = If(enabled, title, 0)
    prove(
        "M42 a disabled legacy preview cannot publish a title",
        Not(enabled),
        visible_title == 0,
        label == 0,
    )
    # links.extract_first_url uses the end of the last balanced pair as a floor.
    # One punctuation-removal step preserves the floor. By induction so does
    # any sequence of these steps until no trailing punctuation remains.
    floor, end = Ints("floor end")
    clipped = If(end > floor, end - 1, end)
    prove(
        "M43 URL trimming retains the balanced suffix and a valid explicit href wins",
        And(end >= floor, floor > 0, href > 0),
        And(clipped >= floor, If(href > 0, href, body_url) == href),
        And(end - 1 >= floor, body_url == href),
    )
    # OpenMsgUrl and resolve_jump for one matching, loaded message or reply.
    # select_room clears jump_ref. The handler must assign it afterwards.
    resolved = If(And(source == current, row == request), slot, 0)
    prove(
        "M44 a decoded message link resolves to its loaded target",
        And(valid, same_room, row == request, slot > 0),
        resolved == slot,
        If(row == 0, slot, 0) == slot,
    )
