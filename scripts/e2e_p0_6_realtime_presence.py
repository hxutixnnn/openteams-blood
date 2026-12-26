import base64
import hashlib
import json
import socket
import struct
import subprocess
import threading
import uuid
from concurrent.futures import ThreadPoolExecutor
from http.client import parse_headers
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer


HOST = "127.0.0.1"
SURL = "https://push.invalid/endpoint"
AUTH = "Bearer mock-messaging"
ADA = "8:orgid:ada"
ME = "8:orgid:me"
FETCH = "/v1/presence/getpresence/"


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def do_POST(self):
        data = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        self.server.calls.append((self.command, self.path, self.headers, data))
        code = 200
        body = b""
        if self.path == FETCH:
            if len(self.server.calls) == 5:
                code = 401
            else:
                presence = dict(availability="Busy", note=dict(message="<p>Focus</p>"),
                                calendarData=dict(isOutOfOffice=True, outOfOfficeNote="<b>Away</b>"))
                body = json.dumps([dict(mri=ADA, status=20000, presence=presence),
                                   dict(mri=ME, status=40000, presence=presence),
                                   dict(mri="other", status=20000, presence=presence)]).encode()
        self.send_response(code)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    do_PUT = do_POST


def send(conn, text):
    data = text.encode()
    size = len(data)
    length = bytes([size]) if size < 126 else struct.pack("!BH", 126, size)
    conn.sendall(b"\x81" + length + data)


def receive(stream):
    opcode, size = struct.unpack("!BB", stream.read(2))
    assert opcode == 129 and size & 128
    size &= 127
    if size == 126:
        size, = struct.unpack("!H", stream.read(2))
    elif size == 127:
        size, = struct.unpack("!Q", stream.read(8))
    assert size <= 1048576
    mask = stream.read(4)
    payload = stream.read(size)
    assert len(payload) == size
    return bytes(b ^ mask[i % 4] for i, b in enumerate(payload)).decode()


def events():
    common = dict(conversationLink="/conversations/19%3A%72oom%3Bthread", imdisplayname="Ada",
                  **{"from": "/users/" + ADA})
    yield "NewMessage", dict(common, id="123", messagetype="RichText/Html", content="<b>Hello</b>")
    yield "NewMessage", dict(common, messagetype="Control/Typing")
    for user, horizon in [(ME, "1712345678901;1"), (ADA, 1712345678901)]:
        content = json.dumps(dict(user=user, consumptionhorizon=horizon))
        yield "NewMessage", dict(common, messagetype="ThreadActivity/MemberConsumptionHorizonUpdate", content=content)
    yield "PresenceUpdate", dict(mri=ADA, presence=dict(availability="Busy"))
    yield "ThreadUpdate", dict(id="19:room")
    yield "NewMessage", dict(common, id="123", messagetype="Text", content="Hello",
                             properties=dict(mentions=json.dumps([dict(mri=ME)])))


def exchange(listener, calls):
    conn, _ = listener.accept()
    with conn, conn.makefile("rb") as stream:
        conn.settimeout(6)
        assert stream.readline().startswith(b"GET /v4/c ")
        key = parse_headers(stream)["Sec-WebSocket-Key"]
        digest = hashlib.sha1((key + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11").encode()).digest()
        conn.sendall(b"HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n"
                     b"Sec-WebSocket-Accept: " + base64.b64encode(digest) + b"\r\n\r\n")
        send(conn, "1::")
        auth = receive(stream)
        assert auth.startswith("5:::") and json.loads(auth[4:]) == dict(
            name="user.authenticate", args=[dict(headers={"Authorization": AUTH, "X-Ms-Test-User": "False",
                                                          "X-MS-Migration": "True"})]), auth
        send(conn, "5:9::" + json.dumps(dict(name="trouter.connected", args=[dict(surl=SURL, ttl="3600")])))
        assert receive(stream) == "6:::9"
        send(conn, "2::")
        assert receive(stream) == "2::"
        method, path, headers, data = calls[0]
        assert (method, path) == ("POST", "/register")
        assert headers["X-MS-Migration"] == "True" and headers["X-Ms-Test-User"] == "False"
        assert uuid.UUID(data["registrationId"]).version == 4
        assert data["clientDescription"]["appId"] == "TeamsCDLWebWorker"
        assert data["transports"] == dict(TROUTER=[dict(context="", path=SURL, ttl=3600)])
        send(conn, "3:::" + json.dumps(dict(shortUrl="messaging", id=0, body="{")))
        malformed = receive(stream)
        assert malformed.startswith("3:::") and json.loads(malformed[4:])["id"] == 0
        for i, (typ, resource) in enumerate(events(), 1):
            route = dict(shortUrl="messaging") if i % 2 else dict(url="/endpoint/messaging")
            headers = {"MS-CV": "abc", "trouter-request": "req", "trouter-is-broadcast": "true"}
            body = json.dumps(dict(resourceType=typ, resource=resource))
            send(conn, "3:::" + json.dumps(dict(route, id=str(i) if i % 2 else i, body=body, headers=headers)))
            frame = receive(stream)
            assert frame.startswith("3:::"), frame
            ack = json.loads(frame[4:])
            headers["MS-CV"] = "abc.0"
            assert json.loads(ack["headers"].pop("trouter-client"))["cd"] >= 0
            assert ack == dict(id=i, status=200, headers=headers, body=""), ack
        send(conn, "0::")


def run(mode, *args):
    process = subprocess.run(["./openteams-blood", "--e2e-" + mode, *args], capture_output=True,
                             text=True, timeout=15)
    assert process.returncode == 0, process
    assert mode + " ok" in process.stdout, process


def main():
    with ThreadingHTTPServer((HOST, 0), Handler) as http:
        http.calls = []
        base = f"http://{HOST}:{http.server_port}"
        thread = threading.Thread(target=http.serve_forever)
        thread.start()
        try:
            with socket.create_server((HOST, 0)) as listener, ThreadPoolExecutor(1) as pool:
                listener.settimeout(8)
                job = pool.submit(exchange, listener, http.calls)
                try:
                    run("realtime", f"ws://{HOST}:{listener.getsockname()[1]}/v4/c", base + "/register")
                finally:
                    job.result()
            assert http.calls[0][2]["Authorization"] == AUTH
            print("PASS realtime auth register ping-pong incoming mention typing receipts presence refresh ACKs disconnect")
            run("presence", base)
            ids = [dict(mri=ADA), dict(mri=ME)]
            assert all(h["Authorization"] == AUTH for _, _, h, _ in http.calls)
            assert [(m, p, d) for m, p, _, d in http.calls[1:]] == [
                ("POST", FETCH, ids),
                ("PUT", "/v1/me/forceavailability/", dict(availability="Available")),
                ("PUT", "/v1/me/publishnote", dict(message="<p>A &amp; B</p>", expiry="2027-01-01T00:00:00Z")),
                ("POST", FETCH, ids)]
            print("PASS presence fetch availability note 401")
        finally:
            http.shutdown()
            thread.join()


if __name__ == "__main__":
    main()
