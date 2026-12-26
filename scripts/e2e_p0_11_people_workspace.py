import json
import subprocess
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
CONTACTS = "/me/contacts?$top=100&$select=id,displayName,emailAddresses,mobilePhone,businessPhones,jobTitle"
TABS = "/chats/19%3Aroom%40thread.v2/tabs"
EXPIRED = {"error": {"code": "InvalidAuthenticationToken"}}


def people():
    profile = {
        "id": "user-1", "displayName": "Ada", "mail": None, "userPrincipalName": "ada+ops@example.org",
        "jobTitle": "Engineer", "department": "Eng", "companyName": "Example", "officeLocation": "HQ",
        "businessPhones": ["123", "123"], "mobilePhone": "456",
    }
    contact = {
        "id": "c1", "displayName": "Lin", "emailAddresses": [{"address": "lin@example.org"}],
        "mobilePhone": "123", "businessPhones": ["123", "456"], "jobTitle": "Designer",
    }
    contacts = {"value": [contact, {"id": "bad", "displayName": ""}]}
    presence = {"workLocation": {"workLocationType": "Office", "source": "manual"}}
    return [
        ("GET", "/users/ada%2Bops%40example.org", None, 200, profile),
        ("GET", CONTACTS, None, 200, contacts),
        ("GET", "/me/presence", None, 200, presence),
        ("POST", "/me/presence/setManualLocation", {"workLocationType": "timeOff"}, 204, None),
        ("POST", "/me/presence/clearLocation", None, 204, None),
        ("GET", "/me/presence", None, 401, EXPIRED),
    ]


def workspace(base):
    join = "https://teams.microsoft.com/l/meetup-join/abc"
    meeting = {
        "subject": 'Design "sync"', "startDateTime": "2100-01-01T00:00:00Z",
        "endDateTime": "2100-01-01T00:45:00Z",
    }
    created = {"id": "m1", "subject": meeting["subject"], "joinWebUrl": join}
    event = {
        "id": "e1", "subject": "Planning", "onlineMeeting": {"joinUrl": join},
        "start": {"dateTime": "2100-01-01T00:00:00", "timeZone": "UTC"},
        "end": {"dateTime": "2100-01-01T00:45:00", "timeZone": "UTC"},
    }
    events = {"value": [event, {"id": "e2", "subject": "Offline", "onlineMeeting": None}]}
    email = "guest+1@example.org"
    invite = {
        "invitedUserEmailAddress": email, "inviteRedirectUrl": "https://teams.microsoft.com/",
        "sendInvitationMessage": False,
    }
    invited = {"id": "i1", "inviteRedeemUrl": "https://invite.example.org/abc", "invitedUserEmailAddress": email}
    tab = {
        "id": "t1", "displayName": "Notes", "webUrl": "https://example.org/notes",
        "teamsApp": {"displayName": "Notebook"},
    }
    bind = {"teamsApp@odata.bind": base + "/appCatalogs/teamsApps/app-42"}
    return [
        ("POST", "/me/onlineMeetings", meeting, 201, created),
        ("GET", "/me/events", None, 200, events),
        ("POST", "/invitations", invite, 201, invited),
        ("GET", TABS, None, 200, {"value": [tab]}),
        ("POST", TABS, bind, 201, {"id": "tab/2+", "displayName": "Docs"}),
        ("DELETE", TABS + "/tab%2F2%2B", None, 204, None),
        ("GET", "/me/events", None, 401, EXPIRED),
    ]


class Graph(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def handle_request(self):
        raw = self.rfile.read(int(self.headers.get("Content-Length", 0)))
        index = len(self.server.calls)
        self.server.calls.append((self.command, self.path, self.headers, raw))
        if index >= len(self.server.steps):
            self.send_error(400)
            return
        _, _, _, status, response = self.server.steps[index]
        data = json.dumps(response).encode() if response is not None else b""
        self.send_response(status)
        self.send_header("Cache-Control", "no-store")
        if data:
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    do_GET = do_POST = do_DELETE = handle_request


def run(server, mode, base, steps):
    server.steps = steps
    server.calls = []
    result = subprocess.run(["./openteams-blood", "--e2e-" + mode, base], cwd=ROOT,
                            capture_output=True, text=True, timeout=30)
    for call, expected in zip(server.calls, steps):
        method, path, headers, raw = call
        verb, route, payload, _, _ = expected
        assert (method, path) == (verb, "/v1.0" + route), (method, path, verb, route)
        assert headers.get_all("Authorization") == ["Bearer mock-graph"], path
        if payload is None:
            assert not raw, (path, raw)
        else:
            assert headers.get_content_type() == "application/json", path
            assert json.dumps(json.loads(raw), sort_keys=True) == json.dumps(payload, sort_keys=True), (path, raw)
    assert len(server.calls) == len(steps), (len(server.calls), len(steps), result)
    assert result.returncode == 0 and result.stdout.strip() == mode + " ok", result
    print(result.stdout.strip())


def main():
    with ThreadingHTTPServer(("127.0.0.1", 0), Graph) as server:
        base = f"http://127.0.0.1:{server.server_port}/v1.0"
        thread = threading.Thread(target=server.serve_forever)
        thread.start()
        try:
            run(server, "people", base, people())
            run(server, "workspace", base, workspace(base))
        finally:
            server.shutdown()
            thread.join()


if __name__ == "__main__":
    main()
