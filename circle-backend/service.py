"""What the small web services for the app have in common (vault.py, translate.py, phones.py).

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
        self.known: dict[bytes, tuple[float, str]] = {}

    def user(self, token: str) -> str | None:
        """Who the token belongs to, or None if it is not valid."""
        now, key = time.monotonic(), hashlib.sha256(token.encode()).digest()
        until, user = self.known.get(key, (0, ""))
        if until > now:
            return user
        response = httpx.get(
            f"{self.homeserver}/_matrix/federation/v1/openid/userinfo",
            params={"access_token": token},
        )
        user = response.json().get("sub") if response.status_code == 200 else None
        if not user:
            return None
        self.known = {k: v for k, v in list(self.known.items()) if v[0] > now}
        self.known[key] = (now + REMEMBER_SECONDS, user)
        return user


def make_handler(path: str, file_types, max_bytes: int, sign_in: SignIn, work, personal=False):
    """`work` gets the data and its type, and returns the answer as a dict.

    With `personal`, it gets the ID of the user instead of the type.
    """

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
                user = sign_in.user(token) if scheme == "Bearer" and token else None
                if not user:
                    return self.answer(401)
                data = self.rfile.read(int(length))
                self.answer(200, work(data, user if personal else file_type))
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
