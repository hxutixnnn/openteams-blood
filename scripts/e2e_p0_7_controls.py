import http.server
import json
import os
import shutil
import subprocess
import threading

STATE = {
    "errors": [],
    "events": [],
}

FOLDERS_PATH = "/api/v1/teams/users/me/conversationFolders?supportsAdditionalSystemGeneratedFolders=true&supportsSliceItems=true"
ALERTS_PATH = "/v1/users/ME/conversations/19%3Adm-1%40unq.gbl.spaces/properties?name=alerts"
THREAD_GET_PATH = "/v1/threads/19%3Adm-1%40unq.gbl.spaces?view=msnp24Equivalent"
PINNED_PUT_PATH = "/v1/threads/19%3Adm-1%40unq.gbl.spaces/properties?name=pinnedItems"
SAVED_PUT_PATH = "/v1/users/ME/conversations/19%3Adm-1%40unq.gbl.spaces/rcmetadata/1000"
SAVED_GET_PATH = "/v1/users/ME/conversations/48%3Asaved/messages?view=msnp24Equivalent%7CsupportsMessageProperties&pageSize=200&startTime=1"
UNAUTH_ALERTS_PATH = "/v1/users/ME/conversations/unauthorized/properties?name=alerts"


class MockControlsHandler(http.server.BaseHTTPRequestHandler):
    def log_message(self, format, *args):
        return

    def read_body(self):
        length = int(self.headers.get("Content-Length", "0"))
        if length <= 0:
            return ""
        return self.rfile.read(length).decode("utf-8")

    def send_json(self, code, payload):
        body = json.dumps(payload).encode("utf-8")
        self.send_response(code)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        if self.path == FOLDERS_PATH:
            if self.headers.get("Authorization") != "Bearer mock-csa":
                STATE["errors"].append("bad folders GET auth")
            STATE["events"].append("get_folders")
            self.send_json(200, {
                "folderHierarchyVersion": "v42",
                "conversationFolders": [
                    {"id": "fav-1", "folderType": "Favorites", "isDeleted": False, "conversationFolderItems": []}
                ],
            })
            return
        if self.path == THREAD_GET_PATH:
            if self.headers.get("Authorization") != "Bearer mock-ic3":
                STATE["errors"].append("bad thread GET auth")
            STATE["events"].append("get_thread")
            self.send_json(200, {
                "id": "19:dm-1@unq.gbl.spaces",
                "properties": {"pinnedItems": json.dumps([{"itemId": "999", "itemType": "Message"}])},
            })
            return
        if self.path == SAVED_GET_PATH:
            if self.headers.get("X-MS-Migration") != "True" or self.headers.get("X-Ms-Test-User") != "False":
                STATE["errors"].append("missing migration headers on saved GET")
            STATE["events"].append("get_saved")
            self.send_json(200, {
                "messages": [
                    {
                        "id": "1",
                        "properties": {
                            "activity": json.dumps({
                                "sourceThreadId": "19:dm-1@unq.gbl.spaces",
                                "sourceMessageId": "1001",
                                "sourceReplyChainId": "1000",
                                "sourceUserImDisplayName": "Linh Tran",
                                "sourceThreadTopic": "#openteams-blood",
                                "messagePreview": "Pinned design notes",
                            })
                        },
                    }
                ]
            })
            return
        STATE["errors"].append(f"unexpected GET: {self.path}")
        self.send_json(404, {})

    def do_PUT(self):
        raw = self.read_body()
        if self.path == UNAUTH_ALERTS_PATH:
            STATE["events"].append("mute_401")
            self.send_json(401, {})
            return
        if self.path == ALERTS_PATH:
            obj = json.loads(raw)
            STATE["events"].append("mute_" + obj.get("alerts", ""))
            self.send_json(200, {})
            return
        if self.path == PINNED_PUT_PATH:
            obj = json.loads(raw)
            items = json.loads(obj.get("pinnedItems", "[]"))
            ids = [x["itemId"] for x in items]
            STATE["events"].append("put_pins_" + ",".join(ids))
            self.send_json(200, {})
            return
        if self.path == SAVED_PUT_PATH:
            if self.headers.get("X-MS-Migration") != "True" or not self.headers.get("ms-cv"):
                STATE["errors"].append("missing migration or ms-cv headers on saved PUT")
            obj = json.loads(raw)
            STATE["events"].append(f"save_{obj.get('s')}_{obj.get('mid')}")
            self.send_json(200, {})
            return
        STATE["errors"].append(f"unexpected PUT: {self.path}")
        self.send_json(404, {})

    def do_POST(self):
        raw = self.read_body()
        if self.path == FOLDERS_PATH:
            obj = json.loads(raw)
            if obj.get("folderHierarchyVersion") != "v42":
                STATE["errors"].append("bad folderHierarchyVersion")
            act = obj["actions"][0]
            STATE["events"].append(f"folder_{act['action']}_{act['folderId']}")
            self.send_json(200, {})
            return
        STATE["errors"].append(f"unexpected POST: {self.path}")
        self.send_json(404, {})


def main():
    root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    binary = os.path.join(root, "openteams-blood")
    render_path = os.path.join(root, "p0-7-render.png")
    shared_path = "/Users/tienguyen/OpenBot/Shared/openteams-blood-p0-7.png"

    server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), MockControlsHandler)
    port = server.server_address[1]
    base_url = f"http://127.0.0.1:{port}"
    thread = threading.Thread(target=server.serve_forever, daemon=True)
    thread.start()

    try:
        res = subprocess.run([binary, "--e2e-controls", base_url], capture_output=True, text=True, timeout=25)
        if res.returncode != 0:
            raise AssertionError(f"controls e2e failed ({res.returncode}): {res.stdout} {res.stderr}")
        if STATE["errors"]:
            raise AssertionError(f"mock controls errors: {STATE['errors']}")
        expected = [
            "mute_false",
            "mute_true",
            "get_folders",
            "folder_AddItem_fav-1",
            "get_folders",
            "folder_RemoveItem_fav-1",
            "get_thread",
            "put_pins_1001,999",
            "get_thread",
            "put_pins_999",
            "save_1_1001",
            "save_0_1001",
            "get_saved",
            "mute_401",
        ]
        assert STATE["events"] == expected, (STATE["events"], expected)
        out = json.loads(res.stdout.strip().splitlines()[-1])
        assert out["ok"] is True and out["saved_count"] == 1 and out["auth_401"] is True, out
        print(f"PASS controls-pin-mute-saved-401: {json.dumps(out)}")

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