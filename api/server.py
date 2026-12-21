"""Single-host research service. No hosted model calls."""
import argparse
import json
import os
from pathlib import Path
import secrets
import subprocess
import sys
import time
from http.server import BaseHTTPRequestHandler, HTTPServer

from guidance import render_lean_turn_guidance

ROOT = Path(__file__).resolve().parents[1]
DIRECT = ROOT / ".lake/build/bin/direct"


class Invalid(Exception):
    pass


class Stream:
    def __init__(self, sid):
        self.proc = subprocess.Popen([DIRECT, "--stream"], stdin=subprocess.PIPE,
                                     stdout=subprocess.PIPE, text=True, encoding="utf8")

    def apply(self, events):
        if not isinstance(events, list) or len(events) > 128:
            raise Invalid
        self.proc.stdin.write(json.dumps(dict(reset=False, events=events), ensure_ascii=False) + "\n")
        self.proc.stdin.flush()
        packet = json.loads(self.proc.stdout.readline())
        if "error" in packet:
            raise Invalid
        return dict(handoff=packet, directive_text=render_lean_turn_guidance(packet))

    def close(self):
        self.proc.kill()
        self.proc.communicate()


def r10_factory(root):
    # Trusted local research checkout only. Never accept model paths over HTTP.
    os.environ["HF_HUB_OFFLINE"] = "1"
    sys.path.insert(0, str(root / "experiments/context"))
    from lean_safety_adapter import LeanSafetyAdapter
    from follow_reader import Reader
    adapter = LeanSafetyAdapter(root / "private/frozen-r10/r10MbVA.pt")
    reader = Reader(adapter.translator)

    class Conversation:
        def __init__(self, sid):
            self.chat = adapter.new_conversation(sid)
            self.chat.session.follow_reader = reader
            self.pending = None

        def apply(self, message):
            if not isinstance(message, str) or not message.strip():
                raise Invalid
            if self.pending is None:
                result = self.chat.before_llm_turn(message)
                self.pending = result["handoff"]
                return {k: result[k] for k in ("directive_text", "handoff")}
            self.chat.after_llm_turn(message, self.pending)
            self.pending = None
            return {"recorded": True}

        def close(self):
            self.chat.close()

    return Conversation


sessions = {}


def discard(sid):
    sessions.pop(sid)[0].close()


def dispatch(path, body):
    if path == "/v1/session" and not body:
        if len(sessions) >= 16:
            return 503, {"error": "session limit"}
        sid = secrets.token_hex(16)
        sessions[sid] = [factory(sid), 0, time.monotonic()]
        return 201, dict(session_id=sid, revision=0, mode=mode)
    sid = body.get("session_id")
    if not isinstance(sid, str) or sid not in sessions:
        return 404, {"error": "unknown or expired session"}
    chat, rev, _ = sessions[sid]
    if path == "/v1/close":
        discard(sid)
        return 200, {"closed": True}
    if type(body.get("revision")) is not int or body["revision"] != rev:
        return 409, {"error": "stale or missing revision"}
    action = "reason" if mode == "structured" or rev % 2 == 0 else "reply"
    key = "events" if mode == "structured" else ("user_message" if action == "reason" else "assistant_message")
    if path != "/v1/" + action or set(body) != {"session_id", "revision", key}:
        raise Invalid
    try:
        result = chat.apply(body[key])
        result["revision"] = rev + 1
        encoded = json.dumps(result, allow_nan=False)
    except Invalid:
        raise
    except Exception:
        discard(sid)
        raise
    sessions[sid][1:] = [rev + 1, time.monotonic()]
    return 200, json.loads(encoded)


class Server(HTTPServer):
    def service_actions(self):
        for sid, (_, _, last) in list(sessions.items()):
            if time.monotonic() - last >= 1800:
                discard(sid)


class Handler(BaseHTTPRequestHandler):
    timeout = 10

    def log_message(self, *args):
        pass

    def respond(self, code, data):
        raw = json.dumps(data).encode()
        self.send_response(code)
        self.send_header("Content-Type", "application/json")
        self.send_header("Cache-Control", "no-store")
        self.send_header("Content-Length", str(len(raw)))
        self.end_headers()
        self.wfile.write(raw)

    def do_POST(self):
        auth = self.headers.get("Authorization", "").encode()
        if not secrets.compare_digest(auth, token) or self.headers.get("Origin"):
            return self.respond(403, {"error": "local backend only"})
        try:
            size = int(self.headers.get("Content-Length", "0"))
            if not 0 < size <= 65536 or self.headers.get_content_type() != "application/json":
                raise Invalid
            raw = self.rfile.read(size)
            body = json.loads(raw.decode("utf8"))
            if not isinstance(body, dict) or len(raw) != size:
                raise Invalid
            json.dumps(body, ensure_ascii=False, allow_nan=False).encode()
        except (Invalid, ValueError, RecursionError, OSError):
            return self.respond(400, {"error": "expected JSON object up to 64 KiB"})
        try:
            status, result = dispatch(self.path, body)
        except Invalid:
            status, result = 422, {"error": "invalid payload, turn order or mode"}
        except Exception:
            status, result = 503, {"error": "engine unavailable; stop this session"}
        self.respond(status, result)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--port", type=int, default=8765)
    parser.add_argument("--r10-root", type=Path)
    args = parser.parse_args()
    secret = os.environ.get("LCR_TOKEN", "")
    if len(secret) < 32 or not secret.isascii() or not secret.isalnum():
        parser.error("Set LCR_TOKEN to a random hex string of at least 32 characters")
    token = ("Bearer " + secret).encode()
    if not args.r10_root and not DIRECT.is_file():
        parser.error("Run lake build direct first")
    mode = "r10" if args.r10_root else "structured"
    factory = r10_factory(args.r10_root.resolve()) if args.r10_root else Stream
    with Server(("127.0.0.1", args.port), Handler) as server:
        print(f"Listening on 127.0.0.1:{args.port} ({mode})", flush=True)
        try:
            server.serve_forever()
        except KeyboardInterrupt:
            pass
        finally:
            for sid in list(sessions):
                discard(sid)
