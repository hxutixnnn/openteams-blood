import json
import subprocess
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

BINARY = Path(__file__).resolve().parents[1] / "openteams-blood"
TEAMS = "/me/joinedTeams"
CHANNELS = "/teams/team%201/channels"
POSTS = CHANNELS + "/19%3Adev%40thread/messages"
QUERY = "/searchservice/api/v2/query"
DIRECTORY = "/beta/users/searchV2?includeDLs=true&enableGuest=true&includeBots=true&includeEDUsers=true&skypeTeamsInfo=true&source=newChat"


def post(mid, oid, name, content, minute):
    return {
        "id": mid,
        "from": {"user": {"id": oid, "displayName": name}},
        "body": {"contentType": "html", "content": content},
        "createdDateTime": f"2024-01-01T00:{minute}:00Z",
        "subject": None,
    }


def channel_steps():
    root = post("101", "ada", "Ada", "<p>Hello</p>", "00")
    root["subject"] = "Plan"
    root["replies"] = [post("102", "me", "Me", "<p>Yes</p>", "01")]
    root["replies"].append(post("105", "fallback", "", "<p>More</p>", "02"))
    yield TEAMS, "graph", None, 200, {"value": [{"id": "team 1", "displayName": "Tools"}]}
    yield CHANNELS, "graph", None, 200, {"value": [{"id": "19:dev@thread", "displayName": "Dev"}]}
    yield POSTS + "?$expand=replies", "graph", None, 200, {"value": [root]}
    create = {"subject": 'New "plan"', "body": {"contentType": "html", "content": "<p>Hi</p>"}}
    yield POSTS, "graph", create, 201, {"id": "103"}
    reply = {"body": {"contentType": "html", "content": "<p>Done</p>"}}
    yield POSTS + "/103/replies", "graph", reply, 201, {"id": "104"}
    yield TEAMS, "graph", None, 401, {"value": []}


def results(kind, source):
    rows = [{"Source": source}]
    return {"EntitySets": [{"EntityType": kind, "ResultSets": [{"Error": None, "Results": rows}]}]}


def search_steps():
    message = {
        "InternetMessageId": 123,
        "ClientThreadId": "chat-1",
        "Sender": {"EmailAddress": {"Name": "Ada"}},
        "ConversationTopic": "Tools",
        "Preview": "<b>Plan</b>",
    }
    expression = (
        "hasattachment:yes AND mentions:meid AND NOT (isClientSoftDeleted:TRUE) "
        '(Extension_SkypeSpaces_ConversationPost_Extension_FromSkypeInternalId_String:8:orgid:ada) AND my "plan"'
    )
    yield QUERY, "search", ("Message", 'my "plan"', expression), 200, results("Conversation", message)
    ada = {"MRI": "8:orgid:ada", "DisplayName": "Ada", "EmailAddresses": ["ada@example.org"]}
    yield QUERY, "search", ("People", "Ada", "Ada"), 200, results("People", ada)
    user = {"objectId": "ada", "displayName": "Ada Lovelace", "userPrincipalName": "ada@example.org"}
    users = [user, dict(user, mri="8:orgid:ada"), dict(user, objectId="me-id"),
             dict(user, objectId="disabled", accountEnabled=False)]
    yield DIRECTORY, "directory", "Ada", 200, {"value": users}
    chat = {
        "members": [{"id": "8:orgid:" + oid, "role": "Admin"} for oid in ("me-id", "ada")],
        "properties": {"threadType": "chat", "chatFilesIndexId": 2, "fixedRoster": True, "uniquerosterthread": True},
    }
    yield "/v1/threads", "messaging", chat, 201, {"id": "new-thread"}
    yield QUERY, "search", ("Message", "expired", "NOT (isClientSoftDeleted:TRUE) expired"), 401, {}
    failure = {"EntitySets": [{"EntityType": "People", "ResultSets": [{"Error": {"code": "failed"}, "Results": []}]}]}
    yield QUERY, "search", ("People", "failed", "failed"), 200, failure


def check_query(body, expected):
    kind, term, expression = expected
    entity, = body["entityRequests"]
    assert entity["entityType"] == kind
    assert entity["query"] == {"displayQueryString": term, "queryString": expression}
    assert entity["from"] == 0 and entity["size"] == 25
    assert entity["contentSources"] == (["Teams"] if kind == "Message" else ["Exchange"])
    assert body["scenario"]["Name"] == "powerbar"


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def handle_request(self):
        try:
            path, token, expected, status, payload = self.server.steps.pop(0)
            assert self.path == path, (self.path, path)
            assert self.command == ("GET" if expected is None else "POST")
            assert self.headers.get("Authorization") == "Bearer mock-" + token
            raw = self.rfile.read(int(self.headers.get("Content-Length", 0)))
            if expected is None:
                assert not raw
            else:
                assert self.headers.get_content_type() == "application/json"
                if path == QUERY:
                    check_query(json.loads(raw), expected)
                elif path == DIRECTORY:
                    assert raw.decode() == expected
                else:
                    assert json.loads(raw) == expected, raw
        except Exception as error:
            self.server.errors.append(error)
            status, payload = 500, {}
        data = json.dumps(payload).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    do_GET = do_POST = handle_request


def run(name, steps):
    with ThreadingHTTPServer(("127.0.0.1", 0), Handler) as server:
        server.steps = list(steps)
        server.errors = []
        worker = threading.Thread(target=server.serve_forever)
        worker.start()
        try:
            url = f"http://127.0.0.1:{server.server_port}"
            result = subprocess.run([BINARY, "--e2e-" + name, url], capture_output=True, text=True, timeout=30)
        finally:
            server.shutdown()
            worker.join()
        if server.errors:
            raise server.errors[0]
        assert result.returncode == 0, (name, result.returncode, result.stdout, result.stderr)
        assert not server.steps, server.steps
        assert result.stdout.strip() == name + " ok", result.stdout
        print(result.stdout.strip())


if __name__ == "__main__":
    run("channels", channel_steps())
    run("search", search_steps())
