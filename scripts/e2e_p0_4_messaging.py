import http.server
import json
import os
import re
import shutil
import subprocess
import threading

STATE = {
    "errors": [],
    "events": [],
    "retry_hits": 0,
}


class MockMessagingHandler(http.server.BaseHTTPRequestHandler):
    def log_message(self, format, *args):
        return

    def read_body(self):
        length = int(self.headers.get("Content-Length", "0"))
        if length <= 0:
            return ""
        return self.rfile.read(length).decode("utf-8")

    def check_headers(self):
        auth = self.headers.get("Authorization", "")
        if auth != "Bearer mock-ic3-tok":
            STATE["errors"].append(f"bad Authorization: {auth}")
        prio = self.headers.get("x-ms-request-priority", "")
        if prio != "10":
            STATE["errors"].append(f"bad x-ms-request-priority: {prio}")
        req_id = self.headers.get("x-ms-client-request-id", "")
        if len(req_id) < 8:
            STATE["errors"].append(f"missing x-ms-client-request-id: {req_id}")
        if self.headers.get("x-ms-teams-write") is not None:
            STATE["errors"].append("leaked marker header x-ms-teams-write")

    def send_empty(self, code, location=None):
        self.send_response(code)
        if location:
            self.send_header("Location", location)
        self.send_header("Content-Length", "0")
        self.end_headers()

    def do_POST(self):
        self.check_headers()
        raw = self.read_body()
        if self.path == "/v1/users/ME/conversations/unauthorized/messages":
            STATE["events"].append("post_401")
            self.send_empty(401)
            return
        if self.path == "/v1/users/ME/conversations/retry-503/messages":
            STATE["retry_hits"] += 1
            if STATE["retry_hits"] == 1:
                STATE["events"].append("post_503")
                self.send_empty(503)
                return
            STATE["events"].append("post_retry_ok")
            self.send_empty(201, "https://mock.local/v1/users/ME/conversations/retry-503/messages/1766730000003")
            return
        if self.path == "/v1/users/ME/conversations/19%3Adm-1%40unq.gbl.spaces/messages":
            obj = json.loads(raw)
            cmid = obj.get("clientmessageid", "")
            if not re.match(r"^[1-9]\d{18}$", cmid):
                STATE["errors"].append(f"bad clientmessageid: {cmid}")
            if obj.get("messagetype") == "Text":
                if obj.get("content") != "Hello from Blood P0-4":
                    STATE["errors"].append(f"bad root content: {obj.get('content')}")
                STATE["events"].append("post_root")
                self.send_empty(201, "https://mock.local/v1/users/ME/conversations/19%3Adm-1%40unq.gbl.spaces/messages/1766730000001")
                return
            if obj.get("messagetype") == "RichText/Html":
                content = obj.get("content", "")
                if "<blockquote" not in content or "http://schema.skype.com/Reply" not in content or "&lt;safe&gt;" not in content:
                    STATE["errors"].append(f"bad reply html: {content}")
                qtd_raw = obj.get("properties", {}).get("qtdMsgs", "")
                qtd = json.loads(qtd_raw)
                if not qtd or qtd[0].get("messageId") != "1766730000001":
                    STATE["errors"].append(f"bad qtdMsgs: {qtd_raw}")
                STATE["events"].append("post_reply")
                self.send_empty(201, "https://mock.local/v1/users/ME/conversations/19%3Adm-1%40unq.gbl.spaces/messages/1766730000002")
                return
            STATE["errors"].append(f"unexpected messagetype: {obj.get('messagetype')}")
            self.send_empty(400)
            return
        STATE["errors"].append(f"unexpected POST: {self.path}")
        self.send_empty(404)

    def do_PUT(self):
        self.check_headers()
        raw = self.read_body()
        if self.path == "/v1/users/ME/conversations/19%3Adm-1%40unq.gbl.spaces/messages/1766730000001/properties?name=emotions&replace=true":
            obj = json.loads(raw)
            emo = obj.get("emotions", {})
            if emo.get("key") != "heart" or not isinstance(emo.get("value"), int):
                STATE["errors"].append(f"bad reaction body: {raw}")
            STATE["events"].append("put_reaction")
            self.send_empty(200)
            return
        if self.path == "/v1/users/ME/conversations/19%3Adm-1%40unq.gbl.spaces/messages/1766730000001":
            obj = json.loads(raw)
            props = obj.get("properties", {})
            if obj.get("content") != "Edited from Blood P0-4" or not isinstance(props.get("edittime"), int):
                STATE["errors"].append(f"bad edit body: {raw}")
            STATE["events"].append("put_edit")
            self.send_empty(200)
            return
        STATE["errors"].append(f"unexpected PUT: {self.path}")
        self.send_empty(404)

    def do_DELETE(self):
        self.check_headers()
        raw = self.read_body()
        if self.path == "/v1/users/ME/conversations/19%3Adm-1%40unq.gbl.spaces/messages/1766730000001/properties?name=emotions&key=heart":
            STATE["events"].append("delete_reaction")
            self.send_empty(200)
            return
        if self.path == "/v1/users/ME/conversations/19%3Adm-1%40unq.gbl.spaces/messages/1766730000001?behavior=softDelete":
            STATE["events"].append("delete_msg")
            self.send_empty(200)
            return
        if self.path == "/v1/users/ME/conversations/19%3Adm-1%40unq.gbl.spaces/messages/1766730000001/properties?name=deletetime":
            obj = json.loads(raw)
            if "deletetime" not in obj or obj.get("deletetime") is not None:
                STATE["errors"].append(f"bad undo delete body: {raw}")
            STATE["events"].append("undo_delete")
            self.send_empty(200)
            return
        STATE["errors"].append(f"unexpected DELETE: {self.path}")
        self.send_empty(404)


def main():
    root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    binary = os.path.join(root, "openteams-blood")
    render_path = os.path.join(root, "p0-4-render.png")
    shared_path = "/Users/tienguyen/OpenBot/Shared/openteams-blood-p0-4.png"

    server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), MockMessagingHandler)
    port = server.server_address[1]
    base_url = f"http://127.0.0.1:{port}"
    thread = threading.Thread(target=server.serve_forever, daemon=True)
    thread.start()

    try:
        res = subprocess.run([binary, "--e2e-messaging", base_url], capture_output=True, text=True, timeout=25)
        if res.returncode != 0:
            raise AssertionError(f"messaging e2e failed ({res.returncode}): {res.stdout} {res.stderr}")
        if STATE["errors"]:
            raise AssertionError(f"mock messaging errors: {STATE['errors']}")
        expected = [
            "post_root",
            "post_reply",
            "put_reaction",
            "delete_reaction",
            "put_edit",
            "delete_msg",
            "undo_delete",
            "post_503",
            "post_retry_ok",
            "post_401",
        ]
        assert STATE["events"] == expected, (STATE["events"], expected)
        out = json.loads(res.stdout.strip().splitlines()[-1])
        assert out["ok"] is True, out
        assert out["root_id"] == "1766730000001" and out["reply_id"] == "1766730000002", out
        assert out["retry_id"] == "1766730000003" and out["auth_401"] is True, out
        print(f"PASS messaging-outbox-full-cycle: {json.dumps(out)}")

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