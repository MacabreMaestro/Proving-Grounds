# Proving Grounds

The official launcher for the games of Proving Grounds. It keeps every game up to date by itself and
starts it with one button.

## Download

| System | Download |
|---|---|
| Windows 10 and 11 | [ProvingGrounds-windows.zip](https://github.com/MacabreMaestro/Proving-Grounds/releases/latest/download/ProvingGrounds-windows.zip) |
| Linux (x86-64) | [ProvingGrounds-linux.zip](https://github.com/MacabreMaestro/Proving-Grounds/releases/latest/download/ProvingGrounds-linux.zip) |
| macOS 11 or newer | [ProvingGrounds-macos.zip](https://github.com/MacabreMaestro/Proving-Grounds/releases/latest/download/ProvingGrounds-macos.zip) |

Unzip it anywhere you like and start **ProvingGrounds**. Choose a game on the left and press
**Play**. If the game isn't installed yet, Play downloads it first and then starts it.

The first time you start it:

- **Windows** may say "Windows protected your PC", because the launcher isn't signed yet. Choose
  **More info**, then **Run anyway**.
- **macOS** may say it can't check the app. Open **System Settings → Privacy & Security** and choose
  **Open Anyway** (or right-click the app and choose **Open**).
- **Linux**: if it doesn't start, make it runnable with `chmod +x ProvingGrounds.x86_64`.

| Game | Systems |
|---|---|
| Unproven | Windows, Linux, macOS |
| Warbound Waters | Windows |

## What it does

- **Checks for new versions** when it starts, then every 30 minutes, and when you press
  **Check for Updates** (under the Play button, or in Settings, which also says what it found for
  each game and for the launcher). "Last checked" under the Play button says when it last checked.
- **Downloads updates while it is open**, in the background; you can keep playing the version you
  have until the new one is ready. Settings → **Download Updates Automatically** turns this off.
- **Checks every download** against its SHA-256 checksum before installing it. A damaged download
  is deleted and tried again at the next check.
- **Keeps the version before the newest one.** A new version goes into a folder of its own, so the
  game being played is never written over.
- **Gets a game for another computer.** The menu under Play, **Version for**, picks the system:
  this computer's (the default), Windows, Linux or macOS. For another system, the button becomes
  **Download**: the launcher downloads that system's zip and checks it, and **Show Files** then opens
  its folder, to copy it to the computer that will run it. The choice is remembered, and while it
  is chosen that version is kept up to date too.
- **Updates itself** (Windows and Linux): when a new launcher is published, a bar at the top offers
  **Update Launcher**. On macOS it opens the download page instead.

The games and the launcher's records are kept in:

| System | Folder |
|---|---|
| Windows | `%LOCALAPPDATA%\Proving Grounds` |
| Linux | `~/.local/share/proving-grounds` |
| macOS | `~/Library/Application Support/Proving Grounds` |

Each game keeps its own saves and settings elsewhere, so updating or uninstalling a game keeps
them.

## For developers

### How releases work

The launcher reads two things from this repository:

1. **`launcher/catalog.json`**: the games it shows. For each game, its name, tagline, pictures,
   release tag prefix and the program to start. A game that isn't for every system names its own
   in `platforms` (`["windows"]`); the launcher then offers only those. A new game is a new entry here; launchers that are
   already installed pick it up at their next check.
2. **The releases**:
   - A game's releases are tagged with its prefix and version (`unproven-v0.2.17`). Each holds a
     zip for each system the game is for (`Unproven-0.2.17-windows.zip`) and `SHA256SUMS.txt`.
   - The launcher's own releases are tagged `launcher-v1.0.0`. They are the only ones marked
     "Latest", so the download links above always give the newest launcher.

It asks GitHub for the releases once each check. It sends the ETag of the last answer, so a check
that finds nothing new doesn't count against GitHub's limit for anonymous use.

### Publishing

```
python tools/publish.py GAME VERSION --folder windows=PATH --folder linux=PATH --zip macos=ZIP --notes-file notes.md
```

Every release must have all three systems, or all of the game's `platforms` in the catalog:
`publish.py` refuses one without. It zips the builds (marking programs runnable for Linux and macOS) and writes `SHA256SUMS.txt`.
It then creates the release with the GitHub CLI (`gh`, signed in). `--dry-run` makes the files in
`build/publish/` without publishing them.

- **Unproven**: in the Unproven repository, commit and push, then run
  `tools/release.ps1 -NotesFile notes.md`. It exports Windows on this computer, has GitHub Actions
  build Linux and macOS from the same commit (about 30 minutes), and calls `publish.py`.
- **Warbound Waters**: in the Warbound Waters project, run `Tools/release.ps1 -NotesFile notes.md`. It packages the
  game for Windows on this computer and calls `publish.py`.
- **The launcher**:
  1. Raise `config/version` in `launcher/project.godot`.
  2. Export the three presets with Godot 4.8. The export templates must be installed.
  3. Publish:

     ```
     python tools/publish.py launcher 1.1.1 --file windows=build/windows/ProvingGrounds.exe --file linux=build/linux/ProvingGrounds.x86_64 --zip macos=build/macos/ProvingGrounds.zip --notes "..."
     ```

### Testing

```
python tools/test_launcher.py
```

This runs the launcher's self test against a stand-in for GitHub on this computer: installing,
updating, downloading the version for another system, refusing damaged or unsafe downloads, being
offline, uninstalling, and a game for Windows only. Add `--warbound-waters ZIP` to install and start that game's
real zip in place of a stand-in. Add
`--old OLD.exe --exported NEW.exe` (two exported launchers, the new one with a higher version) to
also test that the launcher replaces itself.

### The launcher

It is a Godot 4.8 project in `launcher/`, written in GDScript with no extensions. The scripts:

- `feed.gd`: the catalog and the releases;
- `library.gd`: installing, launching and updating itself;
- `main.gd`: the window.
