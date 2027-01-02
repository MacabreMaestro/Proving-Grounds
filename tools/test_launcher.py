"""Tests the launcher against a stand-in for GitHub on this computer.

    python tools/test_launcher.py [--godot PATH] [--warbound-waters ZIP] [--exported PATH_TO_NEW_LAUNCHER --old PATH_TO_OLD_LAUNCHER]

Builds test releases of a game (each a zip with a small program in it), serves them the way GitHub
does (the releases API with ETags, release files, the raw catalog), and runs the launcher's self
test (launcher/tests/self_test.gd) headless against it. Nothing is sent anywhere.

With --old and --exported (two exported launchers, the new one with a higher version), it also
tests that the old one replaces itself with the new one.
"""
import argparse
import hashlib
import http.server
import json
import os
import shutil
import subprocess
import sys
import tempfile
import threading
import time
import zipfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
REPO = "MacabreMaestro/Proving-Grounds"
DEFAULT_GODOT = r"C:\Program Files (x86)\Steam\steamapps\common\Godot Engine\godot.windows.opt.tools.64.exe"


def sha256(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


class Fixtures:
    """The test releases. Step n shows the releases of the first n."""

    def __init__(self, work, program, real_warbound=None):
        self.work = work
        self.real_warbound = real_warbound
        self.files = os.path.join(work, "files")
        os.makedirs(self.files, exist_ok=True)
        self.step = 0
        self.port = 0
        self.releases = []   # (tag, assets: [(name, path, digest or None)], body)
        for n, version in enumerate(["0.2.16", "0.2.17", "0.2.18"]):
            self.game(version, program, digest=(n == 1))
        self.game("0.2.19", program, wrong_sum=True)
        self.game("0.2.20", program, escape=True)
        self.launcher_release = None
        self.windows_only = self.warbound_waters(program)

    def warbound_waters(self, program):
        """A release of a game that is only for Windows: `program` as WarboundWaters.exe, or the zip given with --warbound-waters."""
        path = self.real_warbound
        if not path:
            path = os.path.join(self.files, "warbound-waters", "WarboundWaters-0.1.0-windows.zip")
            os.makedirs(os.path.dirname(path), exist_ok=True)
            with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED) as z:
                z.write(program, "WarboundWaters.exe")
                z.writestr("WarboundWaters/Content/Paks/WarboundWaters.pak", "a stand-in")
        sums = os.path.join(self.files, "warbound-waters-SHA256SUMS.txt")
        with open(sums, "w", newline="\n") as f:
            f.write("%s  WarboundWaters-0.1.0-windows.zip\n" % sha256(path))
        return ("warbound-waters-v0.1.0", [("WarboundWaters-0.1.0-windows.zip", path, None), ("SHA256SUMS.txt", sums, None)], "Test")

    def game(self, version, program, digest=False, wrong_sum=False, escape=False):
        """A release with a Windows zip (`program` as unproven.exe) and a Linux zip (a stand-in)."""
        name = "Unproven-%s-windows.zip" % version
        path = os.path.join(self.files, version, name)
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED) as z:
            z.write(program, "unproven.exe")
            z.writestr("data/version.txt", version)
            if escape:
                z.writestr("../evil.txt", "outside")
        real = sha256(path)
        linux_name = "Unproven-%s-linux.zip" % version
        linux = os.path.join(self.files, version, linux_name)
        with zipfile.ZipFile(linux, "w", zipfile.ZIP_DEFLATED) as z:
            z.writestr("unproven.x86_64", "a stand-in for the Linux game " + version)
        sums = os.path.join(self.files, version, "SHA256SUMS.txt")
        with open(sums, "w", newline="\n") as f:
            f.write("%s  %s\n" % ("0" * 64 if wrong_sum else real, name))
            f.write("%s  %s\n" % (sha256(linux), linux_name))
        assets = [(name, path, real if digest else None), (linux_name, linux, None), ("SHA256SUMS.txt", sums, None)]
        self.releases.append(("unproven-v" + version, assets, "## Unproven %s\n- Test release **%s**." % (version, version)))

    def listing(self):
        out = []
        shown = list(self.releases[: self.step])
        if self.step:
            shown.append(self.windows_only)
        if self.launcher_release:
            shown.append(self.launcher_release)
        for tag, assets, body in reversed(shown):
            folder = tag
            items = []
            for name, path, digest in assets:
                item = {"name": name, "size": os.path.getsize(path),
                        "browser_download_url": "http://127.0.0.1:%d/download/%s/%s" % (self.port, folder, name)}
                if digest:
                    item["digest"] = "sha256:" + digest
                items.append(item)
            out.append({"tag_name": tag, "name": tag, "body": body, "draft": False, "prerelease": False,
                        "published_at": "2026-12-28T12:00:00Z", "html_url": "http://127.0.0.1/releases/" + tag,
                        "assets": items})
        return json.dumps(out).encode()

    def file_of(self, folder, name):
        for tag, assets, _ in self.releases + [self.windows_only] + ([self.launcher_release] if self.launcher_release else []):
            if tag == folder:
                for asset_name, path, _ in assets:
                    if asset_name == name:
                        return path
        return None


def serve(fixtures):
    class Handler(http.server.BaseHTTPRequestHandler):
        def log_message(self, *args):
            pass

        def send(self, code, body=b"", headers=()):
            self.send_response(code)
            for k, v in headers:
                self.send_header(k, v)
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            if body:
                self.wfile.write(body)

        def do_GET(self):
            path = self.path.split("?")[0]
            if path.startswith("/control/"):
                fixtures.step = int(path.rsplit("/", 1)[1])
                return self.send(200, b"ok")
            if path == "/repos/%s/releases" % REPO:
                body = fixtures.listing()
                etag = '"%s"' % hashlib.md5(body).hexdigest()
                if self.headers.get("If-None-Match") == etag:
                    return self.send(304, b"", [("ETag", etag)])
                return self.send(200, body, [("ETag", etag), ("Content-Type", "application/json")])
            if path.startswith("/raw/"):
                local = os.path.normpath(os.path.join(ROOT, path[len("/raw/"):]))
                if local.startswith(ROOT) and os.path.isfile(local):
                    with open(local, "rb") as f:
                        return self.send(200, f.read())
                return self.send(404)
            if path.startswith("/download/"):
                _, _, folder, name = path.split("/", 3)
                local = fixtures.file_of(folder, name)
                if local:
                    with open(local, "rb") as f:
                        return self.send(200, f.read(), [("Content-Type", "application/octet-stream")])
            return self.send(404)

    server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Handler)
    fixtures.port = server.server_address[1]
    threading.Thread(target=server.serve_forever, daemon=True).start()
    return server


def self_test(godot, fixtures, work):
    data = os.path.join(work, "data")
    command = [godot, "--headless", "--path", os.path.join(ROOT, "launcher"), "--",
               "--self-test", "--feed=http://127.0.0.1:%d" % fixtures.port, "--data-dir=" + data.replace("\\", "/")]
    if fixtures.real_warbound:
        command.append("--real-warbound-waters")
    result = subprocess.run(command, capture_output=True, text=True, timeout=300, encoding="utf-8", errors="replace")
    lines = [l for l in (result.stdout + result.stderr).splitlines() if "SELF TEST" in l or l.startswith("  - ") or "SCRIPT ERROR" in l]
    print("\n".join(lines))
    escaped = os.path.exists(os.path.join(data, "games", "evil.txt")) or os.path.exists(os.path.join(data, "evil.txt"))
    if escaped:
        print("  - a file from the zip landed outside its folder")
    return any("LAUNCHER SELF TEST PASS" in l for l in lines) and not escaped


def update_test(fixtures, work, old, new):
    """The old exported launcher, shown a newer one, replaces itself with it and starts it."""
    folder = os.path.join(work, "installed")
    shutil.rmtree(folder, ignore_errors=True)
    os.makedirs(folder)
    program = os.path.join(folder, "ProvingGrounds.exe")
    shutil.copy(old, program)
    zipped = os.path.join(fixtures.files, "launcher", "ProvingGrounds-9.9.9-windows.zip")
    os.makedirs(os.path.dirname(zipped), exist_ok=True)
    with zipfile.ZipFile(zipped, "w", zipfile.ZIP_DEFLATED) as z:
        z.write(new, "ProvingGrounds.exe")
    sums = os.path.join(fixtures.files, "launcher", "SHA256SUMS.txt")
    with open(sums, "w", newline="\n") as f:
        f.write("%s  %s\n" % (sha256(zipped), os.path.basename(zipped)))
    fixtures.launcher_release = ("launcher-v9.9.9", [(os.path.basename(zipped), zipped, None), ("SHA256SUMS.txt", sums, None)], "Test")
    data = os.path.join(work, "data-update").replace("\\", "/")
    subprocess.Popen([program, "--headless", "--", "--update-launcher", "--feed=http://127.0.0.1:%d" % fixtures.port,
                      "--data-dir=" + data, "--quit-after=20"])
    want = sha256(new)
    for _ in range(90):
        time.sleep(1)
        if os.path.exists(program) and sha256(program) == want and not os.path.exists(program + ".old"):
            print("LAUNCHER UPDATE TEST PASS (it replaced itself, and the new one tidied up after it)")
            return True
    print("LAUNCHER UPDATE TEST FAIL: replaced %s, old copy left %s" % (sha256(program) == want, os.path.exists(program + ".old")))
    return False


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--godot", default=os.environ.get("GODOT", DEFAULT_GODOT))
    parser.add_argument("--old", help="an exported launcher")
    parser.add_argument("--exported", help="an exported launcher with a higher version than --old")
    parser.add_argument("--warbound-waters", help="Warbound Waters' real zip, to install and start in place of a stand-in")
    parser.add_argument("--work", help="a folder for the test files (else a new temporary one)")
    args = parser.parse_args()
    work = args.work or tempfile.mkdtemp(prefix="pg-test-")
    os.makedirs(work, exist_ok=True)
    program = os.path.join(os.environ.get("SystemRoot", r"C:\Windows"), "System32", "hostname.exe")
    fixtures = Fixtures(work, program, args.warbound_waters)
    server = serve(fixtures)
    ok = self_test(args.godot, fixtures, work)
    if args.old and args.exported:
        ok = update_test(fixtures, work, args.old, args.exported) and ok
    server.shutdown()
    sys.exit(0 if ok else 1)


if __name__ == "__main__":
    main()
