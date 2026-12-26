import base64
import http.server
import json
import os
import shutil
import subprocess
import threading
import time
import urllib.parse

EXPECTED_CLIENT_ID = "5e3ce6c0-2b1f-4285-8d4b-75ee78787346"
EXPECTED_ORIGIN = "https://teams.cloud.microsoft"
EXPECTED_SCOPES = [
    ("https://chatsvcagg.teams.microsoft.com/.default", "csa", "rt-1"),
    ("https://ic3.teams.office.com/.default", "ic3", "rt-2"),
    ("https://outlook.office.com/.default", "search", "rt-3"),
    ("https://api.spaces.skype.com/.default", "directory", "rt-4"),
    ("https://graph.microsoft.com/.default", "graph", "rt-5"),
    ("https://presence.teams.microsoft.com/.default", "presence", "rt-6"),
]

STATE = {
    "fail_mode": False,
    "calls": [],
    "errors": [],
    "user_agents": [],
}


def make_jwt(claims):
    header = base64.urlsafe_b64encode(json.dumps({"alg": "none", "typ": "JWT"}).encode("utf-8")).rstrip(b"=").decode("ascii")
    payload = base64.urlsafe_b64encode(json.dumps(claims).encode("utf-8")).rstrip(b"=").decode("ascii")
    return f"{header}.{payload}.sig"


def build_teams_html():
    exp = int(time.time()) + 3600
    oid = "oid-e2e-web"
    tid = "tid-e2e-web"
    home_id = f"{oid}.{tid}"
    csa_jwt = make_jwt({"oid": oid, "tid": tid, "name": "WebKit E2E User", "aud": "https://chatsvcagg.teams.microsoft.com"})
    ic3_jwt = make_jwt({"oid": oid, "tid": tid, "aud": "https://ic3.teams.office.com"})
    search_jwt = make_jwt({"oid": oid, "tid": tid, "aud": "https://outlook.office.com"})
    dir_jwt = make_jwt({"oid": oid, "tid": tid, "aud": "https://api.spaces.skype.com"})

    entries = {
        f"msal.2|{home_id}|accesstoken|{EXPECTED_CLIENT_ID}|{tid}|https://chatsvcagg.teams.microsoft.com/": json.dumps({
            "clientId": EXPECTED_CLIENT_ID,
            "homeAccountId": home_id,
            "secret": csa_jwt,
            "expiresOn": str(exp),
        }),
        f"msal.2|{home_id}|accesstoken|{EXPECTED_CLIENT_ID}|{tid}|https://ic3.teams.office.com/": json.dumps({
            "clientId": EXPECTED_CLIENT_ID,
            "homeAccountId": home_id,
            "secret": ic3_jwt,
            "expiresOn": str(exp),
        }),
        f"msal.2|{home_id}|accesstoken|{EXPECTED_CLIENT_ID}|{tid}|https://outlook.office.com/": json.dumps({
            "clientId": EXPECTED_CLIENT_ID,
            "homeAccountId": home_id,
            "secret": search_jwt,
            "expiresOn": str(exp),
        }),
        f"msal.2|{home_id}|accesstoken|{EXPECTED_CLIENT_ID}|{tid}|https://api.spaces.skype.com/": json.dumps({
            "clientId": EXPECTED_CLIENT_ID,
            "homeAccountId": home_id,
            "secret": dir_jwt,
            "expiresOn": str(exp),
        }),
        f"msal.2|{home_id}|refreshtoken|{EXPECTED_CLIENT_ID}||": json.dumps({
            "clientId": EXPECTED_CLIENT_ID,
            "homeAccountId": home_id,
            "secret": "rt-webkit-seed",
        }),
        f"user.{oid}.Discover.DISCOVER-REGION-GTM": json.dumps({
            "item": {
                "chatSvcAggAfd": "https://teams.cloud.microsoft/api/csa/amer",
                "chatServiceAfd": "https://amer.ng.msg.teams.microsoft.com",
                "middleTier": "https://teams.cloud.microsoft/api/mt",
            }
        }),
    }
    js_entries = json.dumps(entries)
    return (
        "<!doctype html><html><body><script>"
        f"const entries = {js_entries};"
        "localStorage.clear();"
        "for (const [k, v] of Object.entries(entries)) { localStorage.setItem(k, v); }"
        "</script>ok</body></html>"
    ).encode("utf-8")


class MockTeamsHandler(http.server.BaseHTTPRequestHandler):
    def log_message(self, format, *args):
        return

    def do_GET(self):
        ua = self.headers.get("User-Agent", "")
        STATE["user_agents"].append({"path": self.path, "ua": ua})
        if self.path == "/teams":
            body = build_teams_html()
            self.send_response(200)
            self.send_header("Content-Type", "text/html; charset=utf-8")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)
            return
        if self.path == "/redirect-login":
            self.send_response(302)
            self.send_header("Location", "/login.microsoftonline.com/common/oauth2/authorize")
            self.end_headers()
            return
        if self.path == "/login.microsoftonline.com/common/oauth2/authorize":
            body = b"<!doctype html><html><body>login</body></html>"
            self.send_response(200)
            self.send_header("Content-Type", "text/html; charset=utf-8")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)
            return
        if self.path == "/blank":
            body = b"<!doctype html><html><body>blank</body></html>"
            self.send_response(200)
            self.send_header("Content-Type", "text/html; charset=utf-8")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)
            return
        self.send_response(404)
        self.end_headers()

    def do_POST(self):
        if self.path != "/tenant-e2e/oauth2/v2.0/token":
            STATE["errors"].append(f"unexpected path: {self.path}")
            self.send_response(404)
            self.end_headers()
            return

        origin = self.headers.get("Origin", "")
        content_type = self.headers.get("Content-Type", "")
        if origin != EXPECTED_ORIGIN:
            STATE["errors"].append(f"bad Origin: {origin}")
        if "application/x-www-form-urlencoded" not in content_type:
            STATE["errors"].append(f"bad Content-Type: {content_type}")

        length = int(self.headers.get("Content-Length", "0"))
        raw = self.rfile.read(length).decode("utf-8")
        form = urllib.parse.parse_qs(raw, keep_blank_values=True)
        client_id = form.get("client_id", [""])[0]
        grant_type = form.get("grant_type", [""])[0]
        refresh_token = form.get("refresh_token", [""])[0]
        scope = form.get("scope", [""])[0]

        if client_id != EXPECTED_CLIENT_ID:
            STATE["errors"].append(f"bad client_id: {client_id}")
        if grant_type != "refresh_token":
            STATE["errors"].append(f"bad grant_type: {grant_type}")

        STATE["calls"].append({"scope": scope, "refresh_token": refresh_token})

        if STATE["fail_mode"]:
            body = json.dumps({"error": "invalid_grant"}).encode("utf-8")
            self.send_response(400)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)
            return

        idx = len(STATE["calls"]) - 1
        if idx >= len(EXPECTED_SCOPES):
            STATE["errors"].append(f"extra call index {idx}: {scope}")
            self.send_response(400)
            self.end_headers()
            return

        exp_scope, label, next_rt = EXPECTED_SCOPES[idx]
        exp_rt = "rt-initial" if idx == 0 else EXPECTED_SCOPES[idx - 1][2]
        if scope != exp_scope:
            STATE["errors"].append(f"scope mismatch at {idx}: got {scope}, want {exp_scope}")
        if refresh_token != exp_rt:
            STATE["errors"].append(f"refresh_token mismatch at {idx}: got {refresh_token}, want {exp_rt}")

        body = json.dumps({
            "access_token": f"tok-{label}-new",
            "refresh_token": next_rt,
            "expires_in": 3600,
        }).encode("utf-8")
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)


def run_json_step(cmd, timeout=20):
    res = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout)
    if res.returncode != 0:
        raise AssertionError(f"command failed ({res.returncode}): {cmd}\nstdout: {res.stdout}\nstderr: {res.stderr}")
    lines = [l for l in res.stdout.strip().splitlines() if l.strip()]
    if not lines:
        raise AssertionError(f"empty stdout for {cmd}")
    return json.loads(lines[-1])


def main():
    root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    binary = os.path.join(root, "openteams-blood")
    render_path = os.path.join(root, "p0-2-render.png")
    shared_path = "/Users/tienguyen/OpenBot/Shared/openteams-blood-p0-2.png"

    server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), MockTeamsHandler)
    port = server.server_address[1]
    base_url = f"http://127.0.0.1:{port}"
    thread = threading.Thread(target=server.serve_forever, daemon=True)
    thread.start()

    try:
        ok_json = run_json_step([binary, "--e2e-auth-renew", base_url])
        if STATE["errors"]:
            raise AssertionError(f"mock server validation errors: {STATE['errors']}")
        assert len(STATE["calls"]) == 6, STATE["calls"]
        assert ok_json["ok"] is True and ok_json["tier"] == "Live" and ok_json["refresh"] == "rt-6", ok_json
        assert ok_json["csa"] == "tok-csa-new" and ok_json["messaging"] == "tok-ic3-new", ok_json
        assert ok_json["search"] == "tok-search-new" and ok_json["directory"] == "tok-directory-new", ok_json
        assert ok_json["graph"] == "tok-graph-new" and ok_json["presence"] == "tok-presence-new", ok_json
        print(f"PASS renew-5-scopes: {json.dumps(ok_json)}")

        STATE["fail_mode"] = True
        STATE["calls"] = []
        STATE["errors"] = []
        fail_json = run_json_step([binary, "--e2e-auth-renew-fail", base_url])
        if STATE["errors"]:
            raise AssertionError(f"mock server fail-mode errors: {STATE['errors']}")
        assert len(STATE["calls"]) == 1, STATE["calls"]
        assert fail_json["ok"] is True and fail_json["fallback1"] == "SilentWebAuth" and fail_json["fallback2"] == "VisibleSignIn", fail_json
        print(f"PASS renew-fail-fallback: {json.dumps(fail_json)}")

        ephemeral_service = f"OpenTeamsBloodE2E-{os.getpid()}-{int(time.time())}"
        kc_json = run_json_step([binary, "--e2e-keychain", ephemeral_service])
        assert kc_json["ok"] is True and kc_json["service"] == ephemeral_service and kc_json["cleared"] is True, kc_json
        print(f"PASS keychain-roundtrip: {json.dumps(kc_json)}")

        STATE["user_agents"] = []
        wv_json = run_json_step([binary, "--e2e-webview", f"{base_url}/teams", base_url])
        assert wv_json["ok"] is True and wv_json["oid"] == "oid-e2e-web" and wv_json["tid"] == "tid-e2e-web", wv_json
        assert wv_json["name"] == "WebKit E2E User" and wv_json["csa_base"] == "https://teams.cloud.microsoft/api/csa/amer", wv_json
        teams_uas = [x["ua"] for x in STATE["user_agents"] if x["path"] == "/teams"]
        assert teams_uas and "Safari/605.1.15" in teams_uas[0], STATE["user_agents"]
        print(f"PASS webview-silent-scrape: {json.dumps(wv_json)}")

        redir_json = run_json_step([binary, "--e2e-webview-redirect", f"{base_url}/redirect-login", base_url])
        assert redir_json["ok"] is True and redir_json["result"] == -1, redir_json
        print(f"PASS webview-silent-redirect: {json.dumps(redir_json)}")

        vis_json = run_json_step([binary, "--e2e-visible-signin", f"{base_url}/teams", base_url])
        assert vis_json["ok"] is True and vis_json["oid"] == "oid-e2e-web" and vis_json["has_rt"] is True, vis_json
        print(f"PASS webview-visible-signin: {json.dumps(vis_json)}")

        close_json = run_json_step([binary, "--e2e-visible-close", f"{base_url}/blank", base_url])
        assert close_json["ok"] is True and close_json["result"] == -1, close_json
        print(f"PASS webview-visible-close: {json.dumps(close_json)}")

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
