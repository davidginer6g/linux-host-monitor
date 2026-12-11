"""Fake Telegram Bot API for the demo and the integration tests.

POST /bot<token>/sendMessage  -> stores the message, answers like Telegram
GET  /messages                -> JSON list of every message received

Lets you see alerts without creating a real bot or sending real messages.
"""

import json
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs

messages: list[dict[str, str]] = []


class Handler(BaseHTTPRequestHandler):
    def _reply(self, status: int, body: object) -> None:
        data = json.dumps(body).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def do_POST(self) -> None:
        if not self.path.endswith("/sendMessage"):
            self._reply(404, {"ok": False, "description": "Not Found"})
            return
        length = int(self.headers.get("Content-Length", 0))
        form = parse_qs(self.rfile.read(length).decode())
        message = {
            "chat_id": form.get("chat_id", [""])[0],
            "text": form.get("text", [""])[0],
        }
        messages.append(message)
        print(f"telegram-mock received: {message['text']}", flush=True)
        self._reply(200, {"ok": True, "result": message})

    def do_GET(self) -> None:
        if self.path == "/messages":
            self._reply(200, messages)
        else:
            self._reply(404, {"ok": False})

    def log_message(self, format: str, *args: object) -> None:
        pass  # keep container logs to the received messages only


if __name__ == "__main__":
    ThreadingHTTPServer(("0.0.0.0", 8080), Handler).serve_forever()
