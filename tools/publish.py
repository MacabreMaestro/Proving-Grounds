"""Publishes a release of a game, or of the launcher, on the Proving Grounds repository.

    python tools/publish.py GAME VERSION [--folder PLATFORM=DIR]... [--file PLATFORM=FILE]...
                            [--zip PLATFORM=ZIP]... [--notes TEXT | --notes-file FILE] [--replace] [--dry-run]

GAME is an id from launcher/catalog.json ("unproven"), or "launcher". PLATFORM is windows, linux or
macos. A release has all three, unless the game's "platforms" in the catalog names fewer (Warbound Waters is
for Windows only). What is given for each platform becomes one zip:
  --folder  a whole exported game folder (its files at the top of the zip);
  --file    a single program (the launcher);
  --zip     a zip that is already right (Godot's macOS export), taken as it is.
Programs (.exe, .x86_64, .sh, and what is in an .app's Contents/MacOS) are marked runnable in the
zip, so Linux and macOS players who unzip it by hand can start them.

The release is tagged "<tag prefix><version>" ("unproven-v0.2.16", "launcher-v1.0.0") and holds the
zips and SHA256SUMS.txt, which the launcher checks every download against. Game releases are never
marked "Latest" on GitHub: that is kept for the launcher, so the download link in the README always
gives the newest launcher. The launcher's zips have no version in their names for the same reason
("ProvingGrounds-windows.zip").

Needs the GitHub CLI (gh), signed in with the right to make releases on the repository.
--dry-run makes the files in build/publish/<tag>/ and stops there.
"""
import argparse
import hashlib
import json
import os
import shutil
import subprocess
import sys
import zipfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
REPO = "MacabreMaestro/Proving-Grounds"
PLATFORMS = ("windows", "linux", "macos")


def fail(text):
    print("publish: " + text, file=sys.stderr)
    sys.exit(1)


def runnable(name):
    return name.endswith((".exe", ".x86_64", ".arm64", ".sh")) or "/Contents/MacOS/" in name


def add(z, path, name):
    info = zipfile.ZipInfo.from_file(path, name)
    info.compress_type = zipfile.ZIP_DEFLATED
    info.external_attr = ((0o755 if runnable(name) else 0o644) | 0o100000) << 16
    with open(path, "rb") as f:
        z.writestr(info, f.read(), compress_type=zipfile.ZIP_DEFLATED, compresslevel=6)


def zip_folder(folder, out):
    count = 0
    with zipfile.ZipFile(out, "w") as z:
        for base, dirs, files in os.walk(folder):
            dirs.sort()
            for file in sorted(files):
                path = os.path.join(base, file)
                add(z, path, os.path.relpath(path, folder).replace("\\", "/"))
                count += 1
    if count == 0:
        fail("%s is empty" % folder)


def sha256(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def pairs(values, what):
    out = {}
    for value in values or []:
        platform, _, path = value.partition("=")
        if platform not in PLATFORMS or not path:
            fail("--%s wants PLATFORM=PATH with PLATFORM one of %s, not %r" % (what, ", ".join(PLATFORMS), value))
        if not os.path.exists(path):
            fail("%s doesn't exist" % path)
        out[platform] = path
    return out


def gh(*args, check=True):
    result = subprocess.run(["gh", *args], capture_output=True, text=True)
    if check and result.returncode != 0:
        fail("gh %s failed:\n%s" % (" ".join(args[:3]), result.stderr.strip()))
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("game")
    parser.add_argument("version")
    parser.add_argument("--folder", action="append")
    parser.add_argument("--file", action="append")
    parser.add_argument("--zip", action="append")
    parser.add_argument("--notes", default="")
    parser.add_argument("--notes-file")
    parser.add_argument("--replace", action="store_true", help="add the files to a release that already exists")
    parser.add_argument("--dry-run", action="store_true")
    args = parser.parse_args()

    if not all(part.isdigit() for part in args.version.split(".")):
        fail("the version must be numbers and dots, like 0.2.16")
    with open(os.path.join(ROOT, "launcher", "catalog.json"), encoding="utf-8") as f:
        catalog = json.load(f)
    if args.game == "launcher":
        prefix, title, stem = "launcher-v", "Proving Grounds Launcher", "ProvingGrounds"
        wanted = list(PLATFORMS)
    else:
        game = next((g for g in catalog["games"] if g["id"] == args.game), None)
        if game is None:
            fail("%s isn't in launcher/catalog.json" % args.game)
        prefix, title, stem = game["tag"], game["name"], game["name"].replace(" ", "")
        wanted = game.get("platforms", list(PLATFORMS))
    tag = prefix + args.version
    folders, files, zips = pairs(args.folder, "folder"), pairs(args.file, "file"), pairs(args.zip, "zip")
    given = list(folders) + list(files) + list(zips)
    if not given:
        fail("nothing to publish: give --folder, --file or --zip")
    if len(given) != len(set(given)):
        fail("a platform was given twice")
    missing = [platform for platform in wanted if platform not in given]
    if missing:   # a release that lacks a system would leave its players behind
        fail("this release has no %s version: give all of %s" % (" or ".join(missing), ", ".join(wanted)))
    extra = [platform for platform in given if platform not in wanted]
    if extra:
        fail("%s isn't made for %s: see its platforms in launcher/catalog.json" % (title, " or ".join(extra)))

    out = os.path.join(ROOT, "build", "publish", tag)
    shutil.rmtree(out, ignore_errors=True)
    os.makedirs(out)
    made = []
    for platform in PLATFORMS:
        name = "%s-%s.zip" % (stem, platform) if args.game == "launcher" else "%s-%s-%s.zip" % (stem, args.version, platform)
        path = os.path.join(out, name)
        if platform in folders:
            zip_folder(folders[platform], path)
        elif platform in files:
            with zipfile.ZipFile(path, "w") as z:
                add(z, files[platform], os.path.basename(files[platform]))
        elif platform in zips:
            if not zipfile.is_zipfile(zips[platform]):
                fail("%s isn't a zip" % zips[platform])
            shutil.copy(zips[platform], path)
        else:
            continue
        made.append(path)
        print("  %s  %.1f MB" % (name, os.path.getsize(path) / 1e6))
    sums = os.path.join(out, "SHA256SUMS.txt")
    with open(sums, "w", newline="\n") as f:
        for path in made:
            f.write("%s  %s\n" % (sha256(path), os.path.basename(path)))
    notes = args.notes
    if args.notes_file:
        with open(args.notes_file, encoding="utf-8") as f:
            notes = f.read()
    notes_path = os.path.join(out, "notes.md")
    with open(notes_path, "w", encoding="utf-8", newline="\n") as f:
        f.write(notes.strip() + "\n")
    if args.dry_run:
        print("Made %s (not published: --dry-run)" % out)
        return

    exists = gh("release", "view", tag, "--repo", REPO, check=False).returncode == 0
    if exists and not args.replace:
        fail("%s is already published. Give a new version, or --replace to replace its files." % tag)
    if exists:
        gh("release", "upload", tag, *made, sums, "--repo", REPO, "--clobber")
        gh("release", "edit", tag, "--repo", REPO, "--notes-file", notes_path)
    else:
        gh("release", "create", tag, *made, sums, "--repo", REPO, "--title", "%s %s" % (title, args.version),
           "--notes-file", notes_path, "--target", "main", "--latest=%s" % ("true" if args.game == "launcher" else "false"))
    print("Published https://github.com/%s/releases/tag/%s" % (REPO, tag))


if __name__ == "__main__":
    main()
