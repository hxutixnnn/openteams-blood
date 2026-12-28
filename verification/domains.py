"""Expand the finite message domain, using the enum for inputs only."""

import re

ALLOWED = {
    "SignIn",
    "SignOut",
    "RefreshSession",
    "AuthTick",
    "ToggleSidebar",
    "ToggleTheme",
    "ToggleSection",
    "SelectRoom",
    "SearchChange",
    "SetFilter",
    "ShowConversation",
    "ToggleInfoPanel",
    "ToggleStatusPanel",
    "OpenThread",
    "CloseThread",
    "SetThreadReplyTarget",
    "ComposerChange",
    "EditFieldChange",
    "ThreadComposerChange",
    "CopyText",
    "CopyMsgLink",
    "EscapeKey",
    "CancelEdit",
}


def event_cases(path):
    src = (path / "main.blood").read_text()
    variants = src.split("enum Msg {")[1].split("}")[0].strip().splitlines()
    if len(variants) != 115:
        raise ValueError("Msg changed, recheck the recovery policy")
    tests = ['test "audit recovery and native bridge" {']
    inputs = {
        "u64": "1",
        "i64": "1i64",
        "u8": "1u8",
        "str": '"1"',
        "people.WorkLocation": ".Office",
        "Option<u64>": ".Some(1)",
    }
    names = set()
    for line in variants:
        name, _, types = line.strip().partition("(")
        names.add(name)
        args = (
            "(" + ", ".join(inputs[t] for t in types[:-1].split(", ")) + ")"
            if types
            else ""
        )
        want = "true" if name in ALLOWED else "false"
        tests.append(f"    assert local_during_recovery(.{name}{args}) == {want}")
        val = "Office" if name == "SetWorkLocation" else "1"
        call = f'native_message(NativeEvent {{action: "{name}", number: 1, value: "{val}", extra: "1"}})'
        if name.endswith("Tick"):
            tests.append(f"    assert {call}.is_none()")
        else:
            tests.append(f"    assert {call} == .Some(.{name}{args})")
    if not ALLOWED <= names or len(names) != 115:
        raise ValueError("Msg policy drift")
    return "\n".join(tests + ["}", ""])


def check_sources(root):
    files = [*root.glob("*.blood"), *root.glob("src/*.blood")]
    slots = [
        int(i)
        for f in files
        for i in re.findall(
            r"^const SLOT_\w+: i32 = (\d+)$", f.read_text(), re.MULTILINE
        )
    ]
    capacity = int(
        re.search(
            r"#define OT_HTTP_SLOTS (\d+)",
            (root / "native/openteams_mac.m").read_text(),
        )[1]
    )
    if sorted(slots) != list(range(22)) or capacity <= max(slots):
        raise ValueError("slot inventory changed")
    src = (root / "main.blood").read_text().split("pub fn main()")[0]
    writes = re.findall(
        r"(?m)^ *s\.(\w+_panel_open|forward_msg_id) = (?!false|\.None)(.+)$", src
    )
    guarded = re.findall(
        r"close_all_panels\(mut s\)\n +s\.(\w+_panel_open|forward_msg_id) = (.+)", src
    )
    if not writes or guarded != writes or len({x for x, _ in writes}) != 12:
        raise ValueError("audit every panel write again")
    print(
        f"Source checks: {len(slots)} distinct slot constants in {capacity} slots, {len(writes)} panel opens behind reset"
    )
