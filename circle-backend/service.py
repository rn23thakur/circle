"""What the small web services for the app have in common (vault.py, translate.py).

Only people who are signed in may use them. The app sends an OpenID token, which proves who
someone is without giving access to their account, and Synapse checks it.
"""

import hashlib
import json
import logging
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

import httpx

log = logging.getLogger("service")

REMEMBER_SECONDS = 10 * 60  # don't ask Synapse about the same token every time


class SignIn:
    def __init__(self, homeserver: str):
        self.homeserver = homeserver
        self.known: dict[bytes, float] = {}

    def check(self, token: str) -> bool:
        now, key = time.monotonic(), hashlib.sha256(token.encode()).digest()
        if self.known.get(key, 0) > now:
            return True
        response = httpx.get(
            f"{self.homeserver}/_matrix/federation/v1/openid/userinfo",
            params={"access_token": token},
        )
        if response.status_code != 200 or not response.json().get("sub"):
            return False
        self.known = {k: until for k, until in list(self.known.items()) if until > now}
        self.known[key] = now + REMEMBER_SECONDS
        return True


def make_handler(path: str, file_types, max_bytes: int, sign_in: SignIn, work):
    """`work` gets the data and its type, and returns the answer as a dict."""

    class Handler(BaseHTTPRequestHandler):
        timeout = 60  # for slow uploads

        def do_POST(self) -> None:
            if self.path != path:
                return self.answer(404)
            file_type = self.headers.get("Content-Type", "").split(";")[0].strip().lower()
            length = self.headers.get("Content-Length", "")
            if file_type not in file_types:
                return self.answer(415)
            if not length.isdecimal() or not 0 < int(length) <= max_bytes:
                return self.answer(413)
            scheme, _, token = self.headers.get("Authorization", "").partition(" ")
            try:
                if scheme != "Bearer" or not token or not sign_in.check(token):
                    return self.answer(401)
                self.answer(200, work(self.rfile.read(int(length)), file_type))
            except Exception as error:  # the app then does without
                log.warning("Could not answer %s: %r", path, error)
                self.answer(502)

        def answer(self, status: int, body: dict | None = None) -> None:
            data = json.dumps(body or {}).encode()
            self.send_response(status)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(data)))
            self.end_headers()
            self.wfile.write(data)

        def log_message(self, *args) -> None:
            pass  # no log of who does what

    return Handler


def serve(port: int, handler) -> None:
    logging.basicConfig(level=logging.INFO, format="%(asctime)s %(name)s %(levelname)s %(message)s")
    logging.getLogger("httpx").setLevel(logging.WARNING)  # its log would show tokens
    log.info("Ready")
    ThreadingHTTPServer(("0.0.0.0", port), handler).serve_forever()
