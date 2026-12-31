"""Offline. All Blood compilation and mutations happen in disposable copies."""

import difflib
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

sys.dont_write_bytecode = True
import proof_delivery
import proof_media
import proof_routes
import proof_sync
from domains import check_sources, event_cases
from frames import frames
from proofs import prove_all

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent


def run(path, *args, bad=False):
    result = subprocess.run(
        args,
        check=False,
        cwd=path,
        text=True,
        capture_output=True,
        timeout=170,
        env={
            **os.environ,
            "AUDIT_DELIVERY": "1" if args == ("blood", "run") else "",
            "BLOOD_NO_VERDICT_CACHE": "1",
            "OPENTEAMS_BLOOD_CACHE_DIR": str(path / "cache"),
        },
    )
    if (result.returncode != 0) != bad:
        raise SystemExit(
            f"{args} exit {result.returncode}\n{result.stdout}\n{result.stderr}"
        )
    return result.stdout, result.stderr


def prepare(path):
    (path / "src").mkdir()
    for pattern in ("*.blood", "src/*.blood"):
        for file in ROOT.glob(pattern):
            # The offline probe replaces main and has no window host dependencies.
            if file.name == "pora.blood":
                continue
            shutil.copyfile(file, path / file.relative_to(ROOT))
    (path / "package.blood").write_text("""Package {
        name: "openteams_blood"
        entry: "openteams_blood.main"
        ffi: Ffi { symbols: ["ot_*"]
            macos: Link { c_sources: ["offline.c"] }
        }
    }
""")
    code = (HERE / "offline.c").read_text().replace("FRAMES", frames)
    for file in ["auth.blood", "desktop.blood"]:
        for sym in re.findall(r'= "(ot_\w+)"', (path / file).read_text()):
            if sym + "(" not in code:
                code += f"void {sym}(void) {{ abort(); }}\n"
    (path / "offline.c").write_text(code)
    for ext in ("png", "txt"):
        (path / f"sample.{ext}").write_bytes(b"synthetic")
    with (path / "realtime.blood").open("a") as f:
        f.write(
            '\npub fn probe_client() -> RealtimeClient { RealtimeClient {phase: .Connected, account: "me", route: "/ok", deadline: 99999999999, buffer: openteams_blood.auth.zero_buf(FRAME_CAP)} }\n'
        )
    main = path / "main.blood"
    main.write_text(
        main.read_text().split("pub fn main()")[0]
        + "\n".join(
            (HERE / f"{name}.inc").read_text()
            for name in ["sync", "delivery", "media", "domain"]
        )
    )
    for target, fixture in [("auth", "identity"), ("cache", "cache")]:
        with (path / f"{target}.blood").open("a") as f:
            f.write("\n" + (HERE / f"{fixture}.inc").read_text())
    with main.open("a") as f:
        f.write("\n" + event_cases(path))
    with (path / "view_model.blood").open("a") as f:
        f.write((HERE / "content.inc").read_text())


def witness(path):
    out, _err = run(path, "blood", "run")
    posts = []
    for line in (path / "mock-posts.jsonl").read_text().splitlines():
        slot, body = line.split(" ", 1)
        posts.append((int(slot), json.loads(body)))
    images = [m["permissions"] for k, m in posts if k == 14 and "permissions" in m]
    messages = [
        m["conversationid"]
        for k, m in posts
        if k == 3 and m.get("amsreferences") == ["img1"]
    ]
    drafts = [
        (m["innerThreadId"], m["message"]["content"]) for k, m in posts if k == 13
    ]
    if (images, messages, drafts) != ([{"A": ["read"]}], ["A"], [("A", "draft for A")]):
        raise SystemExit(f"Unexpected fake POSTs {images} {messages} {drafts}")
    print(
        "Mock POSTs confirmed both the image reference and scheduled text stayed in A."
    )
    print(out, flush=True)
    expected = (HERE / "observations.txt").read_text()
    if out != expected:
        raise SystemExit(
            "Replay changed. Reconcile before updating.\n"
            + "".join(
                difflib.unified_diff(expected.splitlines(True), out.splitlines(True))
            )
        )


def native(path):
    exe = str(path / "navigation")
    run(
        path,
        "clang",
        "-fobjc-arc",
        "-Wall",
        "-Werror",
        "-framework",
        "AppKit",
        "-framework",
        "QuartzCore",
        "-I",
        str(ROOT / "native"),
        "-I",
        str(ROOT / "scripts"),
        str(HERE / "navigation.m"),
        *[str(ROOT / f"native/OT{x}.m") for x in ["Sidebar", "Inspector"]],
        str(HERE / "frames.m"),
        "-o",
        exe,
    )
    print(run(path, exe)[0], flush=True)


MUTANTS = [
    (
        "desktop",
        "at < timers.pending[first].at",
        "at <= timers.pending[first].at",
        "timer order",
    ),
    (
        "main",
        "s.info_panel_open = false",
        "s.info_panel_open = true",
        "panel priority and total reset",
    ),
    (
        "main",
        "msg is .EscapeKey ||",
        "msg is .SendMessage ||",
        "recovery and native bridge",
    ),
    ("cache", " && data.tenant_id == c.tenant", "", "snapshot truth table"),
    (
        "auth",
        "old.tenant_id != next.tenant_id",
        "false",
        "workspace equivalence classes",
    ),
    (
        "view_model",
        "m.arrival_ms <= read_through",
        "m.arrival_ms < read_through",
        "receipt partition",
    ),
    (
        "src/workspace",
        "start_ms >= 253402300800000i64",
        "start_ms > 253402300800000i64",
        "meeting boundaries",
    ),
    (
        "main",
        "s.pending_image_room is .Some(key) {\n                            if unique_chat(s, key) is .Some(rix) {",
        "s.pending_image_room is .Some(key) {\n                            if unique_chat(s, key) is .Some(rix) {\n                                let rix = 0u64",
        "image permutations",
    ),
]


def self_test(path):
    for module, old, new, _ in MUTANTS:
        file = path / (module + ".blood")
        text = file.read_text()
        if text.count(old) != 1:
            raise ValueError(f"drift at {module}: {old}")
        file.write_text(text.replace(old, new))
    out, err = run(path, "blood", "test", "--engine", "native", "-k", "audit", bad=True)
    result = out + err
    for *_, name in MUTANTS:
        if (
            "assert failed in openteams_blood" not in result
            or f".audit {name}#" not in result
        ):
            raise SystemExit("Missing expected detection: " + name + "\n" + result)
    if f"failed={len(MUTANTS)} " not in result:
        raise SystemExit(result)
    print("Detected", len(MUTANTS), "deliberate changes. Discarding scratch copy.")


def audit():
    import argparse

    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--self-test",
        action="store_true",
        help="also break eight properties in a separate copy",
    )
    parser.add_argument(
        "--strict",
        action="store_true",
        help="require the scratch mutation checks in addition to the full suite",
    )
    args = parser.parse_args()
    check_sources(ROOT)
    prove_all()
    proof_routes.prove_all()
    proof_delivery.prove_all()
    proof_sync.prove_all()
    proof_media.prove_all()
    if args.self_test or args.strict:
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp)
            prepare(path)
            self_test(path)
    with tempfile.TemporaryDirectory() as tmp:
        path = Path(tmp)
        prepare(path)
        out, err = run(path, "blood", "test", "--engine", "native", "-k", "audit")
        if "executed=22 passed=22 failed=0 skipped=0 refused=0" not in out + err:
            raise SystemExit(out + err)
        print("22 native Blood checks passed. Replaying the original counterexamples.")
        witness(path)
        native(path)
    print("PASS: the bounded proofs, regression traces and AppKit checks agree.")
    return 0


if __name__ == "__main__":
    sys.exit(audit())
