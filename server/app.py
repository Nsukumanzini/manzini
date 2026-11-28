"""Private family chat API and optional single-origin Flutter web host."""

import argparse
from contextlib import contextmanager
from datetime import datetime, timezone
import hashlib
import hmac
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
import json
import os
from pathlib import Path
import secrets
import sqlite3
import time
from urllib.parse import urlsplit

DATABASE = os.environ.get("MANZINI_DATABASE", "family.sqlite3")
SESSION_LIFETIME = 30 * 24 * 60 * 60


@contextmanager
def database():
    connection = sqlite3.connect(DATABASE)
    connection.row_factory = sqlite3.Row
    connection.execute("PRAGMA foreign_keys = ON")
    try:
        with connection:
            yield connection
    finally:
        connection.close()


def initialize():
    with database() as db:
        db.executescript("""
            PRAGMA journal_mode = WAL;
            CREATE TABLE IF NOT EXISTS members (
                id INTEGER PRIMARY KEY,
                name TEXT NOT NULL,
                email TEXT NOT NULL UNIQUE,
                password TEXT
            );
            CREATE TABLE IF NOT EXISTS invites (
                digest TEXT PRIMARY KEY,
                member_id INTEGER NOT NULL UNIQUE REFERENCES members(id),
                expires INTEGER NOT NULL
            );
            CREATE TABLE IF NOT EXISTS sessions (
                digest TEXT PRIMARY KEY,
                member_id INTEGER NOT NULL REFERENCES members(id),
                expires INTEGER NOT NULL
            );
            CREATE TABLE IF NOT EXISTS messages (
                id INTEGER PRIMARY KEY,
                member_id INTEGER NOT NULL REFERENCES members(id),
                body TEXT NOT NULL,
                sent_at TEXT NOT NULL
            );
        """)


def digest(value):
    return hashlib.sha256(value.encode()).hexdigest()


def password_hash(password, salt=None):
    salt = salt or secrets.token_hex(16)
    key = hashlib.scrypt(password.encode(), salt=bytes.fromhex(salt),
                         n=32768, r=8, p=1, maxmem=64 * 1024 * 1024)
    return f"{salt}:{key.hex()}"


def invite(name, email):
    if not 1 <= len(name) <= 60 or not 3 <= len(email) <= 254 or "@" not in email:
        raise SystemExit("Supply a name and valid email.")
    code = secrets.token_urlsafe(24)
    with database() as db:
        db.execute("BEGIN IMMEDIATE")
        db.execute("INSERT OR IGNORE INTO members (name,email) VALUES (?,?)",
                   (name, email))
        member = db.execute("SELECT * FROM members WHERE email=?", (email,)).fetchone()
        if member["password"]:
            raise SystemExit("That email already has an active account.")
        db.execute("DELETE FROM invites WHERE member_id=?", (member["id"],))
        db.execute("INSERT INTO invites VALUES (?,?,?)",
                   (digest(code), member["id"], int(time.time()) + 7 * 86400))
    print(code)


class ApiError(Exception):
    def __init__(self, status, message):
        self.status = status
        self.message = message


class Handler(SimpleHTTPRequestHandler):
    def __init__(self, *args, **kwargs):
        super().__init__(*args, directory=self.web_root, **kwargs)

    def end_headers(self):
        if self.allowed_origin and self.headers.get("Origin") == self.allowed_origin:
            self.send_header("Access-Control-Allow-Origin", self.allowed_origin)
            self.send_header("Vary", "Origin")
        self.send_header("X-Content-Type-Options", "nosniff")
        super().end_headers()

    def do_OPTIONS(self):
        if not self.allowed_origin or self.headers.get("Origin") != self.allowed_origin:
            self.send_error(403)
            return
        self.send_response(204)
        self.send_header("Access-Control-Allow-Methods", "GET, POST, OPTIONS")
        self.send_header("Access-Control-Allow-Headers", "Authorization, Content-Type")
        self.end_headers()

    def do_GET(self):
        if urlsplit(self.path).path.startswith("/api/"):
            self.handle_api("GET")
        elif self.web_root:
            super().do_GET()
        else:
            self.send_error(404)

    def do_HEAD(self):
        if self.web_root and not urlsplit(self.path).path.startswith("/api/"):
            super().do_HEAD()
        else:
            self.send_error(404)

    def do_POST(self):
        self.handle_api("POST")

    def handle_api(self, method):
        try:
            with database() as db:
                result = self.route(db, method, urlsplit(self.path).path)
            status = 200
        except ApiError as error:
            status, result = error.status, {"error": error.message}
        except sqlite3.Error:
            status, result = 503, {"error": "The family space is temporarily unavailable."}
        encoded = json.dumps(result).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Cache-Control", "no-store")
        self.send_header("Content-Length", str(len(encoded)))
        self.end_headers()
        self.wfile.write(encoded)

    def read_json(self):
        try:
            length = int(self.headers.get("Content-Length", 0))
            if not 0 < length <= 16384:
                raise ValueError
            data = json.loads(self.rfile.read(length))
            if not isinstance(data, dict):
                raise ValueError
            return data
        except (ValueError, UnicodeError):
            raise ApiError(400, "Invalid request.") from None

    def route(self, db, method, path):
        if method == "POST" and path in ("/api/join", "/api/login"):
            return self.sign_in(db, path, self.read_json())
        if method == "GET" and path == "/api/health":
            return {"ok": True}

        token = self.headers.get("Authorization", "").removeprefix("Bearer ")
        session = db.execute("""
            SELECT members.id, members.name FROM sessions
            JOIN members ON members.id = sessions.member_id
            WHERE digest=? AND expires>?
        """, (digest(token), time.time())).fetchone()
        if session is None:
            raise ApiError(401, "Please sign in to your family space.")

        if method == "GET" and path == "/api/family":
            members = db.execute(
                "SELECT id, name FROM members WHERE password IS NOT NULL ORDER BY id"
            )
            messages = db.execute("""
                SELECT recent.*, members.name AS author FROM (
                    SELECT id, member_id, body, sent_at FROM messages
                    ORDER BY id DESC LIMIT 100
                ) recent JOIN members ON members.id = recent.member_id
                ORDER BY recent.id
            """)
            return {"me": dict(session), "members": [dict(row) for row in members],
                    "messages": [dict(row) for row in messages]}

        if method == "POST" and path == "/api/messages":
            body = self.read_json().get("body")
            if not isinstance(body, str) or not 1 <= len(body.strip()) <= 2000:
                raise ApiError(400, "Enter a message between 1 and 2,000 characters.")
            sent_at = datetime.now(timezone.utc).isoformat()
            message = db.execute("INSERT INTO messages (member_id,body,sent_at) VALUES (?,?,?)",
                                 (session["id"], body.strip(), sent_at))
            return {"id": message.lastrowid, "member_id": session["id"],
                    "author": session["name"], "body": body.strip(), "sent_at": sent_at}

        if method == "POST" and path == "/api/logout":
            db.execute("DELETE FROM sessions WHERE digest=?", (digest(token),))
            return {"ok": True}

        raise ApiError(404, "That page could not be found.")

    def sign_in(self, db, path, data):
        email, password = data.get("email"), data.get("password")
        if (not isinstance(email, str) or not 3 <= len(email.strip()) <= 254
                or not isinstance(password, str) or not 8 <= len(password) <= 128):
            raise ApiError(400, "Enter your email and an 8–128 character password.")
        email = email.strip().lower()
        now = int(time.time())
        if path == "/api/join":
            code = data.get("code")
            if not isinstance(code, str) or len(code.strip()) != 32:
                raise ApiError(400, "Enter your family invitation code.")
            db.execute("BEGIN IMMEDIATE")
            member = db.execute("""
                SELECT members.id, invites.digest FROM invites
                JOIN members ON members.id = invites.member_id
                WHERE invites.digest=? AND invites.expires>? AND members.email=?
                AND members.password IS NULL
            """, (digest(code.strip()), now, email)).fetchone()
            if member is None:
                raise ApiError(403, "That invitation is invalid, expired, or already used.")
            db.execute("UPDATE members SET password=? WHERE id=?",
                       (password_hash(password), member["id"]))
            db.execute("DELETE FROM invites WHERE digest=?", (member["digest"],))
        else:
            member = db.execute("SELECT * FROM members WHERE email=?", (email,)).fetchone()
            stored = member["password"] if member else None
            salt = stored.split(":")[0] if stored else "0" * 32
            candidate = password_hash(password, salt)
            if not hmac.compare_digest(candidate, stored or ""):
                raise ApiError(401, "That email or password does not match.")
        token = secrets.token_urlsafe(32)
        db.execute("DELETE FROM sessions WHERE expires<=?", (now,))
        db.execute("INSERT INTO sessions VALUES (?,?,?)",
                   (digest(token), member["id"], now + SESSION_LIFETIME))
        return {"token": token}


def main():
    parser = argparse.ArgumentParser()
    commands = parser.add_subparsers(dest="command", required=True)
    invite_args = commands.add_parser("invite")
    invite_args.add_argument("name")
    invite_args.add_argument("email")
    serve = commands.add_parser("serve")
    serve.add_argument("--host", default="127.0.0.1")
    serve.add_argument("--port", type=int, default=8000)
    serve.add_argument("--web-root", type=Path)
    serve.add_argument("--allow-origin", default="")
    options = parser.parse_args()
    initialize()
    if options.command == "invite":
        invite(options.name.strip(), options.email.strip().lower())
        return
    if options.web_root and not (options.web_root / "index.html").is_file():
        parser.error("--web-root must contain a Flutter web build.")
    Handler.web_root = options.web_root
    Handler.allowed_origin = options.allow_origin
    ThreadingHTTPServer((options.host, options.port), Handler).serve_forever()


if __name__ == "__main__":
    main()
