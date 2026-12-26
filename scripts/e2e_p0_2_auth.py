import http.server
import json
import os
import shutil
import subprocess
import sys
import threading
import urllib.parse

EXPECTED_CLIENT_ID = "5e3ce6c0-2b1f-4285-8d4b-75ee78787346"
EXPECTED_ORIGIN = "https://teams.cloud.microsoft"
EXPECTED_SCOPES = [
    ("https://chatsvcagg.teams.microsoft.com/.default", "csa", "rt-1"),
    ("https://ic3.teams.office.com/.default", "ic3", "rt-2"),
    ("https://outlook.office.com/.default", "search", "rt-3"),
    ("https://api.spaces.skype.com/.default", "directory", "rt-4"),
    ("https://graph.microsoft.com/.default", "graph", "rt-5"),
]

STATE = {
    "fail_mode": False,
    "calls": [],
    "errors": [],
}


class MockTokenHandler(http.server.BaseHTTPRequestHandler):
    def log_message(self, format, *args):
        return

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


def main():
    root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    binary = os.path.join(root, "openteams-blood")
    render_path = os.path.join(root, "p0-2-render.png")
    shared_path = "/Users/tienguyen/OpenBot/Shared/openteams-blood-p0-2.png"

    server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), MockTokenHandler)
    port = server.server_address[1]
    base_url = f"http://127.0.0.1:{port}"
    thread = threading.Thread(target=server.serve_forever, daemon=True)
    thread.start()

    try:
        res_ok = subprocess.run(
            [binary, "--e2e-auth-renew", base_url],
            capture_output=True,
            text=True,
            timeout=15,
        )
        if res_ok.returncode != 0:
            raise AssertionError(f"renew e2e failed ({res_ok.returncode}): {res_ok.stdout} {res_ok.stderr}")
        if STATE["errors"]:
            raise AssertionError(f"mock server validation errors: {STATE['errors']}")
        if len(STATE["calls"]) != 5:
            raise AssertionError(f"expected 5 scope exchanges, got {len(STATE['calls'])}")
        ok_json = json.loads(res_ok.stdout.strip().splitlines()[-1])
        assert ok_json["ok"] is True, ok_json
        assert ok_json["tier"] == "Live", ok_json
        assert ok_json["csa"] == "tok-csa-new", ok_json
        assert ok_json["messaging"] == "tok-ic3-new", ok_json
        assert ok_json["search"] == "tok-search-new", ok_json
        assert ok_json["directory"] == "tok-directory-new", ok_json
        assert ok_json["graph"] == "tok-graph-new", ok_json
        assert ok_json["refresh"] == "rt-5", ok_json
        print(f"PASS renew-5-scopes: {json.dumps(ok_json)}")

        STATE["fail_mode"] = True
        STATE["calls"] = []
        STATE["errors"] = []

        res_fail = subprocess.run(
            [binary, "--e2e-auth-renew-fail", base_url],
            capture_output=True,
            text=True,
            timeout=15,
        )
        if res_fail.returncode != 0:
            raise AssertionError(f"renew-fail e2e failed ({res_fail.returncode}): {res_fail.stdout} {res_fail.stderr}")
        if STATE["errors"]:
            raise AssertionError(f"mock server fail-mode errors: {STATE['errors']}")
        if len(STATE["calls"]) != 1:
            raise AssertionError(f"expected 1 failed CSA attempt, got {len(STATE['calls'])}")
        fail_json = json.loads(res_fail.stdout.strip().splitlines()[-1])
        assert fail_json["ok"] is True, fail_json
        assert fail_json["fallback1"] == "SilentWebAuth", fail_json
        assert fail_json["fallback2"] == "VisibleSignIn", fail_json
        print(f"PASS renew-fail-fallback: {json.dumps(fail_json)}")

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
