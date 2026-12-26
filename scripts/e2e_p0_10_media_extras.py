import base64
import json
import subprocess
import threading
import uuid
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer


AUTHZ = "/api/authsvc/v1.0/authz"
OBJECTS = "/v1/objects/"
UPLOAD = OBJECTS + "im-1_2/content/imgpsh"
TRANSLATE = "/api/v1/chats/19%3Aroom%2Fa/messages/languages/vi"
REMINDER = "/v1/users/ME/conversations/19%3Aroom%2Fa/rcmetadata/456%2F7"


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def handle_request(self):
        raw = self.rfile.read(int(self.headers.get("Content-Length", "0")))
        self.server.calls.append((self.command, self.path, self.headers, raw))
        index = sum(path == self.path for _, path, _, _ in self.server.calls)
        status, data = 404, None
        if self.path == AUTHZ:
            view = "https://eu.asm.skype.com/"
            if index == 2:
                view = "https://asyncgw.teams.microsoft.com.evil.example"
            status = 401 if index == 3 else 200
            data = dict(regionGtms=dict(ams=view, amsV2=self.server.base + "/"))
        elif self.path == OBJECTS:
            status, data = 201, dict(id="../bad" if index == 2 else "im-1_2")
        elif self.path in (UPLOAD, REMINDER):
            status = 401 if self.path == UPLOAD and index == 2 else 204
        elif self.path == TRANSLATE:
            status = 401 if index == 3 else 200
            data = [dict(id="999", resultCode="Success", translatedContent="Wrong"),
                    dict(id=123, version=4 if index == 1 else 5, resultCode="Success",
                         translatedContent="Xin & chào", translatedTitle="Title",
                         translatedSubject="Subject", detectedLanguage=dict(languageId="en"))]
        payload = b"" if data is None else json.dumps(data).encode()
        self.send_response(status)
        self.send_header("Content-Length", str(len(payload)))
        self.end_headers()
        self.wfile.write(payload)

    do_POST = do_PUT = handle_request


def run(server, mode, expected):
    server.calls.clear()
    result = subprocess.run(["./openteams-blood", "--e2e-" + mode, server.base],
                            capture_output=True, text=True, timeout=25)
    assert result.returncode == 0 and result.stdout.strip() == mode + " ok", (result, server.calls)
    assert [(method, path) for method, path, _, _ in server.calls] == expected, server.calls
    for _, path, headers, body in server.calls:
        token = {AUTHZ: "mock-dir", TRANSLATE: "mock-csa"}.get(path, "mock-msg")
        assert headers["Authorization"] == "Bearer " + token
        if path == AUTHZ:
            assert not body
        elif path == UPLOAD:
            assert headers["Content-Type"] == "application/octet-stream"
        else:
            assert headers["Content-Type"] == "application/json"
        if path in (OBJECTS, UPLOAD, REMINDER):
            assert headers["X-MS-Migration"] == "True" and headers["X-Ms-Test-User"] == "False"
    print(result.stdout.strip())


def media(server):
    discover = ("POST", AUTHZ)
    create = ("POST", OBJECTS)
    upload = ("PUT", UPLOAD)
    run(server, "media", [discover, create, upload, discover, discover,
                          discover, create, discover, create, upload])
    _, _, headers, body = server.calls[1]
    assert headers["x-ams-post-sharing-mode"] == "Inline"
    assert json.loads(body) == dict(type="pish/image", permissions={"19:room": ["read"]},
                                    sharingMode="Inline", filename="MicrosoftTeams-image.png")
    assert server.calls[2][3] == b"PNG\x00\xff"
    print("PASS media host checks, discovery, object creation, binary upload, image HTML, bad ID, discovery/upload 401")


def extras(server):
    translate = ("POST", TRANSLATE)
    remind = ("PUT", REMINDER)
    run(server, "extras", [translate, translate, remind, remind, translate])
    requests, correlations = set(), set()
    for _, path, headers, body in server.calls:
        if path == TRANSLATE:
            assert json.loads(body) == [dict(id="123")]
            assert headers["x-ms-use-acs-translation"] == "true" and headers["x-ms-knownLanguages"] == "xx"
            request_id = uuid.UUID(headers["x-ms-request-id"])
            assert request_id.version == 4
            requests.add(request_id)
        else:
            cv = headers["ms-cv"]
            assert cv.endswith(".0") and len(base64.b64decode(cv[:-2] + "==", validate=True)) == 16
            correlations.add(cv)
    assert len(correlations) == 2 and len(requests) == 3
    assert json.loads(server.calls[2][3]) == dict(r=4102444800000, mid=123)
    assert json.loads(server.calls[3][3]) == dict(dr=True, mid=123)
    print("PASS translation, stale version rejection, reminder set/remove, 401")


def main():
    with ThreadingHTTPServer(("127.0.0.1", 0), Handler) as server:
        server.base = f"http://127.0.0.1:{server.server_port}"
        server.calls = []
        thread = threading.Thread(target=server.serve_forever)
        thread.start()
        try:
            media(server)
            extras(server)
        finally:
            server.shutdown()
            thread.join()


if __name__ == "__main__":
    main()
