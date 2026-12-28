import json
import socket
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from types import SimpleNamespace

import httpx
import pytest
from sarvamai.environment import SarvamAIEnvironment

import sarvam
from sarvam import Sarvam
from service import SignIn, make_handler
from vault import FILE_TYPES, FOLDERS, MAX_BYTES, PATH, TYPES, Vault, choose


def serve(handler):
    server = ThreadingHTTPServer(("127.0.0.1", 0), handler)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    return server, f"http://127.0.0.1:{server.server_port}"


def result(type=None, suggested=None):
    return SimpleNamespace(
        type=type, suggested_type=SimpleNamespace(name=suggested) if suggested else None
    )


def test_sarvam_allows_twenty_types():
    assert len(TYPES) == len(FOLDERS) == 20


def test_choose():
    assert choose(result("PAN card")) == {"folder": "identity", "name": "PAN card"}
    assert choose(result(suggested="wedding_invitation")) == {
        "folder": "other", "name": "Wedding invitation"
    }  # fmt: skip
    assert choose(result()) == {"folder": "other", "name": None}
    assert choose(result("made up")) == {"folder": "other", "name": None}


@pytest.fixture
def service():
    sent = []

    class Synapse(BaseHTTPRequestHandler):
        def do_GET(self):
            ok = self.path == "/_matrix/federation/v1/openid/userinfo?access_token=good"
            self.send_response(200 if ok else 401)
            self.end_headers()
            self.wfile.write(json.dumps({"sub": "@ram:x"} if ok else {}).encode())

        def log_message(self, *args):
            pass

    def classify(file, types):
        sent.append(file)
        if file[1] == b"broken":
            raise RuntimeError("down")
        return result("Prescription")

    synapse, homeserver = serve(Synapse)
    server, url = serve(
        make_handler(PATH, FILE_TYPES, MAX_BYTES, SignIn(homeserver), Vault(classify).sort)
    )

    def post(data=b"%PDF", token="good", type="application/pdf", path="/vault/classify"):
        headers = {"Authorization": f"Bearer {token}", "Content-Type": type}
        return httpx.post(url + path, content=data, headers=headers)

    yield SimpleNamespace(post=post, sent=sent, url=url)
    server.shutdown()
    synapse.shutdown()


def test_sorts_a_document(service):
    response = service.post()
    assert (response.status_code, response.json()) == (
        200, {"folder": "health", "name": "Prescription"}
    )  # fmt: skip
    assert service.sent == [("document.pdf", b"%PDF", "application/pdf")]


def test_refuses_strangers_and_wrong_files(service):
    assert service.post(token="bad").status_code == 401
    assert httpx.post(
        service.url + "/vault/classify", content=b"x", headers={"Content-Type": "image/png"}
    ).status_code == 401  # fmt: skip
    assert service.post(type="text/html").status_code == 415
    assert service.post(data=b"").status_code == 413
    assert service.post(path="/other").status_code == 404
    assert service.sent == []
    with socket.create_connection(("127.0.0.1", httpx.URL(service.url).port)) as connection:
        connection.sendall(
            b"POST /vault/classify HTTP/1.1\r\nContent-Type: image/png\r\n"
            b"Content-Length: %d\r\n\r\n" % (MAX_BYTES + 1)
        )
        assert b" 413 " in connection.recv(100)


def test_says_when_sarvam_fails(service):
    assert service.post(data=b"broken").status_code == 502


def test_asks_sarvam(monkeypatch):
    """The real SDK against a stand-in that answers as Sarvam's documentation says."""
    monkeypatch.setattr(sarvam.time, "sleep", lambda _: None)
    seen, statuses = [], ["accepted", "running", "completed"]

    class Api(BaseHTTPRequestHandler):
        def do_POST(self):
            body = self.rfile.read(int(self.headers["Content-Length"]))
            seen.append((self.path, self.headers["api-subscription-key"], body))
            self.reply(202, {"job_id": "j1", "status": "accepted", "status_url": "/s",
                             "results_url": "/r"})  # fmt: skip

        def do_GET(self):
            path = self.path.split("?")[0]
            if path == "/doc-ai/v1/job/j1/status":
                self.reply(200, {"job_id": "j1", "type": "classify", "status": statuses.pop(0),
                                 "created_at": "t", "updated_at": "t",
                                 "usage": {"pages_processed": 1, "pages_source": 1}})  # fmt: skip
            else:
                assert path == "/doc-ai/v1/job/j1/results"
                self.reply(200, {
                    "job_id": "j1", "type": "classify", "status": "completed",
                    "result": {"type": "Passport", "classification_status": "matched",
                               "confidence": 1, "review_reasons": [], "suggested_type": None},
                    "usage": {"pages_processed": 1, "pages_source": 1},
                })  # fmt: skip

        def reply(self, status, body):
            self.send_response(status)
            self.send_header("Content-Type", "application/json")
            self.end_headers()
            self.wfile.write(json.dumps(body).encode())

        def log_message(self, *args):
            pass

    server, url = serve(Api)
    client = Sarvam("key")
    environment = SarvamAIEnvironment.PRODUCTION
    fake = SimpleNamespace(**{**vars(environment), "base": url})
    client.client = sarvam.SarvamAI(api_subscription_key="key", environment=fake)
    answer = client.classify(("document.jpg", b"JPEG", "image/jpeg"), [("Passport", "A passport")])
    server.shutdown()
    assert choose(answer) == {"folder": "identity", "name": "Passport"}
    path, key, body = seen[0]
    assert (path, key) == ("/doc-ai/v1/job/classify", "key")
    assert b'name="file"; filename="document.jpg"' in body and b"JPEG" in body
    assert b'"type": "Passport"' in body or b'"type":"Passport"' in body
