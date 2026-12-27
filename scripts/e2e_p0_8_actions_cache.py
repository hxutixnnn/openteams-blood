import json
import os
import subprocess
import tempfile
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path


CHAT = "19%3Aa%2Fb%40thread"
THREAD = "/v1/threads/" + CHAT
MESSAGES = "/v1/users/ME/conversations/" + CHAT + "/messages"
DRAFTS = "/v1/users/ME/drafts"
LIST = "/v1/users/ME/conversations/drafts/messages"
STAMP = "2100-01-01T00:00:00.123Z"


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def handle_request(self):
        raw = self.rfile.read(int(self.headers.get("Content-Length", "0")))
        self.server.calls.append((self.command, self.path, self.headers, json.loads(raw) if raw else None))
        code, body = 204, b""
        if self.path == "/chats/expired":
            code = 401
        if self.path == LIST:
            self.server.reads += 1
            if self.server.reads == 1:
                item = dict(id="123", draftType="ScheduledDraft", innerThreadId="19:room",
                            draftDetails=dict(sendAt=STAMP), content="Later", messagetype="Text",
                            fromUserId="8:orgid:me", clientmessageid="444")
                code = 200
                body = json.dumps(dict(messages=[item, dict(item, id="124", isDeleted=True),
                                                dict(item, id="125", fromUserId="8:orgid:ada"),
                                                dict(item, id="126", draftType="Other")])).encode()
            else:
                code = 401
        if self.path == DRAFTS and self.command == "POST":
            code = 201
        self.send_response(code)
        if code == 201:
            self.send_header("Location", DRAFTS + "/789")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    do_GET = do_POST = do_PUT = do_DELETE = handle_request


def run(mode, arg, root):
    result = subprocess.run(["./openteams-blood", "--e2e-" + mode, arg], timeout=20,
                            env=dict(os.environ, OPENTEAMS_BLOOD_CACHE_DIR=root),
                            capture_output=True, text=True)
    assert result.returncode == 0 and result.stdout.strip() == mode + " ok", result
    print(result.stdout.strip())


def verify(calls, expected):
    assert [(m, p) for m, p, _, _ in calls] == expected, calls
    for method, path, headers, body in calls:
        graph = path.startswith("/chats/")
        assert headers["Authorization"] == ("Bearer mock-graph" if graph else "Bearer mock-msg")
        if not graph:
            assert headers["X-MS-Migration"] == "True" and headers["X-Ms-Test-User"] == "False"
        if method in ("GET", "DELETE"):
            assert body is None
        else:
            assert headers["Content-Type"] == "application/json"
    return [call[3] for call in calls]


def actions(calls, start):
    bodies = verify(calls, [
        ("POST", MESSAGES + "/forward"),
        ("PUT", MESSAGES + "/123/properties?name=emotions"),
        ("PUT", THREAD + "/properties?name=topic"),
        ("PUT", THREAD + "/members"),
        ("DELETE", THREAD + "/members/8:orgid:ada"),
        ("DELETE", THREAD + "/members/8:orgid:me"),
        ("DELETE", "/chats/" + CHAT),
        ("DELETE", "/chats/expired"),
    ])
    forward, ack, rename, members = bodies[:4]
    msg = forward["additionalMessage"]
    assert forward["targetThreadIds"] == ["19:target"] and forward["messageIds"] == ["123"]
    assert forward["templateId"] == "basic_forward_message_template"
    assert msg["conversationid"] == "19:target" and msg["clientmessageid"] == "456"
    assert msg["messagetype"] == "RichText/Html" and msg["content"] == "<p>A &amp; B</p>"
    assert msg["fromUserId"] == "8:orgid:me"
    assert ack["emotions"]["key"] == "acks" and start <= ack["emotions"]["value"] <= time.time_ns() // 1000000
    assert rename == dict(topic='Team "A"')
    assert members == dict(members=[dict(id="8:orgid:" + name, role="Admin", shareHistoryTime=1000)
                                    for name in ("ada", "bob")])


def schedule(calls):
    bodies = verify(calls, [("GET", LIST), ("POST", DRAFTS), ("PUT", DRAFTS),
                            ("DELETE", LIST + "/789"), ("GET", LIST)])
    for index in (1, 2):
        data = bodies[index]
        assert data["draftType"] == "ScheduledDraft" and data["innerThreadId"] == "19:room"
        assert data["draftDetails"] == dict(sendAt="4102444800123")
        msg = data["message"]
        assert msg["draftDetails"] == dict(sendAt=STAMP) and msg["threadtype"] == "streamofdrafts"
        assert msg["innerThreadId"] == "19:room" and msg["clientmessageid"] == "555"
        assert msg["fromUserId"] == "8:orgid:me" and msg["messagetype"] == "Text"
        if index == 1:
            assert msg["content"] == "Later" and msg["properties"]["draftId"] == "555"
        else:
            assert msg["content"] == 'Edited "note"' and msg["id"] == msg["properties"]["draftId"] == "789"
            assert msg["conversationid"] == "drafts" and msg["properties"]["edittime"] > 0


def main():
    with tempfile.TemporaryDirectory(dir=os.getcwd()) as root:
        with ThreadingHTTPServer(("127.0.0.1", 0), Handler) as server:
            server.calls = []
            server.reads = 0
            base = f"http://127.0.0.1:{server.server_port}"
            thread = threading.Thread(target=server.serve_forever)
            thread.start()
            try:
                start = time.time_ns() // 1000000
                run("actions", base, root)
                actions(server.calls, start)
                server.calls.clear()
                run("schedule", base, root)
                schedule(server.calls)
            finally:
                server.shutdown()
                thread.join()
        run("cache", root, root)
        assert not list(Path(root).iterdir())
        run("recovery", root, root)
    print("PASS actions schedule cache")


if __name__ == "__main__":
    main()
