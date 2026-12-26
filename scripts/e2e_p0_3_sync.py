import http.server
import json
import os
import re
import shutil
import subprocess
import threading

STATE = {
    "errors": [],
    "mark_read_calls": [],
}

CHATS_PAYLOAD = {
    "items": [
        {
            "id": "19:chan-1@thread.tacv2",
            "threadType": "channel",
            "title": "#engineering",
            "isRead": True,
            "unreadMessageCount": 0,
            "members": [
                {"mri": "8:orgid:oid-me", "displayName": "You"},
                {"mri": "8:orgid:oid-linh", "displayName": "Linh Tran"},
            ],
            "lastMessage": {
                "id": "m-ch-2",
                "content": "<p>Ship P0-3 async sync!</p>",
                "originalArrivalTime": "2026-12-26T06:00:00Z",
                "clientMessageId": "1766728800002",
            },
        },
        {
            "id": "19:dm-1@unq.gbl.spaces",
            "threadType": "chat",
            "title": "",
            "isRead": False,
            "unreadMessageCount": 2,
            "members": [
                {"mri": "8:orgid:oid-me", "displayName": "You"},
                {"mri": "8:orgid:oid-minh", "displayName": "Minh Pham"},
            ],
            "lastMessage": {
                "id": "m-dm-2",
                "content": "<p>Reply via thread!</p>",
                "originalArrivalTime": "2026-12-26T06:05:00Z",
                "clientMessageId": "1766729100002",
            },
        },
    ]
}

CHAN_MESSAGES = {
    "messages": [
        {
            "id": "m-ch-typing",
            "messageType": "Control/Typing",
            "content": "",
            "originalArrivalTime": "2026-12-26T06:00:05Z",
        },
        {
            "id": "m-ch-2",
            "parentMessageId": "m-ch-1",
            "messageType": "RichText/Html",
            "imDisplayName": "You",
            "from": "8:orgid:oid-me",
            "content": "<p>Thread reply works!</p>",
            "originalArrivalTime": "2026-12-26T06:01:00Z",
            "clientMessageId": "1766728860001",
            "properties": {},
        },
        {
            "id": "m-ch-1",
            "messageType": "RichText/Html",
            "imDisplayName": "Linh Tran",
            "from": "8:orgid:oid-linh",
            "content": "<p>Channel root post</p>",
            "originalArrivalTime": "2026-12-26T06:00:00Z",
            "clientMessageId": "1766728800001",
            "properties": {
                "emotions": [
                    {"key": "like", "users": [{"mri": "8:orgid:oid-me"}]}
                ]
            },
        },
    ]
}

def make_chain_reply(msg_id, parent_id, sender_name, sender_mri, ts, preview):
    return {
        "id": msg_id,
        "messageType": "RichText/Html",
        "imDisplayName": sender_name,
        "from": sender_mri,
        "content": f"<blockquote itemtype=\"http://schema.skype.com/Reply\" itemid=\"{parent_id}\"><p>{preview}</p></blockquote><p>Loop reply {msg_id}</p>",
        "originalArrivalTime": ts,
        "clientMessageId": f"17667291{msg_id[-2:] if msg_id[-2:].isdigit() else '99'}001",
        "properties": {
            "qtdMsgs": json.dumps([{"messageId": parent_id, "sender": sender_mri, "time": 1766729000000}])
        },
    }


DM_MESSAGES = {
    "messages": [
        make_chain_reply("m-dm-12", "m-dm-11", "You", "8:orgid:oid-me", "2026-12-26T06:06:40Z", "Loop reply m-dm-11"),
        make_chain_reply("m-dm-11", "m-dm-10", "Minh Pham", "8:orgid:oid-minh", "2026-12-26T06:06:30Z", "Loop reply m-dm-10"),
        make_chain_reply("m-dm-10", "m-dm-9", "You", "8:orgid:oid-me", "2026-12-26T06:06:20Z", "Loop reply m-dm-9"),
        make_chain_reply("m-dm-9", "m-dm-8", "Minh Pham", "8:orgid:oid-minh", "2026-12-26T06:06:10Z", "Loop reply m-dm-8"),
        {
            "id": "m-dm-3",
            "messageType": "RichText/Html",
            "imDisplayName": "Minh Pham",
            "from": "8:orgid:oid-minh",
            "content": "<p>gone</p>",
            "originalArrivalTime": "2026-12-26T06:06:00Z",
            "clientMessageId": "1766729160001",
            "properties": {"deletetime": "1766729170000"},
        },
        make_chain_reply("m-dm-8", "m-dm-7", "You", "8:orgid:oid-me", "2026-12-26T06:05:50Z", "Loop reply m-dm-7"),
        make_chain_reply("m-dm-7", "m-dm-6", "Minh Pham", "8:orgid:oid-minh", "2026-12-26T06:05:40Z", "Loop reply m-dm-6"),
        make_chain_reply("m-dm-6", "m-dm-5", "You", "8:orgid:oid-me", "2026-12-26T06:05:30Z", "Loop reply m-dm-5"),
        make_chain_reply("m-dm-5", "m-dm-4", "Minh Pham", "8:orgid:oid-minh", "2026-12-26T06:05:20Z", "Loop reply m-dm-4"),
        make_chain_reply("m-dm-4", "m-dm-2", "You", "8:orgid:oid-me", "2026-12-26T06:05:10Z", "Reply via thread!"),
        {
            "id": "m-dm-2",
            "messageType": "RichText/Html",
            "imDisplayName": "Minh Pham",
            "from": "8:orgid:oid-minh",
            "content": "<blockquote itemtype=\"http://schema.skype.com/Reply\" itemid=\"m-dm-1\"><strong itemprop=\"mri\">Linh</strong><p>Hello &amp; welcome</p></blockquote><p>Reply via thread!</p>",
            "originalArrivalTime": "2026-12-26T06:05:00Z",
            "clientMessageId": "1766729100002",
            "properties": {
                "qtdMsgs": json.dumps([{"messageId": "m-dm-1", "sender": "8:orgid:oid-me", "time": 1766729000000}])
            },
        },
        {
            "id": "m-dm-1",
            "messageType": "RichText/Html",
            "imDisplayName": "You",
            "from": "8:orgid:oid-me",
            "content": "<p>Hello &amp; welcome</p>",
            "originalArrivalTime": "2026-12-26T06:04:00Z",
            "clientMessageId": "1766729040001",
            "properties": {},
        },
    ]
}


class MockCsaHandler(http.server.BaseHTTPRequestHandler):
    def log_message(self, format, *args):
        return

    def send_json(self, code, payload):
        body = json.dumps(payload).encode("utf-8")
        self.send_response(code)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        auth = self.headers.get("Authorization", "")
        if self.path == "/api/v2/teams/users/me/chats?pageSize=50":
            if auth != "Bearer mock-csa-tok":
                STATE["errors"].append(f"bad chats auth: {auth}")
            self.send_json(200, CHATS_PAYLOAD)
            return
        if self.path == "/api/v1/chats/19%3Achan-1%40thread.tacv2/messages?messagePageSize=50":
            self.send_json(200, CHAN_MESSAGES)
            return
        if self.path == "/api/v1/chats/19%3Adm-1%40unq.gbl.spaces/messages?messagePageSize=50":
            self.send_json(200, DM_MESSAGES)
            return
        if self.path == "/api/v1/chats/unauthorized/messages?messagePageSize=50":
            self.send_json(401, {"error": "unauthorized"})
            return
        STATE["errors"].append(f"unexpected GET: {self.path}")
        self.send_response(404)
        self.end_headers()

    def do_PUT(self):
        if self.path != "/v1/users/ME/conversations/19%3Adm-1%40unq.gbl.spaces/properties?name=consumptionhorizon":
            STATE["errors"].append(f"unexpected PUT: {self.path}")
            self.send_response(404)
            self.end_headers()
            return
        auth = self.headers.get("Authorization", "")
        if auth != "Bearer mock-ic3-tok":
            STATE["errors"].append(f"bad mark-read auth: {auth}")
        length = int(self.headers.get("Content-Length", "0"))
        raw = self.rfile.read(length).decode("utf-8")
        obj = json.loads(raw)
        ch = obj.get("consumptionhorizon", "")
        if not re.match(r"^\d+;\d+;\d+$", ch):
            STATE["errors"].append(f"bad consumptionhorizon: {ch}")
        STATE["mark_read_calls"].append(ch)
        self.send_response(200)
        self.send_header("Content-Length", "0")
        self.end_headers()


def main():
    root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    binary = os.path.join(root, "openteams-blood")
    render_path = os.path.join(root, "p0-3-render.png")
    shared_path = "/Users/tienguyen/OpenBot/Shared/openteams-blood-p0-3.png"

    server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), MockCsaHandler)
    port = server.server_address[1]
    base_url = f"http://127.0.0.1:{port}"
    thread = threading.Thread(target=server.serve_forever, daemon=True)
    thread.start()

    try:
        res = subprocess.run([binary, "--e2e-sync", base_url], capture_output=True, text=True, timeout=20)
        if res.returncode != 0:
            raise AssertionError(f"sync e2e failed ({res.returncode}): {res.stdout} {res.stderr}")
        if STATE["errors"]:
            raise AssertionError(f"mock CSA errors: {STATE['errors']}")
        assert len(STATE["mark_read_calls"]) == 1, STATE["mark_read_calls"]
        out = json.loads(res.stdout.strip().splitlines()[-1])
        assert out["ok"] is True, out
        assert out["rooms"] == 2 and out["ch_roots"] == 1 and out["ch_replies"] == 1, out
        assert out["dm_roots"] == 2 and out["dm_replies"] == 10 and out["dm_loop_depth"] == 10 and out["dm_loop_chain_sender_ok"] is True and out["mark_read"] is True and out["auth_401"] is True, out
        print(f"PASS sync-threads-markread-401: {json.dumps(out)}")

        if os.path.exists(render_path):
            os.remove(render_path)
        res_ui = subprocess.run(
            [binary, "--headless-render", render_path, "--frames", "2"],
            capture_output=True,
            text=True,
            timeout=30,
        )
        if res_ui.returncode != 0:
            raise AssertionError(f"headless render failed ({res_ui.returncode}): {res_ui.stdout} {res_ui.stderr}")
        with open(render_path, "rb") as f:
            magic = f.read(8)
        assert magic == b"\x89PNG\r\n\x1a\n", f"invalid PNG magic: {magic!r}"
        shutil.copy2(render_path, shared_path)
        print(f"PASS headless-render: {render_path} -> {shared_path}")
    finally:
        server.shutdown()
        server.server_close()


if __name__ == "__main__":
    main()
