import base64
import json
import os
import subprocess
import tempfile
import threading
import uuid
from dataclasses import dataclass, field
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path


BINARY = Path(__file__).resolve().parents[1] / "openteams-blood"
MIGRATION = {"X-MS-Migration": "True", "X-Ms-Test-User": "False"}


@dataclass
class Step:
    method: str
    path: str
    token: str
    status: int
    response: object = None
    body: object = b""
    headers: dict = field(default_factory=dict)


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def handle_request(self):
        raw = self.rfile.read(int(self.headers.get("Content-Length", "0")))
        index = len(self.server.calls)
        self.server.calls.append((self.command, self.path, self.headers, raw))
        if index >= len(self.server.steps):
            self.send_error(404)
            return
        step = self.server.steps[index]
        if (self.command, self.path) != (step.method, step.path):
            self.send_error(400)
            return
        data = step.response
        payload = data if isinstance(data, bytes) else json.dumps(data).encode() if data is not None else b""
        self.send_response(step.status)
        self.send_header("Cache-Control", "no-store")
        self.send_header("Content-Length", str(len(payload)))
        self.end_headers()
        self.wfile.write(payload)

    do_GET = do_POST = do_PUT = handle_request


def run(server, mode, steps):
    server.steps = steps
    server.calls = []
    with tempfile.TemporaryDirectory() as home:
        result = subprocess.run([BINARY, "--e2e-" + mode, server.base],
                                cwd=home, env=dict(os.environ, HOME=home, TMPDIR=home),
                                capture_output=True, text=True, timeout=30)
    expected = [(s.method, s.path) for s in steps]
    actual = [(m, p) for m, p, _, _ in server.calls]
    assert actual == expected, (result, actual, expected)
    assert result.returncode == 0, result
    lines = result.stdout.strip().splitlines()
    assert lines[-1] == mode.replace("-", " ") + " ok", result
    for step, (_, path, headers, body) in zip(steps, server.calls):
        assert headers["Authorization"] == "Bearer " + step.token, path
        for name, value in step.headers.items():
            assert headers[name] == value, (path, name, headers[name])
        if isinstance(step.body, bytes):
            assert body == step.body, (path, body)
        else:
            assert headers.get_content_type() == "application/json", path
            assert json.loads(body) == step.body, (path, body)
    return lines[:-1]


def preview(server):
    auth = "/api/authsvc/v1.0/authz"
    lookup = "/v1/url/richInfo?url=https%3A%2F%2Fexample.org%2Fa%3Fx%3D1%26y%3D2"
    headers = {**MIGRATION, "x-ms-client-type": "desktop"}
    card = dict(title="Blood", description="Preview", thumbnail="https://urlp.asm.skype.com/v1/url/content?id=1")
    bad = dict(title="Blood", thumbnail="https://evil.example/v1/url/content?id=1")
    run(server, "preview", [
        Step("POST", auth, "mock-dir", 200, dict(regionGtms=dict(urlpV2=server.base + "/urlp/"))),
        Step("GET", "/urlp" + lookup, "mock-msg", 200, dict(urlInfo=card), headers=headers),
        Step("POST", auth, "mock-dir", 200, dict(regionGtms=dict(urlpV2="https://evil.example/urlp"))),
        Step("POST", auth, "mock-dir", 401),
        Step("GET", lookup, "mock-msg", 200, dict(urlInfo=card), headers=headers),
        Step("GET", lookup, "mock-msg", 200, dict(urlInfo=bad), headers=headers),
        Step("GET", lookup, "mock-msg", 401, headers=headers),
    ])
    ids = set()
    for method, _, hdr, _ in server.calls:
        if method == "GET":
            assert hdr["RequestId"] == hdr["CorrelationId"] == hdr["TransactionId"]
            ids.add(uuid.UUID(hdr["RequestId"]))
    assert len(ids) == 4
    print("PASS preview: modern and legacy links, discovery, URL and proxy checks, 401")


def gif(server):
    policy = "/beta/users/effectivePolicies"
    search = "/beta/commands/com.microsoft.teamspace.inputextension.giphy/execute?version=1.0"
    headers = {**MIGRATION, "x-ms-client-type": "web", "x-ms-client-version": "1415/26040501319",
               "x-ms-session-id": "00000000-0000-4000-8000-000000000019"}
    enabled = dict(teamsMessagingPolicy=dict(value=dict(allowGiphy=True, giphyRatingType="Moderate")))
    disabled = dict(teamsMessagingPolicy=dict(value=dict(allowGiphy=True, allowGiphyDisplay=False)))
    query = [dict(name=k, value=v) for k, v in
             (("query", "cats & dogs"), ("rating", "g"), ("limit", "27"), ("lang", "en-US"))]

    def item(src, width):
        fields = dict(title="Cats & Dogs", width=width, height=200, image="https://media.giphy.com/small.gif")
        return dict(composeValue=src, fieldValues=[dict(fieldName=k, fieldValue=v) for k, v in fields.items()])

    good = item("https://media2.giphy.com/a.gif?x=1&y=2", "320")
    items = [good, good, item("https://mediax.giphy.com/a.gif", 320), item("https://media.giphy.com/b.gif", 8193)]
    request = ["teamsMessagingPolicy"]
    run(server, "gif", [
        Step("POST", policy, "mock-dir", 206, enabled, request, headers),
        Step("POST", search, "mock-dir", 200, dict(result=items), query, headers),
        Step("POST", policy, "mock-dir", 200, disabled, request, headers),
        Step("POST", policy, "mock-dir", 200, enabled, request, headers),
        Step("POST", search, "mock-dir", 401, None, query, headers),
        Step("POST", policy, "mock-dir", 401, None, request, headers),
    ])
    print("PASS gif: policy, search, media filtering, escaped HTML, 401")


def custom_emoji(server):
    catalog = "/beta/teamwork/messaging/customEmojis"
    page = catalog + "?$skiptoken=2"
    reaction = "/beta/chats/19%3Aroom/messages/m%2F1/"
    cat = dict(id="e1", displayName="party_cat", contentType="image/png")
    wave = dict(id="e2", displayName="wave", contentType="image/gif")
    rows = [cat, dict(cat, id="bad", displayName="bad name"), dict(cat, id="svg", contentType="image/svg+xml")]
    body = dict(reactionType="custom", displayName="party_cat", reactionId="e1")
    run(server, "custom-emoji", [
        Step("GET", catalog, "mock-graph", 200, {"value": rows, "@odata.nextLink": server.base + page}),
        Step("GET", page, "mock-graph", 200, dict(value=[cat, wave])),
        Step("POST", reaction + "setReaction", "mock-graph", 204, None, body),
        Step("POST", reaction + "unsetReaction", "mock-graph", 204, None, body),
        Step("GET", catalog, "mock-graph", 200, {"value": [], "@odata.nextLink": "https://evil.invalid" + catalog}),
        Step("GET", catalog, "mock-graph", 401),
        Step("POST", reaction + "setReaction", "mock-graph", 401, None, body),
        Step("GET", catalog, "mock-graph", 403, {"error": {"code": "Forbidden"}}),
        Step("GET", catalog, "mock-graph", 200, {"value": [cat]}),
        Step("POST", reaction + "setReaction", "mock-graph", 403, None, body),
    ])
    print("PASS custom emoji: catalog pagination, reactions, recent JSON, unsafe next link, 401, 403 and recovery")


def files(server):
    origin = "https://contoso-my.sharepoint.com"
    site = origin + "/personal/me"
    encoded = base64.urlsafe_b64encode((site + "/docs/a.txt").encode()).decode().rstrip("=")
    png = b"\x89PNG\r\n\x1a\n"
    limit = png.ljust(5 * 1024 * 1024, b"\x00")
    bodies = {"text": "Xin chào".encode(), "png": png, "jpeg": b"\xff\xd8\xff", "gif": b"GIF89a",
              "webp": b"RIFF1234WEBP", "bad-magic": b"GIF88a", "bad-text": b"\xed\xa0\x80",
              "limit": limit, "large": limit + b"x"}
    steps = [Step("GET", "/" + name, "mock-graph", 200, data) for name, data in bodies.items()]
    steps.append(Step("GET", f"/v1.0/shares/u!{encoded}/driveItem/content", "mock-graph", 401))
    available = "/beta/me/files/availability"
    folder = dict(personalSiteUrl=site + "/", personalRootFolderUrl=site + "/docs")
    file_id = "00000000-0000-4000-8000-000000000003"
    ids = dict(listId="list", listItemUniqueId=file_id, siteId="site", webId="web")
    url = site + "/docs/plan%20%26%20notes%201.txt"
    name = "plan & notes 1.txt"
    item = dict(id="item", name=name, webDavUrl=url, sharepointIds=ids, parentReference=dict(driveId="drive"))
    api = "/personal/me/_api/v2.0"
    upload = (api + "/drive/root:/Microsoft%20Teams%20Chat%20Files/plan%20%26%20notes.txt:/content"
              "?@name.conflictBehavior=rename&$select=*,sharepointIds,webDavUrl")
    invite = api + "/sites/root/items/" + file_id + "/driveItem/invite"
    put_headers = {"Content-Type": "application/octet-stream", "Scenario": "ShareUploadFile",
                   "ScenarioType": "AUO", "Prefer": "manualRedirect,pacToken=N"}
    invite_headers = {"Scenario": "TeamsFiles", "Prefer": "ReturnSpecificErrorCode,getDefaultLink"}
    recipients = dict(recipients=[dict(objectId="00000000-0000-4000-8000-000000000002")])
    link = dict(id="share", link=dict(webUrl=origin + "/s/abc"))
    check = Step("POST", available, "mock-dir", 200, folder, headers=MIGRATION)
    put = Step("PUT", upload, "mock-drive", 201, item, b"Hello\x00\xff", put_headers)
    share = Step("POST", invite, "mock-drive", 200, dict(value=[link]), recipients, invite_headers)
    steps.extend([
        check, put, share,
        Step("POST", available, "mock-dir", 200, dict(folder, personalSiteUrl=origin + ".evil.invalid/personal/me")),
        check, Step("PUT", upload, "mock-drive", 201, dict(item, webDavUrl=site + "2/a.txt"), put.body, put_headers),
        check, put, Step("POST", invite, "mock-drive", 200, dict(value=[link, dict(failedRecipientResults=[{}])]),
                         recipients, invite_headers),
        Step("POST", available, "mock-dir", 401),
        check, Step("PUT", upload, "mock-drive", 401, None, put.body, put_headers),
        check, put, Step("POST", invite, "mock-drive", 401, None, recipients, invite_headers),
    ])
    [cards] = run(server, "files", steps)
    [card] = json.loads(cards)
    assert card["@type"] == "http://schema.skype.com/File" and card["version"] == 2
    assert card["fileName"] == card["title"] == name and card["fileType"] == card["type"] == "txt"
    assert card["id"] == card["itemid"] == file_id and card["objectUrl"] == url
    assert card["sharepointIds"] == dict(ids, driveId="drive", siteUrl=site)
    assert card["fileInfo"] == dict(itemId="item", fileUrl=url, siteUrl=site, serverRelativeUrl="",
                                    shareUrl=link["link"]["webUrl"], shareId="share")
    print("PASS files: UTF-8, four image signatures, size limits, upload, invite, cards, 401")


def main():
    with ThreadingHTTPServer(("127.0.0.1", 0), Handler) as server:
        server.base = f"http://127.0.0.1:{server.server_port}"
        thread = threading.Thread(target=server.serve_forever)
        thread.start()
        try:
            preview(server)
            gif(server)
            custom_emoji(server)
            files(server)
        finally:
            server.shutdown()
            thread.join()


if __name__ == "__main__":
    main()
