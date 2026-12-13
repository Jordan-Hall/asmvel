#!/usr/bin/env python3
"""End-to-end tests for the Asmvel sample app.

Runs against a throwaway database and a server on a free port:
    python3 tests/e2e.py
"""
import base64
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
REPO_ROOT = os.path.dirname(os.path.dirname(ROOT))
ARTISAN = os.path.join(REPO_ROOT, "anvil")
APP = os.path.join(ROOT, "build", "app")
DB = os.path.join(ROOT, "database", "testing.sqlite")
MAIL_LOG = os.path.join(ROOT, "storage", "logs", "mail.log")
os.makedirs(os.path.join(ROOT, "storage", "logs"), exist_ok=True)
os.makedirs(os.path.join(ROOT, "storage", "framework", "views"), exist_ok=True)


def free_port():
    with socket.socket() as s:
        s.bind(("127.0.0.1", 0))
        return s.getsockname()[1]


PORT = free_port()
APP_KEY_RAW = os.urandom(32)
ENV = dict(os.environ, APP_NAME="Asmvel", APP_LOCALE="en", APP_FALLBACK_LOCALE="en", APP_LOCALES="en,es", APP_PORT=str(PORT), APP_HOST="127.0.0.1", DB_DATABASE=DB,
           APP_KEY="base64:" + base64.b64encode(APP_KEY_RAW).decode(), APP_URL="")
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


def mails(to=None):
    """Messages the log mailer wrote, newest last, as email.message objects."""
    import email, email.policy
    if not os.path.exists(MAIL_LOG):
        return []
    raw = open(MAIL_LOG, "rb").read()
    out = [email.message_from_bytes(m, policy=email.policy.default)
           for m in re.split(rb"\r\n(?=Date: )", raw) if m.strip()]
    return [m for m in out if to is None or m["To"] == to]


def mail_link(to, pattern):
    """First href in the newest mail to `to` whose URL matches `pattern`, as a path+query."""
    import html as html_mod
    msgs = mails(to)
    if not msgs:
        return None
    body = msgs[-1].get_body(("html",)).get_content()
    for href in re.findall(r'href="([^"]+)"', body):
        href = html_mod.unescape(href)
        if re.search(pattern, href):
            u = urllib.parse.urlsplit(href)
            return u.path + ("?" + u.query if u.query else "")
    return None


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
        r.body = r.read()
        r.text = r.body.decode("utf-8", "replace")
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
    vec = ["3", "32", "4", "32", "01" * 32, "02" * 16, "03" * 8, "04" * 12]
    for t, want in (("d", "512b391b6f1162975371d30919734294f868e3be3984f3c1a13a4db9fabe4acb"),
                    ("i", "c814d9d1dc7f37aa13f0d77f2494bda1c8de6b016dd388d29952a4c4672b6ce8"),
                    ("id", "0d640df58d78766c08c037a34a8b53c9d01ef0452d75b65eb52520e96b01e659")):
        r = cli("argon2", t, *vec)
        check(f"Argon2{t} matches the RFC 9106 test vector", r.stdout.strip() == want, r.stdout + r.stderr)
    ref = "$argon2id$v=19$m=65536,t=2,p=1$c29tZXNhbHQ$CTFhFdXPJO1aFaMaO6Mm5c8y7cJHAph8ArZWb2GRPPc"
    check("verifies the argon2 reference suite's PHC string", cli("hash:check", "password", ref).returncode == 0)
    h = cli("hash", "correct horse").stdout.strip()
    check("Hash::make defaults to argon2id, Laravel's cost (m=65536,t=4,p=1)",
          re.fullmatch(r"\$argon2id\$v=19\$m=65536,t=4,p=1\$[A-Za-z0-9+/]{22}\$[A-Za-z0-9+/]{43}", h) is not None, h)
    check("hash:check accepts right password", cli("hash:check", "correct horse", h).returncode == 0)
    check("hash:check rejects wrong password", cli("hash:check", "correct horsf", h).returncode == 1)
    r = subprocess.run([APP, "hash", "pw"], cwd=ROOT, capture_output=True, text=True, env=dict(ENV, HASH_DRIVER="argon", ARGON_MEMORY="1024", ARGON_TIME="2", ARGON_THREADS="2"))
    hi = r.stdout.strip()
    check("HASH_DRIVER=argon -> argon2i with ARGON_* settings", hi.startswith("$argon2i$v=19$m=1024,t=2,p=2$") and cli("hash:check", "pw", hi).returncode == 0, hi)
    r = subprocess.run([APP, "hash", "correct horse"], cwd=ROOT, capture_output=True, text=True, env=dict(ENV, HASH_DRIVER="pbkdf2"))
    hp = r.stdout.strip()
    _, it, salt, digest = hp.split("$")
    check("HASH_DRIVER=pbkdf2 hash verifies in Python",
          hashlib.pbkdf2_hmac("sha256", b"correct horse", salt.encode(), int(it)).hex() == digest)
    check("hash:check still accepts PBKDF2 hashes", cli("hash:check", "correct horse", hp).returncode == 0)
    for pw, h in (("U*U", "$2a$05$CCCCCCCCCCCCCCCCCCCCC.E5YPO9kmyuRGyh0XouQYb4YMJKvyOeW"),
                  ("U*U*U", "$2a$05$XXXXXXXXXXXXXXXXXXXXXOAcXxm9kjPGEMsLznoKqmqw7tc8WCx4a")):
        check(f"bcrypt OpenBSD vector {pw!r}", cli("bcrypt", pw, h).stdout.strip() == h)
    check("verifies Laravel's classic factory hash ($2y$10$92IX...)",
          cli("hash:check", "password", "$2y$10$92IXUNpkjO0rOQ5byMi.Ye4oKoEa3Ro9llC/.og/at2.uheWG/igi").returncode == 0)
    r = subprocess.run([APP, "hash", "pässwörd"], cwd=ROOT, capture_output=True, text=True, env=dict(ENV, HASH_DRIVER="bcrypt", BCRYPT_ROUNDS="6"))
    hb = r.stdout.strip()
    check("HASH_DRIVER=bcrypt -> $2y$ with BCRYPT_ROUNDS", re.fullmatch(r"\$2y\$06\$[./A-Za-z0-9]{53}", hb) is not None, hb)
    try:
        import bcrypt as pybcrypt
        check("our bcrypt hash verifies with Python's bcrypt", pybcrypt.checkpw("pässwörd".encode(), hb.encode()))
    except ImportError:
        pass
    check("bcrypt: wrong password rejected", cli("hash:check", "passwörd", hb).returncode == 1)
    check("tampered PHC string rejected", cli("hash:check", "correct horse", h[:-2] + ("A" if h[-2] != "A" else "B") + h[-1]).returncode == 1)
    check("unknown command fails", cli("nope").returncode == 1)
    crypt_tests()

    server = subprocess.Popen([APP, "serve"], cwd=ROOT, env=ENV, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    try:
        for _ in range(50):
            try:
                socket.create_connection(("127.0.0.1", PORT), timeout=0.2).close()
                break
            except OSError:
                time.sleep(0.1)
        http_tests()
        print("Auth flows")
        auth_flow_tests()
        print("Foundation")
        foundation_tests()
        print("Localization")
        locale_tests()
        print("HTTP/1.1 RFC 9110/9112 & native gzip")
        http_spec_tests()
        print("Native TLS & SMTPS/STARTTLS (zero Go)")
        tls_tests()
    finally:
        server.terminate()
        log = server.communicate(timeout=5)[0].decode()
    check("access log written", f"GET /api/health -> 200" in log, log[-500:])

    print("Queue")
    queue_tests()
    print("Mail")
    mail_tests()
    print("Compiled native anvil & git packages")
    artisan_pkg_tests()

    print(f"\n{passed} passed, {failed} failed")
    sys.exit(1 if failed else 0)


def login(email, password):
    c = Client()
    r = c.post("/login", form={"_token": c.csrf("/login"), "email": email, "password": password})
    c.ok = r.status == 302 and not (r.getheader("Location") or "").endswith("/login")
    return c


def crypt_tests():
    import tempfile
    from cryptography.hazmat.primitives import hashes, hmac as chmac, padding
    from cryptography.hazmat.primitives.ciphers import Cipher, algorithms, modes
    key = APP_KEY_RAW

    def py_decrypt(payload):
        p = json.loads(base64.b64decode(payload))
        mac = chmac.HMAC(key, hashes.SHA256())
        mac.update((p["iv"] + p["value"]).encode())
        mac.verify(bytes.fromhex(p["mac"]))
        d = Cipher(algorithms.AES(key), modes.CBC(base64.b64decode(p["iv"]))).decryptor()
        raw = d.update(base64.b64decode(p["value"])) + d.finalize()
        u = padding.PKCS7(128).unpadder()
        return (u.update(raw) + u.finalize()).decode()

    def py_encrypt(text):
        iv = os.urandom(16)
        pad = padding.PKCS7(128).padder()
        data = pad.update(text.encode()) + pad.finalize()
        e = Cipher(algorithms.AES(key), modes.CBC(iv)).encryptor()
        value = base64.b64encode(e.update(data) + e.finalize()).decode()
        ivb = base64.b64encode(iv).decode()
        mac = chmac.HMAC(key, hashes.SHA256())
        mac.update((ivb + value).encode())
        return base64.b64encode(json.dumps({"iv": ivb, "value": value, "mac": mac.finalize().hex(), "tag": ""}).encode()).decode()

    secret = "Crypt::encryptString — naïve ✓"
    payload = cli("encrypt", secret).stdout.strip()
    try:
        ok = py_decrypt(payload) == secret
    except Exception as e:
        ok = False
    check("encrypt: Laravel payload (AES-256-CBC + HMAC) decrypts in Python", ok, payload[:80])
    check("decrypt: reads a payload Python encrypted", cli("decrypt", py_encrypt(secret)).stdout.strip() == secret)
    p = json.loads(base64.b64decode(payload))
    p["mac"] = ("0" if p["mac"][0] != "0" else "1") + p["mac"][1:]
    bad = base64.b64encode(json.dumps(p).encode()).decode()
    r = cli("decrypt", bad)
    check("decrypt: bad MAC rejected", r.returncode == 1 and "invalid" in r.stdout)
    good = base64.b64decode(payload)
    r = cli("decrypt", base64.b64encode(good + b"junk").decode())
    check("decrypt: trailing bytes after the JSON rejected", r.returncode == 1 and "invalid" in r.stdout)
    check("decrypt: trailing whitespace allowed", cli("decrypt", base64.b64encode(good + b" \n").decode()).stdout.strip() == secret)
    r = subprocess.run([APP, "encrypt", "x"], cwd=ROOT, capture_output=True, text=True, env=dict(ENV, APP_KEY=""))
    check("missing APP_KEY -> clear error", r.returncode != 0 and "key:generate" in (r.stdout + r.stderr))
    with tempfile.TemporaryDirectory() as d:
        env = {k: v for k, v in ENV.items() if k not in ("APP_KEY", "APP_ENV")}
        run = lambda *a, **kw: subprocess.run([APP, *a], cwd=d, capture_output=True, text=True, env=dict(env, **kw))
        show = run("key:generate", "--show").stdout.strip()
        check("key:generate --show prints a 32-byte base64: key",
              show.startswith("base64:") and len(base64.b64decode(show[7:])) == 32, show)
        open(os.path.join(d, ".env"), "w").write("APP_NAME=Demo\nAPP_KEY=old\nDB=x")
        r = run("key:generate")
        text = open(os.path.join(d, ".env")).read()
        m = re.search(r"^APP_KEY=(base64:\S+)$", text, re.M)
        check("key:generate replaces APP_KEY in .env, keeps the rest",
              r.returncode == 0 and m and text.count("APP_KEY=") == 1 and "APP_NAME=Demo\n" in text and "DB=x" in text, text)
        open(os.path.join(d, ".env"), "w").write("APP_ENV=production\nAPP_KEY=base64:" + base64.b64encode(b"k" * 32).decode() + "\n")
        r = run("key:generate")
        check("key:generate refuses to rotate a production key without --force",
              r.returncode == 1 and "a2tr" in open(os.path.join(d, ".env")).read())
        r = run("key:generate", "--force")
        check("key:generate --force rotates it", r.returncode == 0 and "a2tr" not in open(os.path.join(d, ".env")).read())
        os.remove(os.path.join(d, ".env"))
        r = run("key:generate")
        check("key:generate creates .env when missing",
              r.returncode == 0 and re.fullmatch(r"APP_KEY=base64:\S+\n", open(os.path.join(d, ".env")).read()) is not None)


def auth_flow_tests():
    # ---------------------------------------------------------- password reset
    victim = login("test@example.com", "password")
    check("seeded user logs in", victim.ok and victim.get("/dashboard").status == 200)
    c = Client()
    before = len(mails())
    r = c.post("/forgot-password", form={"_token": c.csrf("/forgot-password"), "email": "nobody@example.com"})
    page = c.get("/forgot-password").text
    check("forgot-password: same answer for unknown email, no mail",
          r.status == 302 and "We have emailed your password reset link." in page and len(mails()) == before)
    r = c.post("/forgot-password", form={"_token": c.csrf("/forgot-password"), "email": "test@example.com"})
    link = mail_link("test@example.com", r"/reset-password/")
    msg = (mails("test@example.com") or [None])[-1]
    check("forgot-password mails a reset link", r.status == 302 and link is not None
          and msg["Subject"] == "Reset Password Notification" and "60 minutes" in msg.get_body(("html",)).get_content(), str(link))
    stored = db("SELECT token FROM password_reset_tokens WHERE email = 'test@example.com'")
    token = re.search(r"/reset-password/([0-9a-f]+)", link or "").group(1) if link else ""
    check("only a SHA-256 of the token is stored", stored and stored[0][0] == hashlib.sha256(token.encode()).hexdigest() and stored[0][0] != token)
    c.post("/forgot-password", form={"_token": c.csrf("/forgot-password"), "email": "test@example.com"})
    check("a second request within 60s sends nothing", len(mails("test@example.com")) == 1)
    page = c.get(link).text
    check("reset form carries token and email", f'value="{token}"' in page and 'value="test@example.com"' in page)
    form = {"token": "0" * 64, "email": "test@example.com", "password": "newsecret1", "password_confirmation": "newsecret1"}
    r = c.post("/reset-password", form=dict(form, _token=c.csrf(link)))
    check("wrong token rejected", r.status == 302 and "This password reset token is invalid." in c.get(link).text)
    r = c.post("/reset-password", form=dict(form, token=token, password_confirmation="x", _token=c.csrf(link)))
    check("reset validates the confirmation", "The password field confirmation does not match." in c.get(link).text)
    r = c.post("/reset-password", form=dict(form, token=token, _token=c.csrf(link)))
    check("reset succeeds -> login with status", r.status == 302 and r.getheader("Location").endswith("/login")
          and "Your password has been reset." in c.get("/login").text)
    r = victim.get("/dashboard")
    check("reset logs out the user's other sessions", r.status == 302 and r.getheader("Location").endswith("/login"))
    # forgot-password and reset-password have separate 6/min throttle buckets (Breeze)
    for _ in range(3):
        c.post("/reset-password", form=dict(form, token=token, _token=c.csrf(link)))
    r = c.post("/reset-password", form=dict(form, token=token, _token=c.csrf(link)))
    check("reset-password is throttled at 6/min independently", r.status == 429 and r.getheader("Retry-After") is not None)
    r_fg = c.post("/forgot-password", form={"_token": c.csrf("/forgot-password"), "email": "nobody@example.com"})
    check("forgot-password uses its own throttle bucket", r_fg.status == 302)
    for _ in range(2):
        c.post("/forgot-password", form={"_token": c.csrf("/forgot-password"), "email": "nobody@example.com"})
    r_fg2 = c.post("/forgot-password", form={"_token": c.csrf("/forgot-password"), "email": "nobody@example.com"})
    check("forgot-password is throttled at 6/min independently", r_fg2.status == 429 and r_fg2.getheader("Retry-After") is not None)
    db("DELETE FROM cache WHERE key LIKE 'throttle:%'")
    r = c.post("/reset-password", form=dict(form, token=token, _token=c.csrf(link)))
    check("a used token is rejected", "This password reset token is invalid." in c.get(link).text)
    check("old password no longer works", not login("test@example.com", "password").ok)
    check("new password works", login("test@example.com", "newsecret1").ok)
    c.post("/forgot-password", form={"_token": c.csrf("/forgot-password"), "email": "test@example.com"})
    link = mail_link("test@example.com", r"/reset-password/")
    token = re.search(r"/reset-password/([0-9a-f]+)", link).group(1)
    db("UPDATE password_reset_tokens SET created_at = created_at - 3601")
    c.post("/reset-password", form=dict(form, token=token, _token=c.csrf(link)))
    check("an expired token is rejected", "This password reset token is invalid." in c.get(link).text)
    r = cli("auth:clear-resets")
    check("auth:clear-resets deletes expired tokens", r.returncode == 0 and db("SELECT count(*) FROM password_reset_tokens") == [(0,)], r.stdout)

    # ------------------------------------------------------------------ profile
    u = login("test@example.com", "newsecret1")
    page = u.get("/profile").text
    check("profile page shows the user", 'value="test@example.com"' in page)
    tok = u.csrf("/profile")
    r = u.post("/profile", form={"_token": tok, "_method": "PATCH", "name": "Test Renamed", "email": "ada@example.com"})
    check("profile: email unique against other users", "The email has already been taken." in u.get("/profile").text)
    r = u.post("/profile", form={"_token": u.csrf("/profile"), "_method": "PATCH", "name": "Test Renamed", "email": "test@example.com"})
    check("profile: own email allowed, name updated", r.status == 302 and "Profile updated." in u.get("/profile").text
          and db("SELECT name, email_verified_at IS NOT NULL FROM users WHERE email = 'test@example.com'") == [("Test Renamed", 1)])
    r = u.post("/profile", form={"_token": u.csrf("/profile"), "_method": "PATCH", "name": "Test Renamed", "email": "test2@example.com"})
    check("profile: changing email clears verification",
          db("SELECT email_verified_at FROM users WHERE email = 'test2@example.com'") == [(None,)]
          and u.get("/dashboard").getheader("Location", "").endswith("/verify-email"))
    u.post("/profile", form={"_token": u.csrf("/profile"), "_method": "PATCH", "name": "Test User", "email": "test@example.com"})
    # ------------------------------------------------------------- avatar upload
    import zlib, struct
    def png():
        chunk = lambda t, d: struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d))
        return (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", 1, 1, 8, 2, 0, 0, 0))
                + chunk(b"IDAT", zlib.compress(b"\x00\xff\x00\x00")) + chunk(b"IEND", b""))
    def upload(fields, filename, data):
        b = "----asmvel" + os.urandom(8).hex()
        body = b"".join(f'--{b}\r\nContent-Disposition: form-data; name="{k}"\r\n\r\n{v}\r\n'.encode() for k, v in fields.items())
        body += (f'--{b}\r\nContent-Disposition: form-data; name="avatar"; filename="{filename}"\r\n'
                 f'Content-Type: image/png\r\n\r\n').encode() + data + f"\r\n--{b}--\r\n".encode()
        return u.post("/profile", body=body, headers={"Content-Type": f"multipart/form-data; boundary={b}"})
    cli("storage:link")
    fields = lambda: {"_token": u.csrf("/profile"), "_method": "PATCH", "name": "Test User", "email": "test@example.com"}
    r = upload(fields(), "me.html", png() + b"<script>alert(1)</script>")
    av = db("SELECT avatar FROM users WHERE email = 'test@example.com'")[0][0] or ""
    check("avatar upload stored under a hashed name", r.status == 302 and re.fullmatch(r"avatars/[0-9a-f]{40}\.png", av) is not None, av)
    check("avatar extension comes from the content, not the client's name", av.endswith(".png"))
    disk = os.path.join(ROOT, "storage", "app", "public", av)
    s2 = Client().get("/storage/" + av)
    check("avatar served from public/storage", s2.status == 200 and s2.getheader("Content-Type") == "image/png" and os.path.exists(disk))
    check("profile page shows the avatar", f'src="/storage/{av}"' in u.get("/profile").text)
    r = upload(fields(), "evil.png", b"<html><script>alert(1)</script></html>")
    t = u.get("/profile").text
    check("non-image avatar rejected", "The avatar field must be an image." in t
          and db("SELECT avatar FROM users WHERE email = 'test@example.com'")[0][0] == av)
    r = upload(fields(), "big.png", png() + b"\x00" * 1100 * 1024)
    check("avatar max:1024 (kilobytes)", "must not be greater than 1024 kilobytes" in u.get("/profile").text)
    upload(fields(), "again.png", png())
    av2 = db("SELECT avatar FROM users WHERE email = 'test@example.com'")[0][0]
    check("new avatar replaces and deletes the old file", av2 != av and not os.path.exists(disk)
          and os.path.exists(os.path.join(ROOT, "storage", "app", "public", av2)))
    planted = os.path.join(ROOT, "storage", "app", "public", "planted.html")
    with open(planted, "w") as f:
        f.write("<script>alert(1)</script>")
    r = Client().get("/storage/planted.html")
    check("HTML under /storage is a download, never inline", r.getheader("Content-Disposition") == "attachment"
          and "text/html" not in (r.getheader("Content-Type") or ""), str(r.headers))
    os.remove(planted)
    db("UPDATE users SET email_verified_at = CURRENT_TIMESTAMP WHERE email = 'test@example.com'")
    r = u.post("/password", form={"_token": u.csrf("/profile"), "_method": "PUT", "current_password": "wrong",
                                  "password": "password", "password_confirmation": "password"})
    check("password update needs the current password", "The password is incorrect." in u.get("/profile").text
          and login("test@example.com", "newsecret1").ok)
    r = u.post("/password", form={"_token": u.csrf("/profile"), "_method": "PUT", "current_password": "newsecret1",
                                  "password": "password", "password_confirmation": "password"})
    check("password updated", "Password updated." in u.get("/profile").text and login("test@example.com", "password").ok)

    # -------------------------------------------------------------- remember me
    plain = login("test@example.com", "password")
    check("login without remember sets no recaller cookie", plain.ok and "remember_web" not in plain.cookies)
    m = Client()
    r = m.post("/login", form={"_token": m.csrf("/login"), "email": "test@example.com", "password": "password", "remember": "on"})
    sc = [h for h in r.headers.get_all("Set-Cookie") or [] if h.startswith("remember_web=")]
    stored = db("SELECT remember_token FROM users WHERE email = 'test@example.com'")[0][0]
    check("remember me: 400-day HttpOnly cookie, only a hash stored",
          len(sc) == 1 and "Max-Age=34560000" in sc[0] and "HttpOnly" in sc[0]
          and re.fullmatch(r"[0-9a-f]{64}", stored or "") is not None and stored not in sc[0], str(sc))
    recaller = m.cookies.get("remember_web", "")
    fresh = Client()
    fresh.cookies["remember_web"] = recaller
    r = fresh.get("/dashboard")
    check("recaller cookie logs in a new session", r.status == 200 and "asmvel_session" in fresh.cookies)
    p = json.loads(base64.b64decode(recaller))
    p["mac"] = ("0" if p["mac"][0] != "0" else "1") + p["mac"][1:]
    uid = db("SELECT id FROM users WHERE email = 'test@example.com'")[0][0]
    for label, value in (("bad MAC", base64.b64encode(json.dumps(p).encode()).decode()),
                         ("wrong token", cli("encrypt", f"{uid}|" + "0" * 60).stdout.strip())):
        forged = Client()
        forged.cookies["remember_web"] = value
        r = forged.get("/dashboard")
        check(f"recaller cookie with {label} rejected and cleared",
              r.status == 302 and any(h.startswith("remember_web=;") and "Max-Age=0" in h for h in r.headers.get_all("Set-Cookie") or []))
    fresh.post("/logout", form={"_token": fresh.csrf("/profile")})
    again = Client()
    again.cookies["remember_web"] = recaller
    check("logout invalidates the recaller everywhere",
          db("SELECT remember_token FROM users WHERE email = 'test@example.com'") == [(None,)]
          and again.get("/dashboard").status == 302)

    z = Client()
    z.post("/register", form={"_token": z.csrf("/register"), "name": "Zed", "email": "zed@example.com",
                              "password": "zedzedzed", "password_confirmation": "zedzedzed"})
    r = z.post("/profile", form={"_token": z.csrf("/profile"), "_method": "DELETE", "password": "wrong"})
    check("delete account needs the password", db("SELECT count(*) FROM users WHERE email = 'zed@example.com'") == [(1,)])
    r = z.post("/profile", form={"_token": z.csrf("/profile"), "_method": "DELETE", "password": "zedzedzed"})
    check("delete account", r.status == 302 and db("SELECT count(*) FROM users WHERE email = 'zed@example.com'") == [(0,)]
          and "Your account has been deleted." in z.get("/").text
          and z.get("/profile").getheader("Location", "").endswith("/login"))
    db("DELETE FROM jobs WHERE payload = 'zed@example.com'")


def locale_tests():
    c = Client()
    r = c.get("/login?lang=es")
    check("<html lang> follows app()->getLocale()", '<html lang="es">' in r.text)
    check("?lang=es translates view labels", "Contraseña" in r.text and "Recordarme" in r.text and "¿Olvidó su contraseña?" in r.text, r.text[:800])
    r = c.get("/register")
    check("session keeps the locale", "Nombre" in r.text and "Confirmar contraseña" in r.text)
    r = c.post("/register", form={"_token": c.csrf("/register"), "name": "", "email": "bad", "password": "x"})
    r = c.get("/register")
    check("validation messages and attribute names are translated",
          "El campo nombre es obligatorio." in r.text and "El campo correo electrónico debe ser una dirección de correo válida." in r.text, r.text[:2000])
    r = c.post("/login", form={"_token": c.csrf("/login"), "email": "test@example.com", "password": "wrong"})
    check("auth.failed is translated", "Estas credenciales no coinciden con nuestros registros." in c.get("/login").text)
    for _ in range(6):                # five failures lock the sixth attempt
        c.post("/login", form={"_token": c.csrf("/login"), "email": "nobody-es@example.com", "password": "wrong"})
    t = c.get("/login").text
    check("auth.throttle is translated with :seconds", re.search(r"Vuelva a intentarlo en \d+ segundos\.", t) is not None, t[:2000])
    db("DELETE FROM cache WHERE key LIKE 'throttle:%' OR key LIKE 'login:%'")
    c.post("/forgot-password", form={"_token": c.csrf("/forgot-password"), "email": "test@example.com"})
    check("flash messages are translated", "Le hemos enviado por correo el enlace" in c.get("/forgot-password").text)
    check("unlisted locale is ignored", "Contraseña" not in Client().get("/login?lang=fr").text)
    check("other sessions stay English", "Remember me" in Client().get("/login").text)
    r = c.get("/login?lang=en")
    check("switching back to en", "Remember me" in r.text and "Recordarme" not in r.text)
    db("DELETE FROM cache WHERE key LIKE 'throttle:%' OR key LIKE 'login:%'")


def foundation_tests():
    import glob
    # ---------------------------------------------------------------- GET /up
    r = Client().get("/up")
    check("GET /up health route", r.status == 200 and "Application up" in r.text)
    r = Client().get("/up", headers={"Accept": "application/json"})
    check("GET /up as JSON", r.status == 200 and json.loads(r.text) == {"status": "up"})

    # -------------------------------------------------------------------- CORS
    c = Client()
    r = c.request("OPTIONS", "/api/posts", headers={"Origin": "https://spa.example", "Access-Control-Request-Method": "PUT",
                                                    "Access-Control-Request-Headers": "authorization, content-type"})
    check("CORS preflight -> 204 with allow headers", r.status == 204
          and r.getheader("Access-Control-Allow-Origin") == "*"
          and r.getheader("Access-Control-Allow-Methods") == "PUT"
          and r.getheader("Access-Control-Allow-Headers") == "authorization, content-type", str(r.headers))
    r = c.get("/api/health", headers={"Origin": "https://spa.example"})
    check("CORS on API responses", r.status == 200 and r.getheader("Access-Control-Allow-Origin") == "*")
    check("no CORS headers on web routes", c.get("/", headers={"Origin": "https://spa.example"}).getheader("Access-Control-Allow-Origin") is None)
    check("no CORS headers without Origin", c.get("/api/health").getheader("Access-Control-Allow-Origin") is None)
    port = free_port()
    srv = subprocess.Popen([APP, "serve"], cwd=ROOT, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                           env=dict(ENV, APP_PORT=str(port), CORS_ALLOWED_ORIGINS="https://app.example,https://admin.example",
                                    CORS_SUPPORTS_CREDENTIALS="true", CORS_MAX_AGE="600", CORS_EXPOSED_HEADERS="X-RateLimit-Remaining"))
    try:
        for _ in range(50):
            try:
                socket.create_connection(("127.0.0.1", port), timeout=0.2).close()
                break
            except OSError:
                time.sleep(0.1)
        def req(method, path, headers):
            conn = http.client.HTTPConnection("127.0.0.1", port, timeout=10)
            conn.request(method, path, headers=headers)
            resp = conn.getresponse()
            resp.read()
            conn.close()
            return resp
        r = req("OPTIONS", "/api/posts", {"Origin": "https://admin.example", "Access-Control-Request-Method": "POST"})
        check("CORS allow-list echoes the origin, with credentials and max-age",
              r.status == 204 and r.getheader("Access-Control-Allow-Origin") == "https://admin.example"
              and r.getheader("Access-Control-Allow-Credentials") == "true" and r.getheader("Access-Control-Max-Age") == "600"
              and "Origin" in (r.getheader("Vary") or ""))
        r = req("GET", "/api/health", {"Origin": "https://evil.example"})
        check("CORS: other origins get no allow header", r.status == 200 and r.getheader("Access-Control-Allow-Origin") is None)
        r = req("GET", "/api/health", {"Origin": "https://app.example"})
        check("CORS exposed headers", r.getheader("Access-Control-Expose-Headers") == "X-RateLimit-Remaining")
    finally:
        srv.terminate()
        srv.wait(timeout=5)

    # ------------------------------------------------------------ API throttle
    r = Client().post("/api/tokens", js={"email": "x@example.com", "password": "nope"})
    check("API routes are throttled (60/min)", r.getheader("X-RateLimit-Limit") == "60", str(r.headers))

    # -------------------------------------------------------- maintenance mode
    r = cli("down", "--secret=let-me-in", "--retry=60", "--refresh=15")
    check("down", r.returncode == 0 and "maintenance mode" in r.stdout and "/let-me-in" in r.stdout, r.stdout)
    check("about shows maintenance mode ON", re.search(r"Maintenance Mode \.+ ON", cli("about").stdout) is not None)
    v = Client()
    r = v.get("/")
    check("down: 503 with Retry-After and Refresh", r.status == 503 and r.getheader("Retry-After") == "60" and r.getheader("Refresh") == "15")
    r = v.get("/api/health")
    check("down: JSON clients get a 503 message", r.status == 503 and json.loads(r.text).get("message") == "Service Unavailable")
    check("down: wrong secret path is still 503", v.get("/let-me-out").status == 503)
    r = v.get("/let-me-in")
    check("down: secret path sets the bypass cookie", r.status == 302 and r.getheader("Location").endswith("/")
          and "asmvel_maintenance" in v.cookies)
    check("down: bypass cookie lets the developer in", v.get("/").status == 200)
    forged = Client()
    forged.cookies["asmvel_maintenance"] = "0" * 64
    check("down: a forged bypass cookie does not", forged.get("/").status == 503)
    r = cli("up")
    check("up", r.returncode == 0 and "Application is now live." in r.stdout and Client().get("/").status == 200)
    check("up when already up", "Application is already up." in cli("up").stdout)
    cli("down", "--status=410")
    check("down --status", Client().get("/").status == 410)
    cli("up")

    # ------------------------------------------------------------------ about
    r = cli("about")
    check("about", r.returncode == 0 and "Environment" in r.stdout and "Maintenance Mode" in r.stdout and "OFF" in r.stdout
          and "Database File" in r.stdout and DB in r.stdout, r.stdout)
    r = cli("migrate:status")
    check("migrate:status", "create_users_table" in r.stdout and "[1]" in r.stdout and "Ran" in r.stdout and ".sql" not in r.stdout)

    # ------------------------------------------------------------------ logging
    logdir = os.path.join(ROOT, "storage", "logs")
    for f in glob.glob(os.path.join(logdir, "asmvel-*.log")):
        os.remove(f)
    def log_run(**env):
        # one job that logs at info ("welcome email sent"), one that logs an error
        db("INSERT INTO jobs (queue, job, payload, attempts, available_at, created_at) VALUES "
           "('logtest', 'SendWelcomeEmail', 'ok@example.com', 0, 0, 0), ('logtest', 'SendWelcomeEmail', 'bad address', 0, 0, 0)")
        r = subprocess.run([APP, "queue:work", "--stop-when-empty", "--queue=logtest"], cwd=ROOT, capture_output=True, text=True,
                           env=dict(ENV, MAIL_MAILER="array", **env))
        db("DELETE FROM jobs WHERE queue = 'logtest'")
        db("DELETE FROM failed_jobs WHERE queue = 'logtest'")
        return r
    size = os.path.getsize(os.path.join(logdir, "asmvel.log"))
    r = log_run(LOG_CHANNEL="stderr", LOG_LEVEL="warning")
    check("LOG_CHANNEL=stderr, Laravel line format, LOG_LEVEL filters",
          re.search(r"^\[\d{4}-\d\d-\d\d \d\d:\d\d:\d\d\] \w+\.ERROR: mail: refused an invalid recipient address$", r.stderr, re.M) is not None
          and "welcome email sent" not in r.stderr and os.path.getsize(os.path.join(logdir, "asmvel.log")) == size, r.stderr)
    log_run(LOG_CHANNEL="daily")
    daily = glob.glob(os.path.join(logdir, "asmvel-*.log"))
    check("LOG_CHANNEL=daily writes asmvel-YYYY-MM-DD.log", len(daily) == 1 and re.search(r"asmvel-\d{4}-\d\d-\d\d\.log$", daily[0])
          and "INFO: welcome email sent" in open(daily[0]).read())
    for f in daily:
        os.remove(f)
    log_run(LOG_CHANNEL="null")
    check("LOG_CHANNEL=null writes nothing", os.path.getsize(os.path.join(logdir, "asmvel.log")) == size
          and not glob.glob(os.path.join(logdir, "asmvel-*.log")))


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
    r = c.get("/hello/ADA")
    check("@if with strtolower() === and @elseif chain", "Welcome, Countess." in r.text and "everyone" not in r.text)
    r = c.get("/hello/world")
    check("|| in @elseif", "Hello to everyone." in r.text and "Countess" not in r.text)
    check("?? default, @unless, route(), @{{ and {!! !!}", "Psst: stranger," in r.text and "/register\">join us" in r.text
          and "{{ literal }}" in r.text and "<b>raw</b>" in r.text and "hello@asmvel.test" in r.text and "· EN ·" in r.text)
    check("comments are dropped", "compiled by nothing" not in r.text)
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
    body = b'{"email":"test@example.com","password":"password"}'
    chunked = b"".join(b"%x\r\n%s\r\n" % (len(body[i:i+7]), body[i:i+7]) for i in range(0, len(body), 7)) + b"0\r\nX-Trailer: 1\r\n\r\n"
    r = raw(b"POST /api/tokens HTTP/1.1\r\nHost: a\r\nConnection: close\r\nContent-Type: application/json\r\nTransfer-Encoding: chunked\r\n\r\n" + chunked)
    check("chunked request body decoded", r.startswith(b"HTTP/1.1 201") and b'"token"' in r, r[:200])
    check("bad chunk size -> 400", raw(b"POST /x HTTP/1.1\r\nHost: a\r\nTransfer-Encoding: chunked\r\n\r\nzz\r\n").startswith(b"HTTP/1.1 400"))
    check("unknown transfer-encoding -> 501", raw(b"POST /x HTTP/1.1\r\nHost: a\r\nTransfer-Encoding: gzip\r\n\r\n").startswith(b"HTTP/1.1 501"))
    two = raw(b"GET /api/health HTTP/1.1\r\nHost: a\r\n\r\nGET /api/health HTTP/1.1\r\nHost: a\r\nConnection: close\r\n\r\n")
    check("keep-alive: pipelined requests on one connection", two.count(b"HTTP/1.1 200") == 2 and b"Connection: keep-alive" in two and two.rstrip().endswith(b"}"), two[:300])
    one = raw(b"GET /api/health HTTP/1.0\r\nHost: a\r\n\r\n")
    check("HTTP/1.0 closes by default", b"Connection: close" in one)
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
    check("login redirects to dashboard", r.status == 302 and r.getheader("Location").endswith("/dashboard"))
    check("session id regenerated on login", c.cookies["asmvel_session"] != before)
    check("old session row deleted", db("SELECT COUNT(*) FROM sessions WHERE id = ?", before)[0][0] == 0)
    stored = db("SELECT password FROM users WHERE email = 'test@example.com'")[0][0]
    check("seeded PBKDF2 hash rehashed to argon2id on login", stored.startswith("$argon2id$v=19$m=65536,t=4,p=1$"), stored)
    r = c.get("/dashboard")
    check("dashboard greets user", r.status == 200 and "Hello, Test User" in r.text and "Welcome back!" in r.text)
    r = c.get("/login")
    check("guest middleware redirects users", r.status == 302 and r.getheader("Location") == "/dashboard")
    token = c.csrf("/dashboard")
    r = c.post("/notes", form={"_token": token, "body": "<script>alert(1)</script> & more"})
    check("create note", r.status == 302)
    r = c.get("/dashboard")
    check("note listed and escaped", "&lt;script&gt;alert(1)&lt;/script&gt; &amp; more" in r.text and "<script>" not in r.text)
    note_id = re.search(r'action="[^"]*/notes/(\d+)"', r.text).group(1)
    check("@forelse / $loop->first / @can render", "· newest" in r.text and r.text.count('name="_method" value="DELETE"') == 1)
    check("route() builds absolute URLs", re.search(r'action="https?://[^/"]+/notes"', r.text) is not None)
    r = c.post("/notes", headers={"X-CSRF-TOKEN": token}, form={"body": "via header"})
    check("CSRF via X-CSRF-TOKEN header", r.status == 302)
    r = c.post(f"/notes/{note_id}", form={"_token": token, "_method": "DELETE"})
    check("method spoofing DELETE", r.status == 302 and "Note deleted" in c.get("/dashboard").text)
    r = c.post("/notes/999999", form={"_token": token, "_method": "DELETE"})
    check("deleting a missing note -> 404", r.status == 404)
    r = c.post("/notes", form={"_token": token, "body": "   "})
    check("empty note fails validation", r.status == 302 and "The body field is required." in c.get("/dashboard").text)

    other = Client()
    tok = other.csrf("/register")
    r = other.post("/register", form={"_token": tok, "name": "Ada", "email": "ada@example.com", "password": "lovelace1", "password_confirmation": "lovelace1"})
    check("register logs in", r.status == 302 and r.getheader("Location").endswith("/dashboard"))
    r = other.get("/dashboard")
    check("unverified user is sent to /verify-email", r.status == 302 and r.getheader("Location").endswith("/verify-email"))
    r = other.get("/dashboard", headers={"Accept": "application/json"})
    check("verified middleware: JSON -> 409", r.status == 409 and "Your email address is not verified." in r.text, r.text[:200])
    check("verify notice page", "verify your email address" in other.get("/verify-email").text.lower())
    vlink = mail_link("ada@example.com", r"/verify-email/")
    check("verification mail has a signed link", vlink is not None and "signature=" in vlink and "expires=" in vlink, str(vlink))
    if vlink:
        r = other.get(vlink.replace("signature=", "signature=0"))
        check("tampered verification link -> 403", r.status == 403)
        stranger = Client()
        stranger.post("/login", form={"_token": stranger.csrf("/login"), "email": "test@example.com", "password": "password"})
        check("someone else's verification link -> 403", stranger.get(vlink).status == 403)
        r = other.get(vlink)
        check("verification link verifies", r.status == 302 and "verified=1" in (r.getheader("Location") or "")
              and db("SELECT email_verified_at IS NOT NULL FROM users WHERE email = 'ada@example.com'") == [(1,)])
    check("verified user reaches the dashboard", other.get("/dashboard").status == 200)
    check("Registered event queued SendWelcomeEmail", db("SELECT job, payload FROM jobs") == [("SendWelcomeEmail", "ada@example.com")])
    log = open(os.path.join(ROOT, "storage", "logs", "asmvel.log")).read()
    check("Registered event ran sync listener", "user registered" in log)
    tok = other.csrf("/dashboard")
    victim_note = db("SELECT id FROM notes WHERE user_id = 1 LIMIT 1")[0][0]
    r = other.post(f"/notes/{victim_note}", form={"_token": tok, "_method": "DELETE"})
    check("cannot delete another user's note -> 403 (policy)", r.status == 403 and "This action is unauthorized." in r.text)
    check("@can hides other users' delete buttons", 'value="DELETE"' not in other.get("/dashboard").text)
    third = Client()
    tok = third.csrf("/register")
    r = third.post("/register", form={"_token": tok, "name": "Ada", "email": "ada@example.com", "password": "lovelace1", "password_confirmation": "lovelace1"})
    page = third.get("/register").text
    check("duplicate email rejected", r.status == 302 and "The email has already been taken." in page)
    check("old() refills the form, never the password", 'value="Ada"' in page and 'value="ada@example.com"' in page and "lovelace1" not in page)
    tok = third.csrf("/register")
    r = third.post("/register", form={"_token": tok, "name": "Bob", "email": "bob@example.com", "password": "short", "password_confirmation": "short"})
    check("short password rejected", "The password field must be at least 8 characters." in third.get("/register").text)
    tok = third.csrf("/register")
    r = third.post("/register", form={"_token": tok, "name": "Bob", "email": "bob@example.com", "password": "longenough", "password_confirmation": "different"})
    check("password confirmation checked", "The password field confirmation does not match." in third.get("/register").text)
    tok = third.csrf("/register")
    r = third.post("/register", headers={"X-CSRF-TOKEN": tok, "Accept": "application/json"}, form={"name": "", "email": "Not-An-Email"})
    j = json.loads(r.text) if r.status == 422 else {}
    check("JSON validation errors -> 422 like Laravel", r.status == 422
          and j.get("message") == "The name field is required. (and 3 more errors)"
          and j["errors"].get("email") == ["The email field must be lowercase.", "The email field must be a valid email address."]
          and j["errors"].get("password") == ["The password field is required."], r.text[:300])
    for _ in range(5):
        tok = third.csrf("/login")
        third.post("/login", form={"_token": tok, "email": "Nobody@Example.com", "password": "wrong-pass"})
    tok = third.csrf("/login")
    r = third.post("/login", form={"_token": tok, "email": "nobody@example.com", "password": "wrong-pass"})
    check("login throttled after 5 attempts", re.search(r"Too many login attempts\. Please try again in \d+ seconds\.", third.get("/login").text) is not None)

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
    j = json.loads(r.text)
    check("index is a paginator", r.status == 200 and j["total"] == 4 and len(j["data"]) == 4 and j["current_page"] == 1
          and j["last_page"] == 1 and j["per_page"] == 15 and j["from"] == 1 and j["to"] == 4
          and j["first_page_url"].endswith("/api/posts?page=1") and j["next_page_url"] is None
          and j["links"][0]["label"] == "&laquo; Previous" and j["links"][-1]["label"] == "Next &raquo;", r.text)
    r = a.get("/api/posts?per_page=2&page=2", headers=auth)
    j = json.loads(r.text)
    check("?per_page + ?page", j["total"] == 4 and len(j["data"]) == 2 and j["last_page"] == 2 and j["from"] == 3
          and j["prev_page_url"].endswith("page=1") and j["next_page_url"] is None, r.text)
    r = a.get("/api/posts?sort=-title&per_page=100", headers=auth)
    titles = [x["title"] for x in json.loads(r.text)["data"]]
    check("?sort=-title orders descending", titles == sorted(titles, reverse=True), str(titles))
    check("unknown sort column -> 400", a.get("/api/posts?sort=password", headers=auth).status == 400)
    r = a.get(f"/api/posts/{pid}?include=author", headers=auth)
    j = json.loads(r.text)
    check("?include=author eager-loads belongs_to, hides password",
          j["author"]["email"] == "test@example.com" and "password" not in j["author"] and "api_token" not in j["author"], r.text)
    r = a.get("/api/posts?include=nope", headers=auth)
    check("unknown relation -> 400", r.status == 400 and "undefined relationship [nope]" in r.text, r.text)
    check("timestamps are ISO-8601", re.fullmatch(r"\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d\.000000Z", p["created_at"] or "") is not None, str(p.get("created_at")))
    r = a.post("/api/posts", headers=auth, js={"body": "no title"})
    j = json.loads(r.text)
    check("missing title -> validation 422", r.status == 422 and j["errors"]["title"] == ["The title field is required."], r.text)
    r = a.post("/api/posts", headers=auth, js={"title": "x" * 256})
    check("max:255 rule -> 422", r.status == 422 and "255" in r.text)
    seeded = db("SELECT id FROM posts WHERE user_id IS NULL LIMIT 1")[0][0]
    r = a.request("PATCH", f"/api/posts/{seeded}", headers=auth, js={"title": "hijack"})
    check("updating another owner's post -> 403", r.status == 403 and "unauthorized" in r.text)
    r = a.get("/api/posts/424242", headers=auth)
    check("404 names the model", r.status == 404 and "No query results for model [App\\Models\\Post] 424242" in json.loads(r.text)["message"], r.text)
    r = a.request("DELETE", f"/api/posts/{pid}", headers=auth)
    check("destroy -> 204", r.status == 204 and r.text == "")
    check("soft delete keeps the row", db("SELECT deleted_at IS NOT NULL FROM posts WHERE id = ?", pid) == [(1,)])
    check("show deleted -> 404", a.get(f"/api/posts/{pid}", headers=auth).status == 404)
    check("deleted post left the index", json.loads(a.get("/api/posts", headers=auth).text)["total"] == 3)
    check("show non-numeric -> 404", a.get("/api/posts/abc", headers=auth).status == 404)
    for i in range(4):
        a.post("/api/posts", headers=auth, js={"title": f"Paged {i}"})
    t = Client().get("/").text
    check("home: Post::latest()->paginate(5) + links()", "Paged 3" in t and "Showing 1–5 of 7" in t and 'aria-current="page">1<' in t
          and "/?page=2\">Next &raquo;" in t and "Updated" not in t, t[-1500:])
    t = Client().get("/?page=2").text
    check("home page 2", "Hello from assembly" in t and "Paged 3" not in t and "Showing 6–7 of 7" in t)

    print("Concurrency")
    def hit(i):
        return Client().get(f"/hello/user{i}").status
    with concurrent.futures.ThreadPoolExecutor(32) as ex:
        statuses = list(ex.map(hit, range(300)))
    check("300 concurrent requests all 200", statuses.count(200) == 300, str(set(statuses)))


def queue_tests():
    r = cli("event:list")
    check("event:list shows listeners", "Registered" in r.stdout and "LogRegisteredUser" in r.stdout and "SendWelcomeEmail (ShouldQueue)" in r.stdout, r.stdout)
    r = cli("inspire")
    check("user command inspire", r.returncode == 0 and " - " in r.stdout, r.stdout + r.stderr)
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
    r = cli("queue:failed")
    check("queue:failed lists failed jobs", "database@default AlwaysFails" in r.stdout and "database@default NoSuchJob" in r.stdout, r.stdout)
    fid = db("SELECT id FROM failed_jobs WHERE job = 'AlwaysFails'")[0][0]
    r = cli("queue:retry", str(fid))
    check("queue:retry pushes the job back with 0 attempts",
          "DONE" in r.stdout and db("SELECT job, attempts FROM jobs WHERE job = 'AlwaysFails'") == [("AlwaysFails", 0)]
          and db("SELECT COUNT(*) FROM failed_jobs")[0][0] == 1, r.stdout)
    r = cli("queue:retry", "424242")
    check("queue:retry unknown id fails", r.returncode == 1 and "Unable to find failed job with ID [424242]" in r.stdout)
    db("DELETE FROM jobs WHERE job = 'AlwaysFails'")
    nid = db("SELECT id FROM failed_jobs")[0][0]
    check("queue:forget deletes one", cli("queue:forget", str(nid)).returncode == 0 and db("SELECT COUNT(*) FROM failed_jobs")[0][0] == 0)
    check("queue:forget unknown id fails", cli("queue:forget", str(nid)).returncode == 1)
    db("INSERT INTO failed_jobs (queue, job, payload, exception) VALUES ('default', 'A', '', 'x'), ('default', 'B', '', 'x')")
    r = cli("queue:retry", "all")
    check("queue:retry all", db("SELECT COUNT(*) FROM failed_jobs")[0][0] == 0 and db("SELECT COUNT(*) FROM jobs WHERE job IN ('A','B')")[0][0] == 2, r.stdout)
    db("DELETE FROM jobs WHERE job IN ('A','B')")
    db("INSERT INTO failed_jobs (queue, job, payload, exception) VALUES ('default', 'A', '', 'x')")
    r = cli("queue:flush")
    check("queue:flush", "All failed jobs deleted successfully." in r.stdout and db("SELECT COUNT(*) FROM failed_jobs")[0][0] == 0)
    check("queue:failed when empty", "No failed jobs found." in cli("queue:failed").stdout)


def tls_tests():
    import gzip
    import ssl
    tmp = os.path.join(ROOT, "storage", "framework", "testing-tls")
    os.makedirs(tmp, exist_ok=True)
    crt, key = os.path.join(tmp, "localhost.crt"), os.path.join(tmp, "localhost.key")
    subprocess.run(["openssl", "req", "-x509", "-newkey", "ec", "-pkeyopt", "ec_paramgen_curve:P-256", "-nodes", "-days", "1",
                    "-subj", "/CN=localhost", "-addext", "subjectAltName=DNS:localhost,IP:127.0.0.1",
                    "-keyout", key, "-out", crt], check=True, capture_output=True)
    def free_port():
        with socket.socket() as so:
            so.bind(("127.0.0.1", 0))
            return so.getsockname()[1]
    def wait_port(port):
        for _ in range(100):
            try:
                socket.create_connection(("127.0.0.1", port), timeout=1).close()
                return
            except OSError:
                time.sleep(0.05)
    tport = free_port()
    tls_srv = subprocess.Popen(
        [APP, "serve:tls"],
        cwd=ROOT,
        env=dict(ENV, TLS_HOST="127.0.0.1", TLS_PORT=str(tport), TLS_CERT=crt, TLS_KEY=key,
                 MAX_BODY_SIZE="4096", SERVER_WORKERS="2"),
        stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
    )
    try:
        wait_port(tport)
        ctx = ssl.create_default_context(cafile=crt)
        def get(path, method="GET", body=None, headers=None):
            conn = http.client.HTTPSConnection("localhost", tport, context=ctx, timeout=10)
            conn.request(method, path, body=body, headers=headers or {})
            r = conn.getresponse()
            r.data = r.read()
            conn.close()
            return r
        r = get("/css/app.css", headers={"Accept-Encoding": "gzip"})
        check("native TLS gzips CSS", r.getheader("Content-Encoding") == "gzip" and b"nav.pagination" in gzip.decompress(r.data)
              and "Accept-Encoding" in (r.getheader("Vary") or ""), str(r.headers))
        r = get("/css/app.css", headers={"Accept-Encoding": "zstd, br, gzip"})
        check("native TLS negotiates modern zstd (RFC 8878)", r.getheader("Content-Encoding") == "zstd"
              and "Accept-Encoding" in (r.getheader("Vary") or ""), str(r.headers))
        r = get("/css/app.css", headers={"Accept-Encoding": "zstd;q=0.1, br;q=0.9, gzip;q=0.5"})
        check("native TLS honors RFC 9110 q-values -> br (RFC 7932)", r.getheader("Content-Encoding") == "br", str(r.headers))
        r = get("/css/app.css", headers={"Accept-Encoding": "gzip;q=0"})
        check("native TLS honours gzip;q=0", r.getheader("Content-Encoding") is None and b"nav.pagination" in r.data)
        r = get("/", headers={"Accept-Encoding": "gzip"})
        check("HTML not gzipped by default (BREACH)", r.status == 200 and r.getheader("Content-Encoding") is None)
        r = get("/api/health", headers={"Want-Repr-Digest": "sha-256=5"})
        check("native HTTPS reaches the app with HSTS preload, Alt-Svc h3 & RFC 9530 Repr-Digest",
              r.status == 200 and b"ok" in r.data
              and "preload" in (r.getheader("Strict-Transport-Security") or "")
              and f'h3=":{tport}"' in (r.getheader("Alt-Svc") or "")
              and (r.getheader("Repr-Digest") or "").startswith("sha-256=:"), str(r.headers))
        r = get("/does-not-exist", headers={"Accept": "application/problem+json"})
        check("RFC 9457 Problem Details (application/problem+json)",
              r.status == 404 and "application/problem+json" in (r.getheader("Content-Type") or "")
              and b'"type":"about:blank"' in r.data and b'"status":404' in r.data, str(r.headers) + str(r.data))
        # TLS 1.3 ONLY: legacy TLS 1.2 must be rejected
        r12 = subprocess.run(["curl", "-sk", "--tls-max", "1.2", f"https://127.0.0.1:{tport}/api/health"],
                             capture_output=True, text=True, timeout=10)
        check("TLS 1.3 only: legacy TLS 1.2 rejected", r12.returncode != 0, r12.stdout + r12.stderr)
        # Native RFC 9113 HTTP/2 over TLS 1.3 ALPN (h2) with zstd + Repr-Digest
        rh2 = subprocess.run(["curl", "-sk", "--http2", "--compressed", "-H", "Want-Repr-Digest: sha-256=5",
                              "-D", "-", f"https://127.0.0.1:{tport}/api/health"],
                             capture_output=True, text=True, timeout=10)
        check("RFC 9113 HTTP/2 (h2 ALPN) + zstd + Repr-Digest",
              rh2.returncode == 0 and "HTTP/2 200" in rh2.stdout and "content-encoding: zstd" in rh2.stdout.lower()
              and "repr-digest: sha-256=:" in rh2.stdout.lower() and '"framework":"asmvel"' in rh2.stdout, rh2.stdout[:400])
        # Native RFC 9113 HTTP/2 cleartext (h2c prior knowledge) on main serve port
        rh2c = subprocess.run(["curl", "-sS", "--http2-prior-knowledge", "--compressed", "-D", "-",
                               f"http://127.0.0.1:{PORT}/api/health"],
                              capture_output=True, text=True, timeout=10)
        check("RFC 9113 HTTP/2 (h2c prior knowledge)",
              rh2c.returncode == 0 and "HTTP/2 200" in rh2c.stdout and '"framework":"asmvel"' in rh2c.stdout, rh2c.stdout[:300])
        # Native RFC 9114 HTTP/3 + RFC 9204 QPACK over OpenSSL 3.5 QUIC
        import ctypes
        libssl = ctypes.CDLL("libssl.so.3")
        vp = ctypes.c_void_p
        for fn in ["OSSL_QUIC_client_method", "SSL_CTX_new", "SSL_new", "SSL_new_stream"]:
            getattr(libssl, fn).restype = vp
        libssl.SSL_CTX_new.argtypes = [vp]; libssl.SSL_new.argtypes = [vp]
        libssl.SSL_set_fd.argtypes = [vp, ctypes.c_int]; libssl.SSL_set_alpn_protos.argtypes = [vp, ctypes.c_char_p, ctypes.c_uint]
        libssl.SSL_connect.argtypes = [vp]; libssl.SSL_new_stream.argtypes = [vp, ctypes.c_uint64]
        libssl.SSL_write.argtypes = [vp, ctypes.c_char_p, ctypes.c_int]; libssl.SSL_read.argtypes = [vp, ctypes.c_char_p, ctypes.c_int]
        libssl.SSL_stream_conclude.argtypes = [vp, ctypes.c_uint64]
        qctx = libssl.SSL_CTX_new(libssl.OSSL_QUIC_client_method())
        qssl = libssl.SSL_new(vp(qctx))
        libssl.SSL_set_alpn_protos(vp(qssl), b"\x02h3", 3)
        qs = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        qs.settimeout(5)
        qs.connect(("127.0.0.1", tport))
        libssl.SSL_set_fd(vp(qssl), qs.fileno())
        qok = False
        if libssl.SSL_connect(vp(qssl)) == 1:
            qstrm = libssl.SSL_new_stream(vp(qssl), 0)
            qpack = bytes([0x00, 0x00, 0xd1, 0xd7, 0x51, 11]) + b"/api/health" + bytes([0x50, 9]) + b"127.0.0.1"
            h3_req = bytes([0x01, len(qpack)]) + qpack
            libssl.SSL_write(vp(qstrm), h3_req, len(h3_req))
            libssl.SSL_stream_conclude(vp(qstrm), 0)
            qresp = bytearray()
            qbuf = ctypes.create_string_buffer(4096)
            while True:
                n = libssl.SSL_read(vp(qstrm), qbuf, 4096)
                if n <= 0:
                    break
                qresp.extend(qbuf.raw[:n])
            qok = b'"framework":"asmvel"' in qresp and len(qresp) > 40
            libssl.SSL_free(vp(qstrm))
        libssl.SSL_shutdown(vp(qssl)); libssl.SSL_free(vp(qssl)); libssl.SSL_CTX_free(vp(qctx)); qs.close()
        check("RFC 9114 HTTP/3 + RFC 9204 QPACK over OpenSSL 3.5 QUIC", qok)
        # AI-first Omarchy-style diagnostics & skills
        rai = cli("ai:diagnose", "--json")
        check("anvil ai:diagnose --json emits scrubbed bundle",
              rai.returncode == 0 and '"framework":"Asmvel"' in rai.stdout and '"HTTP/3 QUIC/QPACK' in rai.stdout
              and "[REDACTED]" in rai.stdout and ENV["APP_KEY"] not in rai.stdout, rai.stdout[:300])
        rsk = subprocess.run([os.path.abspath(os.path.join(ROOT, "..", "..", "anvil")), "skill:list"],
                             cwd=ROOT, capture_output=True, text=True, timeout=15)
        check("anvil skill:list lists installable agent skills",
              rsk.returncode == 0 and "asmvel-debug" in rsk.stdout and "asmvel-rpc" in rsk.stdout, rsk.stdout)
        # Multi-disk storage: local/custom FILESYSTEM_ROOT + built-in native S3 AWS SigV4 client
        import hmac, threading, tempfile
        from http.server import BaseHTTPRequestHandler, HTTPServer
        with tempfile.TemporaryDirectory() as fs_root:
            rloc = subprocess.run([APP, "storage:put", "nested/hello.txt", "hello-local-fs"],
                                  cwd=ROOT, capture_output=True, text=True, timeout=15,
                                  env=dict(ENV, FILESYSTEM_DISK="local", FILESYSTEM_ROOT=fs_root))
            rget = subprocess.run([APP, "storage:get", "nested/hello.txt"],
                                  cwd=ROOT, capture_output=True, text=True, timeout=15,
                                  env=dict(ENV, FILESYSTEM_DISK="local", FILESYSTEM_ROOT=fs_root))
            rdel = subprocess.run([APP, "storage:delete", "nested/hello.txt"],
                                  cwd=ROOT, capture_output=True, text=True, timeout=15,
                                  env=dict(ENV, FILESYSTEM_DISK="local", FILESYSTEM_ROOT=fs_root))
            check("multi-disk storage: local/custom FILESYSTEM_ROOT put/get/delete",
                  rloc.returncode == 0 and rget.returncode == 0 and rget.stdout == "hello-local-fs"
                  and rdel.returncode == 0 and not os.path.exists(os.path.join(fs_root, "nested", "hello.txt")),
                  rloc.stdout + rloc.stderr + rget.stdout)
        # Built-in S3 / R2 / MinIO SigV4 verification against live mock S3 server
        s3_store = {}
        s3_sigs_ok = []
        s3_key, s3_secret, s3_region, s3_bucket = "AKIAASMVELTEST", "wJalrXUtnFEMI/K7MDENG/bPxRfiCYASMVEL", "auto", "asmvel-bucket"
        class MockS3(BaseHTTPRequestHandler):
            def log_message(self, *a): pass
            def _verify_sigv4(self, method, body):
                amz_date = self.headers.get("x-amz-date", "")
                p_hash = self.headers.get("x-amz-content-sha256", "")
                auth = self.headers.get("Authorization", "")
                host = self.headers.get("Host", "")
                ymd = amz_date[:8]
                want_phash = hashlib.sha256(body).hexdigest()
                canon = f"{method}\n{self.path}\n\nhost:{host}\nx-amz-content-sha256:{want_phash}\nx-amz-date:{amz_date}\n\nhost;x-amz-content-sha256;x-amz-date\n{want_phash}"
                sts = f"AWS4-HMAC-SHA256\n{amz_date}\n{ymd}/{s3_region}/s3/aws4_request\n{hashlib.sha256(canon.encode()).hexdigest()}"
                k1 = hmac.new(("AWS4" + s3_secret).encode(), ymd.encode(), hashlib.sha256).digest()
                k2 = hmac.new(k1, s3_region.encode(), hashlib.sha256).digest()
                k3 = hmac.new(k2, b"s3", hashlib.sha256).digest()
                k4 = hmac.new(k3, b"aws4_request", hashlib.sha256).digest()
                sig = hmac.new(k4, sts.encode(), hashlib.sha256).hexdigest()
                want_auth = f"AWS4-HMAC-SHA256 Credential={s3_key}/{ymd}/{s3_region}/s3/aws4_request, SignedHeaders=host;x-amz-content-sha256;x-amz-date, Signature={sig}"
                ok = (p_hash == want_phash and auth == want_auth)
                s3_sigs_ok.append((method, ok))
                return ok
            def do_PUT(self):
                n = int(self.headers.get("Content-Length", "0"))
                body = self.rfile.read(n)
                if not self._verify_sigv4("PUT", body):
                    self.send_response(403); self.end_headers(); return
                s3_store[self.path] = body
                self.send_response(200); self.send_header("Content-Length", "0"); self.end_headers()
            def do_GET(self):
                if not self._verify_sigv4("GET", b""):
                    self.send_response(403); self.end_headers(); return
                data = s3_store.get(self.path)
                if data is None:
                    self.send_response(404); self.send_header("Content-Length", "0"); self.end_headers(); return
                self.send_response(200); self.send_header("Content-Length", str(len(data))); self.end_headers(); self.wfile.write(data)
            def do_DELETE(self):
                if not self._verify_sigv4("DELETE", b""):
                    self.send_response(403); self.end_headers(); return
                s3_store.pop(self.path, None)
                self.send_response(204); self.send_header("Content-Length", "0"); self.end_headers()
        s3_srv = HTTPServer(("127.0.0.1", 0), MockS3)
        s3_port = s3_srv.server_address[1]
        threading.Thread(target=s3_srv.serve_forever, daemon=True).start()
        s3_env = dict(ENV, FILESYSTEM_DISK="s3", AWS_ACCESS_KEY_ID=s3_key, AWS_SECRET_ACCESS_KEY=s3_secret,
                      AWS_DEFAULT_REGION=s3_region, AWS_BUCKET=s3_bucket, AWS_ENDPOINT=f"http://127.0.0.1:{s3_port}")
        try:
            sp = subprocess.run([APP, "storage:put", "docs/readme.txt", "hello-s3-sigv4"], cwd=ROOT, capture_output=True, text=True, timeout=15, env=s3_env)
            sg = subprocess.run([APP, "storage:get", "docs/readme.txt"], cwd=ROOT, capture_output=True, text=True, timeout=15, env=s3_env)
            sd = subprocess.run([APP, "storage:delete", "docs/readme.txt"], cwd=ROOT, capture_output=True, text=True, timeout=15, env=s3_env)
            sg2 = subprocess.run([APP, "storage:get", "docs/readme.txt"], cwd=ROOT, capture_output=True, text=True, timeout=15, env=s3_env)
        finally:
            s3_srv.shutdown()
        check("native S3/R2 client (AWS SigV4 PUT/GET/DELETE verified cryptographically)",
              sp.returncode == 0 and sg.returncode == 0 and sg.stdout == "hello-s3-sigv4"
              and sd.returncode == 0 and sg2.returncode != 0
              and len(s3_sigs_ok) == 4 and all(ok for _, ok in s3_sigs_ok),
              f"rc={sp.returncode}/{sg.returncode}/{sd.returncode}/{sg2.returncode} out={sg.stdout!r} sigs={s3_sigs_ok}")
        # Official Inertia.js v1/v2 protocol spec tests
        ri1 = get("/inertia-demo")
        check("Inertia.js initial visit renders HTML5 data-page shell + Vary: X-Inertia",
              ri1.status == 200 and b'id="app" data-page="' in ri1.data and b"Dashboard" in ri1.data
              and "X-Inertia" in (ri1.getheader("Vary") or ""), str(ri1.headers) + str(ri1.data[:200]))
        ri2 = get("/inertia-demo", headers={"X-Inertia": "true", "X-Inertia-Version": "1"})
        j2 = json.loads(ri2.data.decode()) if ri2.status == 200 else {}
        check("Inertia.js XHR visit returns JSON page object + X-Inertia: true",
              ri2.status == 200 and ri2.getheader("X-Inertia") == "true" and j2.get("component") == "Dashboard"
              and j2.get("props", {}).get("user") == "Alice" and j2.get("version") == "1", str(ri2.headers) + str(j2))
        ri3 = get("/inertia-demo", headers={"X-Inertia": "true", "X-Inertia-Version": "stale-v0"})
        check("Inertia.js asset version mismatch -> 409 Conflict + X-Inertia-Location",
              ri3.status == 409 and ri3.getheader("X-Inertia-Location") == "/inertia-demo", str(ri3.status) + str(ri3.headers))
        ri4 = get("/inertia-demo", headers={"X-Inertia": "true", "X-Inertia-Version": "1",
                                            "X-Inertia-Partial-Component": "Dashboard",
                                            "X-Inertia-Partial-Data": "user"})
        j4 = json.loads(ri4.data.decode()) if ri4.status == 200 else {}
        check("Inertia.js partial reload filters props to X-Inertia-Partial-Data",
              ri4.status == 200 and list(j4.get("props", {}).keys()) == ["user"] and j4["props"]["user"] == "Alice", str(j4))
        ri5 = get("/inertia-demo", method="PUT", headers={"X-Inertia": "true"})
        check("Inertia.js PUT redirect converted 302 -> 303 See Other",
              ri5.status == 303 and ri5.getheader("Location") == "/inertia-demo", str(ri5.status) + str(ri5.headers))
        r = get("/login", method="POST", body=b"x" * 5000, headers={"Content-Type": "application/x-www-form-urlencoded"})
        check("native TLS enforces MAX_BODY_SIZE", r.status == 413, str(r.status))
        conn = http.client.HTTPSConnection("localhost", tport, context=ctx, timeout=10)
        conn.request("GET", "/api/health")
        r1 = conn.getresponse(); r1.read()
        conn.request("GET", "/api/health")
        r2 = conn.getresponse(); r2.read()
        conn.close()
        check("native TLS keep-alive reuse works", r1.status == 200 and r2.status == 200)

        # Native OpenSSL SMTP client: implicit TLS (smtps) and STARTTLS, verified via SSL_CERT_FILE
        for mode, enc in (("tls", "smtps"), ("starttls", "starttls")):
            sink = SmtpSink(tls=mode, cert=(crt, key))
            db("INSERT INTO jobs (queue, job, payload, attempts, available_at, created_at) VALUES ('tls', 'SendWelcomeEmail', 'tls@example.com', 0, 0, 0)")
            r = subprocess.run([APP, "queue:work", "--queue=tls", "--stop-when-empty"], cwd=ROOT, capture_output=True, text=True, timeout=60,
                               env=dict(ENV, MAIL_MAILER="smtp", MAIL_HOST="localhost", MAIL_PORT=str(sink.port),
                                        MAIL_ENCRYPTION=enc, MAIL_USERNAME="u", MAIL_PASSWORD="p", SSL_CERT_FILE=crt))
            ok = "DONE" in r.stdout and len(sink.messages) == 1 and b"tls@example.com" in sink.messages[0]
            if mode == "starttls":
                ok = ok and sink.commands[:2] == ["EHLO localhost", "STARTTLS"] and "<tls>" in sink.commands
            check(f"native OpenSSL SMTP delivers over {enc}", ok, r.stdout + r.stderr + str(sink.commands))
        # Untrusted certificate is refused when CA is not trusted
        sink = SmtpSink(tls="tls", cert=(crt, key))
        db("INSERT INTO jobs (queue, job, payload, attempts, available_at, created_at) VALUES ('tlsbad', 'SendWelcomeEmail', 'bad@example.com', 0, 0, 0)")
        r = subprocess.run([APP, "queue:work", "--queue=tlsbad", "--stop-when-empty"], cwd=ROOT, capture_output=True, text=True, timeout=60,
                           env=dict(ENV, MAIL_MAILER="smtp", MAIL_HOST="localhost", MAIL_PORT=str(sink.port),
                                    MAIL_ENCRYPTION="smtps", MAIL_USERNAME="u", MAIL_PASSWORD="p",
                                    SSL_CERT_FILE="/dev/null", SSL_CERT_DIR="/nonexistent"))
        check("native OpenSSL SMTP refuses an unverified certificate",
              ("FAIL" in r.stdout or "RETRY" in r.stdout) and not sink.messages, r.stdout + r.stderr)
        db("DELETE FROM jobs WHERE queue = 'tlsbad'")
    finally:
        tls_srv.terminate()
        tls_srv.wait(timeout=5)


def http_spec_tests():
    import gzip
    def raw_req(payload):
        with socket.create_connection(("127.0.0.1", PORT), timeout=5) as s:
            s.sendall(payload)
            s.shutdown(socket.SHUT_WR)
            chunks = []
            while True:
                b = s.recv(65536)
                if not b:
                    break
                chunks.append(b)
            return b"".join(chunks)

    # Mandatory Host header on HTTP/1.1 (RFC 9112 §3.2)
    r = raw_req(b"GET /api/health HTTP/1.1\r\nConnection: close\r\n\r\n")
    check("RFC 9112: missing Host -> 400", r.startswith(b"HTTP/1.1 400 "), repr(r[:80]))
    r = raw_req(b"GET /api/health HTTP/1.1\r\nHost: a\r\nHost: b\r\nConnection: close\r\n\r\n")
    check("RFC 9112: duplicate Host -> 400", r.startswith(b"HTTP/1.1 400 "), repr(r[:80]))
    # Request smuggling: Transfer-Encoding + Content-Length -> 400
    r = raw_req(b"POST /api/health HTTP/1.1\r\nHost: 127.0.0.1\r\nTransfer-Encoding: chunked\r\nContent-Length: 4\r\nConnection: close\r\n\r\n0\r\n\r\n")
    check("RFC 9112: TE + Content-Length smuggling -> 400", r.startswith(b"HTTP/1.1 400 "), repr(r[:80]))
    r = raw_req(b"POST /api/health HTTP/1.1\r\nHost: 127.0.0.1\r\nContent-Length: 2\r\nContent-Length: 5\r\nConnection: close\r\n\r\nhi")
    check("RFC 9112: conflicting Content-Length -> 400", r.startswith(b"HTTP/1.1 400 "), repr(r[:80]))
    # Unsupported HTTP version -> 505
    r = raw_req(b"GET /api/health HTTP/2.0\r\nHost: 127.0.0.1\r\nConnection: close\r\n\r\n")
    check("RFC 9112: HTTP/2.0 on H1 -> 505", r.startswith(b"HTTP/1.1 505 "), repr(r[:80]))
    # URI Too Long -> 414
    r = raw_req(b"GET /" + b"a" * 9000 + b" HTTP/1.1\r\nHost: 127.0.0.1\r\nConnection: close\r\n\r\n")
    check("RFC 9110: URI > 8 KiB -> 414", r.startswith(b"HTTP/1.1 414 "), repr(r[:80]))
    # Absolute-form target (RFC 9112 §3.2.2)
    r = raw_req(b"GET http://127.0.0.1/api/health HTTP/1.1\r\nHost: 127.0.0.1\r\nConnection: close\r\n\r\n")
    check("RFC 9112: absolute-form URI -> 200", r.startswith(b"HTTP/1.1 200 ") and b"\"status\":\"ok\"" in r, repr(r[:120]))
    # Date header on every response (RFC 9110 §6.6.1)
    check("RFC 9110: Date header (IMF-fixdate) present", b"\r\nDate: " in r and b" GMT\r\n" in r, repr(r[:250]))
    # OPTIONS * and OPTIONS /api/health + Allow header on 405
    r = raw_req(b"OPTIONS * HTTP/1.1\r\nHost: 127.0.0.1\r\nConnection: close\r\n\r\n")
    check("RFC 9110: OPTIONS * -> 200 + Allow", r.startswith(b"HTTP/1.1 200 ") and b"\r\nAllow: " in r, repr(r[:200]))
    r = raw_req(b"OPTIONS /api/health HTTP/1.1\r\nHost: 127.0.0.1\r\nConnection: close\r\n\r\n")
    check("RFC 9110: OPTIONS /api/health -> 204 + Allow", r.startswith(b"HTTP/1.1 204 ") and b"GET" in r and b"HEAD" in r, repr(r[:200]))
    r = raw_req(b"DELETE /api/health HTTP/1.1\r\nHost: 127.0.0.1\r\nConnection: close\r\n\r\n")
    check("RFC 9110: 405 includes Allow header", r.startswith(b"HTTP/1.1 405 ") and b"\r\nAllow: " in r and b"GET" in r, repr(r[:200]))
    # Expect: 100-continue and unknown Expect -> 417
    r = raw_req(b"POST /api/health HTTP/1.1\r\nHost: 127.0.0.1\r\nExpect: bogus\r\nConnection: close\r\n\r\n")
    check("RFC 9110: unknown Expect -> 417", r.startswith(b"HTTP/1.1 417 "), repr(r[:80]))
    with socket.create_connection(("127.0.0.1", PORT), timeout=5) as s:
        s.sendall(b"GET /api/health HTTP/1.1\r\nHost: 127.0.0.1\r\nExpect: 100-continue\r\nConnection: close\r\n\r\n")
        resp = b""
        while b"\"status\"" not in resp and len(resp) < 4096:
            chunk = s.recv(4096)
            if not chunk:
                break
            resp += chunk
    check("RFC 9110: Expect: 100-continue sends 100 then 200",
          resp.startswith(b"HTTP/1.1 100 Continue\r\n\r\nHTTP/1.1 200 "), repr(resp[:120]))
    # Static file ETag, If-None-Match (304), Range (206), invalid Range (416)
    c = Client()
    r = c.get("/css/app.css")
    etag = r.getheader("ETag") or ""
    check("RFC 9110: static file emits ETag, Last-Modified, Accept-Ranges",
          r.status == 200 and etag.startswith('"') and r.getheader("Last-Modified") and r.getheader("Accept-Ranges") == "bytes", str(r.headers))
    r304 = c.get("/css/app.css", headers={"If-None-Match": etag})
    check("RFC 9110: If-None-Match -> 304 Not Modified", r304.status == 304 and r304.body == b"", f"{r304.status} {len(r304.body)}")
    r206 = c.get("/css/app.css", headers={"Range": "bytes=0-15"})
    check("RFC 9110: Range bytes=0-15 -> 206 Partial Content",
          r206.status == 206 and len(r206.body) == 16 and r206.body == r.body[:16]
          and (r206.getheader("Content-Range") or "").startswith("bytes 0-15/"),
          f"{r206.status} {r206.getheader('Content-Range')}")
    r416 = c.get("/css/app.css", headers={"Range": "bytes=9999999-99999999"})
    check("RFC 9110: unsatisfiable Range -> 416", r416.status == 416 and bool(r416.getheader("Content-Range")), f"{r416.status} {r416.headers}")
    # Native gzip on JSON API + Vary + q=0 (use /api/health or /up? -> /api/health is >32 bytes)
    r_gz = c.get("/api/health", headers={"Accept-Encoding": "gzip"})
    check("RFC 9110: native gzip on JSON API + Vary",
          r_gz.status == 200 and r_gz.getheader("Content-Encoding") == "gzip"
          and "Accept-Encoding" in (r_gz.getheader("Vary") or "")
          and b'"status":"ok"' in gzip.decompress(r_gz.body), str(r_gz.headers))
    r_q0 = c.get("/api/health", headers={"Accept-Encoding": "gzip;q=0"})
    check("RFC 9110: gzip;q=0 disables compression",
          r_q0.status == 200 and r_q0.getheader("Content-Encoding") is None and b'"status":"ok"' in r_q0.body, str(r_q0.headers))
    # Full RFC 9110 §13 Conditional Requests & §14 Suffix Ranges & §5.5/§8.6 Framing
    lm = r.getheader("Last-Modified") or ""
    r_weak = c.get("/css/app.css", headers={"If-None-Match": f'"other", W/{etag}'})
    check("RFC 9110 §13.1.2: multi-ETag + weak If-None-Match -> 304", r_weak.status == 304, str(r_weak.status))
    r_ims = c.get("/css/app.css", headers={"If-Modified-Since": lm})
    check("RFC 9110 §13.1.3: If-Modified-Since -> 304", r_ims.status == 304, str(r_ims.status))
    r_ims_old = c.get("/css/app.css", headers={"If-Modified-Since": "Sun, 06 Nov 1994 08:49:37 GMT"})
    check("RFC 9110 §13.1.3: old If-Modified-Since -> 200", r_ims_old.status == 200, str(r_ims_old.status))
    r_ims_ign = c.get("/css/app.css", headers={"If-None-Match": '"nope"', "If-Modified-Since": lm})
    check("RFC 9110 §13.1.3: If-Modified-Since ignored when If-None-Match present", r_ims_ign.status == 200, str(r_ims_ign.status))
    r_im_ok = c.get("/css/app.css", headers={"If-Match": etag})
    check("RFC 9110 §13.1.1: matching If-Match -> 200", r_im_ok.status == 200, str(r_im_ok.status))
    r_im_bad = c.get("/css/app.css", headers={"If-Match": '"stale-etag"'})
    check("RFC 9110 §13.1.1: mismatched If-Match -> 412", r_im_bad.status == 412, str(r_im_bad.status))
    r_im_weak = c.get("/css/app.css", headers={"If-Match": f"W/{etag}"})
    check("RFC 9110 §8.8.3.2: weak ETag rejected by strong If-Match -> 412", r_im_weak.status == 412, str(r_im_weak.status))
    r_ius_bad = c.get("/css/app.css", headers={"If-Unmodified-Since": "Sun, 06 Nov 1994 08:49:37 GMT"})
    check("RFC 9110 §13.1.4: stale If-Unmodified-Since -> 412", r_ius_bad.status == 412, str(r_ius_bad.status))
    r_ir_ok = c.get("/css/app.css", headers={"Range": "bytes=0-15", "If-Range": etag})
    check("RFC 9110 §13.1.5: matching If-Range -> 206", r_ir_ok.status == 206 and len(r_ir_ok.body) == 16, str(r_ir_ok.status))
    r_ir_miss = c.get("/css/app.css", headers={"Range": "bytes=0-15", "If-Range": '"stale"'})
    check("RFC 9110 §13.1.5: mismatched If-Range -> full 200", r_ir_miss.status == 200 and len(r_ir_miss.body) == len(r.body), str(r_ir_miss.status))
    r_suf = c.get("/css/app.css", headers={"Range": "bytes=-16"})
    check("RFC 9110 §14.1.2: suffix Range bytes=-16 -> 206",
          r_suf.status == 206 and len(r_suf.body) == 16 and r_suf.body == r.body[-16:], str(r_suf.status))
    # RFC 9110 §5.5 CTL rejection, §8.6 comma-separated Content-Length, §9.3.6/§9.3.8 TRACE/CONNECT, RFC 9112 §7.1 chunk CRLF
    r_ctl = raw_req(b"GET /api/health HTTP/1.1\r\nHost: 127.0.0.1\r\nX-Bad: a\x01b\r\nConnection: close\r\n\r\n")
    check("RFC 9110 §5.5: CTL char in header value -> 400", r_ctl.startswith(b"HTTP/1.1 400 "), repr(r_ctl[:80]))
    r_cl_eq = raw_req(b"POST /api/health HTTP/1.1\r\nHost: 127.0.0.1\r\nContent-Length: 0, 0\r\nConnection: close\r\n\r\n")
    check("RFC 9110 §8.6: identical comma-separated Content-Length accepted", not r_cl_eq.startswith(b"HTTP/1.1 400 "), repr(r_cl_eq[:80]))
    r_cl_ne = raw_req(b"POST /api/health HTTP/1.1\r\nHost: 127.0.0.1\r\nContent-Length: 2, 5\r\nConnection: close\r\n\r\nhi")
    check("RFC 9110 §8.6: conflicting comma-separated Content-Length -> 400", r_cl_ne.startswith(b"HTTP/1.1 400 "), repr(r_cl_ne[:80]))
    r_chk_bad = raw_req(b"POST /api/health HTTP/1.1\r\nHost: 127.0.0.1\r\nTransfer-Encoding: chunked\r\nConnection: close\r\n\r\n2\r\nhiXX0\r\n\r\n")
    check("RFC 9112 §7.1: missing CRLF after chunk-data -> 400", r_chk_bad.startswith(b"HTTP/1.1 400 "), repr(r_chk_bad[:80]))
    r_trace = raw_req(b"TRACE /api/health HTTP/1.1\r\nHost: 127.0.0.1\r\nConnection: close\r\n\r\n")
    check("RFC 9110 §9.3.8: TRACE rejected -> 405", r_trace.startswith(b"HTTP/1.1 405 "), repr(r_trace[:80]))
    r_conn = raw_req(b"CONNECT example.com:443 HTTP/1.1\r\nHost: example.com:443\r\nConnection: close\r\n\r\n")
    check("RFC 9110 §9.3.6: CONNECT -> 501", r_conn.startswith(b"HTTP/1.1 501 "), repr(r_conn[:80]))


def artisan_pkg_tests():
    import shutil, tempfile
    if not os.path.exists(ARTISAN):
        return
    r = subprocess.run([ARTISAN, "package:list"], cwd=ROOT, capture_output=True, text=True, timeout=15)
    check("compiled x86-64 anvil package:list",
          r.returncode == 0 and "core" in r.stdout and "tls" in r.stdout and "database" in r.stdout, r.stdout + r.stderr)
    subprocess.run([ARTISAN, "view:cache"], cwd=ROOT, capture_output=True, text=True, timeout=30, env=ENV)
    r = subprocess.run([ARTISAN, "about"], cwd=ROOT, capture_output=True, text=True, timeout=15, env=ENV)
    check("AOT compiled views active in about", r.returncode == 0 and "CACHED (" in r.stdout, r.stdout)
    # Test git-backed package:sync + build in a standalone throwaway app directory!
    tmp = tempfile.mkdtemp(prefix="asmvel-git-pkg-")
    try:
        os.makedirs(os.path.join(tmp, "routes"), exist_ok=True)
        with open(os.path.join(tmp, "asmvel.packages"), "w") as f:
            f.write(f"framework_git = {REPO_ROOT}\npackages = core crypto http database console\n")
        with open(os.path.join(tmp, "routes", "api.s"), "w") as f:
            f.write('.include "asmvel.inc"\nroute "GET", "/ping", ping_h\ncontroller_fn ping_h\n    respond_text "pong"\nend_fn\n')
        rs = subprocess.run([ARTISAN, "package:sync"], cwd=tmp, capture_output=True, text=True, timeout=30)
        check("anvil package:sync fetches framework via git",
              rs.returncode == 0 and os.path.isdir(os.path.join(tmp, ".asmvel", "framework", "packages", "core")),
              rs.stdout + rs.stderr)
        rb = subprocess.run([ARTISAN, "build"], cwd=tmp, capture_output=True, text=True, timeout=30)
        check("standalone app builds minimal package subset (zero tls/view/mail/auth)",
              rb.returncode == 0 and os.path.exists(os.path.join(tmp, "build", "app")),
              rb.stdout + rb.stderr)
        ra = subprocess.run([os.path.join(tmp, "build", "app"), "route:list"], cwd=tmp, capture_output=True, text=True, timeout=15)
        check("standalone minimal app runs route:list with /ping",
              ra.returncode == 0 and "/ping" in ra.stdout, ra.stdout + ra.stderr)
    finally:
        shutil.rmtree(tmp, ignore_errors=True)


class SmtpSink:
    """Minimal SMTP server: multi-line EHLO, AUTH PLAIN, dot-unstuffing, optional rejection."""

    def __init__(self, reject_rcpt=False, tls=None, cert=None):
        import ssl
        import threading
        self.tls = tls
        if tls:
            self.ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
            self.ctx.load_cert_chain(cert[0], cert[1])
        self.sock = socket.socket()
        self.sock.bind(("127.0.0.1", 0))
        self.sock.listen(4)
        self.port = self.sock.getsockname()[1]
        self.reject_rcpt = reject_rcpt
        self.auth, self.mail_from, self.rcpt, self.messages, self.commands = None, None, [], [], []
        threading.Thread(target=self.serve, daemon=True).start()

    def serve(self):
        while True:
            try:
                conn, _ = self.sock.accept()
            except OSError:
                return
            if self.tls == "tls":
                try:
                    conn = self.ctx.wrap_socket(conn, server_side=True)
                except OSError:
                    continue
            with conn:
                f = conn.makefile("rb")
                conn.sendall(b"220 sink.test ESMTP ready\r\n")
                while True:
                    line = f.readline()
                    if not line:
                        break
                    cmd = line.rstrip(b"\r\n").decode()
                    self.commands.append(cmd)
                    verb = cmd.split(" ")[0].upper()
                    if verb == "EHLO":
                        starttls = b"250-STARTTLS\r\n" if self.tls == "starttls" and not hasattr(conn, "cipher") else b""
                        conn.sendall(b"250-sink.test\r\n" + starttls + b"250-AUTH PLAIN LOGIN\r\n250 SIZE 1000000\r\n")
                    elif verb == "STARTTLS":
                        conn.sendall(b"220 2.0.0 ready for TLS\r\n")
                        conn = self.ctx.wrap_socket(conn, server_side=True)
                        f = conn.makefile("rb")
                        self.commands.append("<tls>")
                    elif verb == "AUTH":
                        import base64
                        self.auth = base64.b64decode(cmd.split(" ")[2])
                        conn.sendall(b"235 2.7.0 ok\r\n")
                    elif verb == "MAIL":
                        self.mail_from = cmd[10:]
                        conn.sendall(b"250 ok\r\n")
                    elif verb == "RCPT":
                        if self.reject_rcpt:
                            conn.sendall(b"550 5.1.1 no such user\r\n")
                        else:
                            self.rcpt.append(cmd[8:])
                            conn.sendall(b"250 ok\r\n")
                    elif verb == "DATA":
                        conn.sendall(b"354 go ahead\r\n")
                        data = b""
                        while True:
                            l = f.readline()
                            if l in (b".\r\n", b""):
                                break
                            data += l[1:] if l.startswith(b"..") else l
                        self.messages.append(data)
                        conn.sendall(b"250 2.0.0 queued\r\n")
                    elif verb == "QUIT":
                        conn.sendall(b"221 bye\r\n")
                        break
                    else:
                        conn.sendall(b"502 unknown\r\n")


def mail_tests():
    import email
    import email.policy
    sink = SmtpSink()
    env = dict(ENV, MAIL_MAILER="smtp", MAIL_HOST="localhost", MAIL_PORT=str(sink.port), MAIL_USERNAME="mailer",
               MAIL_PASSWORD="s3cret pass", MAIL_FROM_ADDRESS="noreply@asmvel.test", MAIL_FROM_NAME="Asmvel Team \u2709",
               APP_URL="https://app.test")
    def work(e):
        return subprocess.run([APP, "queue:work", "--stop-when-empty"], cwd=ROOT, env=e, capture_output=True, text=True, timeout=60)
    def push(payload):
        db("INSERT INTO jobs (queue, job, payload, attempts, available_at, created_at) VALUES ('default', 'SendWelcomeEmail', ?, 0, 0, 0)", payload)
    push("grace@example.com")
    r = work(env)
    check("SMTP mailer delivers queued mail", "SendWelcomeEmail ... DONE" in r.stdout and len(sink.messages) == 1, r.stdout + r.stderr)
    check("SMTP AUTH PLAIN credentials", sink.auth == b"\0mailer\0s3cret pass", repr(sink.auth))
    check("SMTP envelope", sink.mail_from == "<noreply@asmvel.test>" and sink.rcpt == ["<grace@example.com>"], f"{sink.mail_from} {sink.rcpt}")
    check("SMTP EHLO then QUIT", sink.commands[0] == "EHLO localhost" and sink.commands[-1] == "QUIT", str(sink.commands))
    raw = sink.messages[0] if sink.messages else b""
    msg = email.message_from_bytes(raw, policy=email.policy.default)
    body = msg.get_content() if raw else ""
    check("mail headers decode", msg["Subject"] == "Welcome to Asmvel!" and msg["From"].addresses[0].display_name == "Asmvel Team \u2709"
          and msg["To"] == "grace@example.com" and msg["Message-ID"].endswith("@asmvel.test>") and msg["Date"] is not None, str(msg)[:400])
    check("mail body is quoted-printable HTML", msg.get_content_type() == "text/html" and "Hi grace@example.com" in body
          and "na\u00efve caf\u00e9" in body and "https://app.test/dashboard" in body, body[:300])
    check("mail lines are CRLF and <= 76 chars", all(len(l) <= 76 for l in raw.split(b"\r\n")) and b"\n" not in raw.replace(b"\r\n", b""))
    db("DELETE FROM jobs")
    # header injection: an address with CR/LF is refused before anything is sent
    push("x@example.com\r\nBcc: victim@example.com")
    r = work(env)
    check("CRLF in recipient refused", "RETRY" in r.stdout and len(sink.messages) == 1, r.stdout)
    db("DELETE FROM jobs")
    # a rejected recipient fails the job (and it is retried)
    bad = SmtpSink(reject_rcpt=True)
    push("nobody@example.com")
    r = work(dict(env, MAIL_PORT=str(bad.port)))
    check("SMTP 550 fails the job", "RETRY" in r.stdout and not bad.messages, r.stdout)
    db("DELETE FROM jobs")
    r = work(dict(env, MAIL_PORT="1"))
    check("unreachable SMTP is an error, not a crash", r.returncode == 0)
    log = open(os.path.join(ROOT, "storage", "logs", "asmvel.log")).read()
    check("mail errors are logged", "SMTP server rejected" in log and "invalid recipient" in log)


if __name__ == "__main__":
    main()
