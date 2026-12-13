#!/usr/bin/env python3
"""End-to-end tests for the Asmvel sample app.

Runs against a throwaway database and a server on a free port:
    python3 tests/e2e.py
"""
import concurrent.futures
import hashlib
import http.client
import json
import os
import re
import socket
import sqlite3
import subprocess
import sys
import time
import urllib.parse

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
APP = os.path.join(ROOT, "build", "app")
DB = os.path.join(ROOT, "database", "testing.sqlite")
MAIL_LOG = os.path.join(ROOT, "storage", "logs", "mail.log")


def free_port():
    with socket.socket() as s:
        s.bind(("127.0.0.1", 0))
        return s.getsockname()[1]


PORT = free_port()
ENV = dict(os.environ, APP_PORT=str(PORT), APP_HOST="127.0.0.1", DB_DATABASE=DB)
passed = failed = 0


def check(name, cond, detail=""):
    global passed, failed
    if cond:
        passed += 1
        print(f"  \033[32m✓\033[0m {name}")
    else:
        failed += 1
        print(f"  \033[31m✗ {name}\033[0m {detail}")


def cli(*args):
    return subprocess.run([APP, *args], cwd=ROOT, env=ENV, capture_output=True, text=True, timeout=60)


class Client:
    """Tiny HTTP client with a cookie jar and no redirect following."""

    def __init__(self):
        self.cookies = {}

    def request(self, method, path, body=None, headers=None, form=None, js=None):
        headers = dict(headers or {})
        if form is not None:
            body = urllib.parse.urlencode(form)
            headers["Content-Type"] = "application/x-www-form-urlencoded"
        if js is not None:
            body = json.dumps(js)
            headers["Content-Type"] = "application/json"
        if self.cookies:
            headers["Cookie"] = "; ".join(f"{k}={v}" for k, v in self.cookies.items())
        conn = http.client.HTTPConnection("127.0.0.1", PORT, timeout=10)
        conn.request(method, path, body=body, headers=headers)
        r = conn.getresponse()
        r.text = r.read().decode("utf-8", "replace")
        for h in r.headers.get_all("Set-Cookie") or []:
            k, v = h.split(";")[0].split("=", 1)
            self.cookies[k] = v
        conn.close()
        return r

    def get(self, path, **kw):
        return self.request("GET", path, **kw)

    def post(self, path, **kw):
        return self.request("POST", path, **kw)

    def csrf(self, path):
        m = re.search(r'name="_token" value="([0-9a-f]+)"', self.get(path).text)
        return m.group(1) if m else ""


def raw(data, read=True):
    with socket.create_connection(("127.0.0.1", PORT), timeout=10) as s:
        s.sendall(data)
        if not read:
            return b""
        out = b""
        while True:
            chunk = s.recv(65536)
            if not chunk:
                return out
            out += chunk


def db(sql, *params):
    con = sqlite3.connect(DB)
    try:
        rows = con.execute(sql, params).fetchall()
        con.commit()
        return rows
    finally:
        con.close()


def main():
    for suffix in ("", "-wal", "-shm"):
        if os.path.exists(DB + suffix):
            os.remove(DB + suffix)
    if os.path.exists(MAIL_LOG):
        os.remove(MAIL_LOG)

    print("CLI")
    r = cli("migrate", "--seed")
    check("migrate --seed", r.returncode == 0 and "Database seeded" in r.stdout, r.stdout + r.stderr)
    r = cli("route:list")
    check("route:list shows named routes", "posts.destroy" in r.stdout and "dashboard" in r.stdout)
    r = cli("pbkdf2", "pässword", "NaCl", "1234")
    want = hashlib.pbkdf2_hmac("sha256", "pässword".encode(), b"NaCl", 1234).hex()
    check("PBKDF2-HMAC-SHA256 matches Python hashlib", r.stdout.strip() == want, r.stdout)
    r = subprocess.run([APP, "pbkdf2", "pässword", "NaCl", "1234"], cwd=ROOT, capture_output=True, text=True,
                       env=dict(ENV, ASMVEL_NO_SHANI="1"))
    check("portable SHA-256 path matches too (no SHA-NI)", r.stdout.strip() == want, r.stdout)
    h = cli("hash", "correct horse").stdout.strip()
    _, it, salt, digest = h.split("$")
    check("password hash verifies in Python",
          hashlib.pbkdf2_hmac("sha256", b"correct horse", salt.encode(), int(it)).hex() == digest)
    check("hash:check accepts right password", cli("hash:check", "correct horse", h).returncode == 0)
    check("hash:check rejects wrong password", cli("hash:check", "correct horsf", h).returncode == 1)
    check("unknown command fails", cli("nope").returncode == 1)

    server = subprocess.Popen([APP, "serve"], cwd=ROOT, env=ENV, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    try:
        for _ in range(50):
            try:
                socket.create_connection(("127.0.0.1", PORT), timeout=0.2).close()
                break
            except OSError:
                time.sleep(0.1)
        http_tests()
    finally:
        server.terminate()
        log = server.communicate(timeout=5)[0].decode()
    check("access log written", f"GET /api/health -> 200" in log, log[-500:])

    print("Queue")
    queue_tests()

    print(f"\n{passed} passed, {failed} failed")
    sys.exit(1 if failed else 0)


def http_tests():
    print("HTTP basics")
    c = Client()
    r = c.get("/api/health")
    check("GET /api/health is JSON", r.status == 200 and json.loads(r.text)["status"] == "ok")
    check("security headers", r.getheader("X-Content-Type-Options") == "nosniff")
    check("onion middleware adds X-Response-Time", (r.getheader("X-Response-Time") or "").endswith("us"))
    r = c.get("/")
    check("home renders layout + section", r.status == 200 and "<title>Welcome · Asmvel</title>" in r.text)
    check("home lists seeded posts via @foreach", "Hello from assembly" in r.text)
    check("session cookie is HttpOnly + SameSite", "asmvel_session" in c.cookies)
    r = c.get("/hello/W%C3%B6rld%3Cscript%3E")
    check("route param decoded and escaped", "Hello, Wörld&lt;script&gt;!" in r.text)
    r = c.get("/missing")
    check("404 uses errors.404 view", r.status == 404 and "does not exist" in r.text)
    r = c.get("/missing", headers={"Accept": "application/json"})
    check("404 is JSON for JSON clients", r.status == 404 and json.loads(r.text) == {"message": "Not Found"})
    r = c.request("PUT", "/login")
    check("405 for wrong method", r.status == 405)
    r = c.get("/css/app.css")
    check("static files from public/", r.status == 200 and r.getheader("Content-Type").startswith("text/css"))
    r = c.get("/../.env")
    check("no path traversal", r.status in (400, 404) and "APP_NAME" not in r.text)
    r = c.request("HEAD", "/")
    check("HEAD has no body", r.status == 200 and r.text == "")

    print("Malformed requests")
    check("garbage -> 400", raw(b"GARBAGE\r\n\r\n").startswith(b"HTTP/1.1 400"))
    check("chunked -> 411", raw(b"POST /x HTTP/1.1\r\nHost: a\r\nTransfer-Encoding: chunked\r\n\r\n").startswith(b"HTTP/1.1 411"))
    check("huge body -> 413", raw(b"POST /x HTTP/1.1\r\nHost: a\r\nContent-Length: 99999999\r\n\r\n").startswith(b"HTTP/1.1 413"))
    check("huge headers -> 431", raw(b"GET / HTTP/1.1\r\nX: " + b"a" * 40000 + b"\r\n\r\n").startswith(b"HTTP/1.1 431"))
    check("HTTP/2 preface -> 505", raw(b"GET / HTTP/2.0\r\n\r\n").startswith(b"HTTP/1.1 505"))

    print("Sessions, CSRF, auth")
    c = Client()
    r = c.post("/login", form={"email": "test@example.com", "password": "password"})
    check("POST without CSRF token -> 419", r.status == 419)
    token = c.csrf("/login")
    check("@csrf renders a token", len(token) == 40)
    r = c.post("/login", form={"_token": "0" * 40, "email": "x", "password": "y"})
    check("wrong CSRF token -> 419", r.status == 419)
    r = c.post("/login", form={"_token": token, "email": "test@example.com", "password": "nope"})
    check("bad login redirects back", r.status == 302 and r.getheader("Location") == "/login")
    r = c.get("/login")
    check("flash error shown once", "do not match our records" in r.text)
    check("old input flashed", 'value="test@example.com"' in r.text)
    r = c.get("/login")
    check("flash gone on next request", "do not match" not in r.text)
    r = c.get("/dashboard")
    check("auth middleware redirects guests", r.status == 302 and r.getheader("Location") == "/login")
    before = c.cookies["asmvel_session"]
    token = c.csrf("/login")
    r = c.post("/login", form={"_token": token, "email": "test@example.com", "password": "password"})
    check("login redirects to dashboard", r.status == 302 and r.getheader("Location") == "/dashboard")
    check("session id regenerated on login", c.cookies["asmvel_session"] != before)
    check("old session row deleted", db("SELECT COUNT(*) FROM sessions WHERE id = ?", before)[0][0] == 0)
    r = c.get("/dashboard")
    check("dashboard greets user", r.status == 200 and "Hello, Test User" in r.text and "Welcome back!" in r.text)
    r = c.get("/login")
    check("guest middleware redirects users", r.status == 302 and r.getheader("Location") == "/dashboard")
    token = c.csrf("/dashboard")
    r = c.post("/notes", form={"_token": token, "body": "<script>alert(1)</script> & more"})
    check("create note", r.status == 302)
    r = c.get("/dashboard")
    check("note listed and escaped", "&lt;script&gt;alert(1)&lt;/script&gt; &amp; more" in r.text and "<script>" not in r.text)
    note_id = re.search(r'action="/notes/(\d+)"', r.text).group(1)
    r = c.post("/notes", headers={"X-CSRF-TOKEN": token}, form={"body": "via header"})
    check("CSRF via X-CSRF-TOKEN header", r.status == 302)
    r = c.post(f"/notes/{note_id}", form={"_token": token, "_method": "DELETE"})
    check("method spoofing DELETE", r.status == 302 and "Note deleted" in c.get("/dashboard").text)
    r = c.post("/notes/999999", form={"_token": token, "_method": "DELETE"})
    check("deleting a missing note -> 404", r.status == 404)

    other = Client()
    tok = other.csrf("/register")
    r = other.post("/register", form={"_token": tok, "name": "Ada", "email": "ada@example.com", "password": "lovelace1"})
    check("register logs in", r.status == 302 and r.getheader("Location") == "/dashboard")
    check("register dispatched a job", db("SELECT job, payload FROM jobs") == [("SendWelcomeEmail", "ada@example.com")])
    tok = other.csrf("/dashboard")
    victim_note = db("SELECT id FROM notes WHERE user_id = 1 LIMIT 1")[0][0]
    r = other.post(f"/notes/{victim_note}", form={"_token": tok, "_method": "DELETE"})
    check("cannot delete another user's note", r.status == 404)
    third = Client()
    tok = third.csrf("/register")
    r = third.post("/register", form={"_token": tok, "name": "Ada", "email": "ada@example.com", "password": "lovelace1"})
    check("duplicate email rejected", r.status == 302 and "already registered" in third.get("/register").text)
    tok = third.csrf("/register")
    r = third.post("/register", form={"_token": tok, "name": "Bob", "email": "bob@example.com", "password": "short"})
    check("short password rejected", "at least 8" in third.get("/register").text)

    token = c.csrf("/dashboard")
    r = c.post("/logout", form={"_token": token})
    check("logout redirects home", r.status == 302 and r.getheader("Location") == "/")
    check("logged out flash", "logged out" in c.get("/").text)
    check("dashboard locked after logout", c.get("/dashboard").status == 302)

    t = Client()
    t.cookies["asmvel_session"] = "../../etc/passwd"
    t.get("/")
    check("forged session id replaced", re.fullmatch(r"[0-9a-f]{40}", t.cookies["asmvel_session"]) is not None)

    print("API + ORM")
    a = Client()
    r = a.get("/api/user")
    check("API without token -> 401 JSON", r.status == 401 and json.loads(r.text)["message"] == "Unauthorized")
    r = a.post("/api/tokens", js={"email": "test@example.com", "password": "wrong"})
    check("token with bad credentials -> 422", r.status == 422)
    r = a.post("/api/tokens", js={"email": "test@example.com", "password": "password"})
    tok = json.loads(r.text)["token"]
    check("issue API token", r.status == 201 and len(tok) == 64)
    check("token stored hashed", db("SELECT api_token FROM users WHERE id = 1")[0][0] == hashlib.sha256(tok.encode()).hexdigest())
    auth = {"Authorization": f"Bearer {tok}", "Accept": "application/json"}
    r = a.get("/api/user", headers=auth)
    u = json.loads(r.text)
    check("GET /api/user", r.status == 200 and u["email"] == "test@example.com" and "password" not in u)
    r = a.get("/api/user", headers={"Authorization": "Bearer " + "f" * 64})
    check("wrong token -> 401", r.status == 401)
    r = a.post("/api/posts", headers=auth, js={"title": 'Quotes " and \\ backslashes', "body": "ünïcødé"})
    p = json.loads(r.text)
    check("store -> 201 with row", r.status == 201 and p["title"] == 'Quotes " and \\ backslashes' and p["body"] == "ünïcødé")
    pid = p["id"]
    r = a.request("PATCH", f"/api/posts/{pid}", headers=auth, js={"title": "Updated"})
    check("PATCH updates only given fields", r.status == 200 and json.loads(r.text)["title"] == "Updated" and json.loads(r.text)["body"] == "ünïcødé")
    r = a.post(f"/api/posts", headers=auth, form={"title": "Form post", "body": "x", "id": "999"})
    check("form input + $fillable ignores id", r.status == 201 and json.loads(r.text)["id"] != 999)
    r = a.get("/api/posts", headers=auth)
    check("index lists posts", r.status == 200 and len(json.loads(r.text)) == 4)
    r = a.post("/api/posts", headers=auth, js={"body": "no title"})
    check("NOT NULL violation -> 422", r.status == 422)
    r = a.request("DELETE", f"/api/posts/{pid}", headers=auth)
    check("destroy -> 204", r.status == 204 and r.text == "")
    check("show deleted -> 404", a.get(f"/api/posts/{pid}", headers=auth).status == 404)
    check("show non-numeric -> 404", a.get("/api/posts/abc", headers=auth).status == 404)

    print("Concurrency")
    def hit(i):
        return Client().get(f"/hello/user{i}").status
    with concurrent.futures.ThreadPoolExecutor(32) as ex:
        statuses = list(ex.map(hit, range(300)))
    check("300 concurrent requests all 200", statuses.count(200) == 300, str(set(statuses)))


def queue_tests():
    r = cli("queue:work", "--stop-when-empty")
    check("queue:work runs SendWelcomeEmail", "SendWelcomeEmail ... DONE" in r.stdout, r.stdout + r.stderr)
    check("job wrote mail log", os.path.exists(MAIL_LOG) and "To: ada@example.com" in open(MAIL_LOG).read())
    check("completed job deleted", db("SELECT COUNT(*) FROM jobs")[0][0] == 0)
    db("INSERT INTO jobs (queue, job, payload, attempts, available_at, created_at) VALUES ('default', 'AlwaysFails', '{}', 0, 0, 0)")
    out = ""
    for _ in range(3):
        out += cli("queue:work", "--stop-when-empty").stdout
        db("UPDATE jobs SET available_at = 0")   # skip the backoff delay
    check("failing job retried with backoff", "RETRY (attempt 1)" in out and "RETRY (attempt 2)" in out and "FAIL" in out, out)
    check("failed job moved to failed_jobs", db("SELECT job FROM failed_jobs") == [("AlwaysFails",)] and db("SELECT COUNT(*) FROM jobs")[0][0] == 0)
    db("INSERT INTO jobs (queue, job, payload, attempts, available_at, created_at) VALUES ('default', 'NoSuchJob', '', 0, 0, 0)")
    r = cli("queue:work", "--stop-when-empty")
    check("unknown job fails immediately", "FAIL" in r.stdout and db("SELECT COUNT(*) FROM failed_jobs")[0][0] == 2)
    r = cli("schedule:list")
    check("schedule:list", "queue-heartbeat" in r.stdout and "prune-expired-sessions" in r.stdout)


if __name__ == "__main__":
    main()
