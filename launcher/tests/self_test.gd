extends Node
## The launcher's self test: run by tools/test_launcher.py against a stand-in for GitHub (--feed=),
## in a folder of its own (--data-dir=). Prints "LAUNCHER SELF TEST PASS" or "FAIL" and what failed.

var main: Control
var _failed: Array[String] = []


func _ready() -> void:
	await _run()
	print("LAUNCHER SELF TEST %s" % ("PASS" if _failed.is_empty() else "FAIL"))
	for one in _failed:
		print("  - " + one)
	get_tree().quit(0 if _failed.is_empty() else 1)


func _check(ok: bool, what: String) -> void:
	if not ok:
		_failed.append(what)


func _run() -> void:
	var feed: Feed = main.feed
	var library: Library = main.library
	library.set_setting("minimize", false)
	_helpers()
	await _settled()
	_check(feed.error == "" and feed.last_checked > 0.0, "the first check reached the test server (%s)" % feed.error)
	_check(feed.games().size() == 2 and str(main.chosen.get("id", "")) == "unproven", "the catalog has both games, and Unproven is chosen")
	_check(main._play.disabled, "nothing published: Play can't be pressed")

	await _publish(1)
	_check(str(feed.releases.get("unproven", {}).get("version", "")) == "0.2.16", "0.2.16 is the newest release")
	_check(not main._play.disabled and main._play.text == "Play", "not installed: Play can be pressed")
	_check("Not installed" in main._status.text, "it says it isn't installed (%s)" % main._status.text)
	main._on_play()
	_check(main._play.disabled, "Play can't be pressed while downloading")
	await library.installed
	await get_tree().process_frame
	_check(library.current("unproven") == "0.2.16", "Play installed 0.2.16")
	_check(library.executable(main.chosen, "0.2.16") != "", "its program is there")
	_check(library._running.has("unproven"), "and Play started it once installed")
	await _until(func() -> bool: return not library.is_running("unproven"), "the game it started ended", 10.0)
	main._refresh()
	_check(main._status.text == "You're up to date", "up to date (%s)" % main._status.text)
	_check("Last checked" in main._checked.text and "Version 0.2.16" in main._checked.text, "when it last checked (%s)" % main._checked.text)
	main._open_settings()
	_check(main._check_result.text.begins_with("Everything is up to date"), "Settings: up to date (%s)" % main._check_result.text)
	var tried := feed.last_tried
	await _frames(65)
	main.check_for_updates()
	_check(main._check_updates.disabled and main._check_result.text == "Checking…", "Check for Updates checks at once (%s)" % main._check_result.text)
	await _settled()
	_check(feed.last_tried > tried and not main._check_updates.disabled and main._check_result.text.begins_with("Everything is up to date"),
		"and says what it found (%s)" % main._check_result.text)
	main._settings.hide()

	# The version for another system (Linux): downloaded and kept as its zip.
	_check(main._system_menu.get_item_text(0) == "Windows (This Computer)", "the system menu names this computer's (%s)" % main._system_menu.get_item_text(0))
	_check(main._system_menu.selected == 0, "this computer's system is chosen at first")
	main._system_menu.select(1)
	main._system_menu.item_selected.emit(1)
	_check(main._play.text == "Download" and not main._play.disabled, "for Linux the button downloads (%s)" % main._play.text)
	_check("Download gets the Linux version" in main._status.text, "and says so (%s)" % main._status.text)
	_check(Paths.read_json(Paths.data_dir().path_join("state.json"), {}).get("settings", {}).get("system", "") == "linux", "the choice is saved")
	main._on_play()
	await library.installed
	await get_tree().process_frame
	var linux := library.folder("unproven", "0.2.16", "linux")
	_check(library.current("unproven", "linux") == "0.2.16" and library.current("unproven") == "0.2.16", "the Linux version is there beside this computer's")
	_check(Array(DirAccess.get_files_at(linux)) == ["Unproven-0.2.16-linux.zip"], "kept as its zip (%s)" % [DirAccess.get_files_at(linux)])
	_check(main._play.text == "Show Files" and "is downloaded" in main._status.text, "then the button shows it (%s; %s)" % [main._play.text, main._status.text])

	await _publish(2)   # 0.2.17 (its checksum from GitHub's digest): downloaded by itself, for both systems
	await _until(func() -> bool: return library.current("unproven") == "0.2.17" and library.current("unproven", "linux") == "0.2.17" and library.job.is_empty(), "0.2.17 installed by itself, for Windows and Linux")
	_check(DirAccess.dir_exists_absolute(library.folder("unproven", "0.2.16")), "the version before is kept")
	main._system_menu.select(0)
	main._system_menu.item_selected.emit(0)
	_check(main._play.text == "Play", "back to this computer's system: Play (%s)" % main._play.text)

	await _publish(3)   # 0.2.18 (its checksum from SHA256SUMS.txt)
	await _until(func() -> bool: return library.current("unproven") == "0.2.18" and library.job.is_empty(), "0.2.18 installed by itself")
	_check(not DirAccess.dir_exists_absolute(library.folder("unproven", "0.2.16")), "only two versions are kept")
	_check(library._record("unproven", "windows").versions == ["0.2.17", "0.2.18"], "and remembered (%s)" % [library._record("unproven", "windows").versions])
	_check(library.current("unproven", "linux") == "0.2.17", "the Linux version is only kept up to date while it is chosen")

	await _publish(4)   # 0.2.19: its download doesn't match its checksum
	await _until(func() -> bool: return library.errors.has("unproven") and library.job.is_empty(), "a damaged download is refused")
	_check("damaged" in str(library.errors.get("unproven", "")), "it says the download was damaged")
	_check(library.current("unproven") == "0.2.18", "the game stays at 0.2.18")
	_check(not DirAccess.dir_exists_absolute(library.folder("unproven", "0.2.19")), "nothing of 0.2.19 is installed")
	_check(not DirAccess.dir_exists_absolute(library.folder("unproven", "0.2.19") + ".partial"), "nothing is left half unpacked")
	_check(DirAccess.get_files_at(Paths.data_dir().path_join("downloads")).is_empty(), "the download is deleted")
	await get_tree().create_timer(1.0).timeout
	_check(library.job.is_empty(), "it isn't tried again before the next check")
	main._refresh()
	_check(not main._play.disabled, "Play still plays 0.2.18")

	await _publish(5)   # 0.2.20: a zip with a file that would land outside its folder
	await _until(func() -> bool: return "outside" in str(library.errors.get("unproven", "")) and library.job.is_empty(), "a zip that escapes its folder is refused")
	_check(library.current("unproven") == "0.2.18", "the game still stays at 0.2.18")

	var before := feed.last_checked
	await _frames(70)
	feed.check()   # nothing new: GitHub answers 304
	await _settled()
	_check(feed.error == "" and feed.last_checked > before, "a check with nothing new still counts")
	_check(library.job.get("version", "") == "0.2.20", "after the next check the failed download is tried again")
	await _until(func() -> bool: return library.job.is_empty(), "and refused again")

	var real := feed.api_base
	feed.api_base = "http://no-such-host.invalid"
	feed.check()
	await _settled()
	_check(feed.error == "No connection to GitHub.", "without a connection it says so (%s)" % feed.error)
	main._refresh()
	_check("Couldn't check" in main._checked.text, "and shows it (%s)" % main._checked.text)
	_check(not main._play.disabled, "and Play still works")
	feed.api_base = real

	_check(library.uninstall("unproven"), "uninstalling works")
	_check(library.current("unproven") == "" and not DirAccess.dir_exists_absolute(Paths.data_dir().path_join("games/unproven")), "and leaves nothing")
	await _windows_only()


## Warbound Waters is made for Windows only.
func _windows_only() -> void:
	var feed: Feed = main.feed
	var library: Library = main.library
	_check(Feed.platforms({}) == Feed.PLATFORMS and Feed.platforms({"platforms": ["windows", "amiga"]}) == ["windows"], "the systems a game is made for")
	library.set_setting("system", "linux")   # as left by someone who gets Unproven for Linux
	main._choose(feed.games()[1])
	main._refresh()
	_check(str(main.chosen.get("id", "")) == "warbound-waters", "Warbound Waters can be chosen")
	_check(main._system_menu.selected == 0 and main._system_menu.is_item_disabled(1) and main._system_menu.is_item_disabled(2), "only Windows is offered for it")
	_check(main._play.text == "Play" and not main._play.disabled and "Not installed" in main._status.text, "and Play installs that (%s)" % main._status.text)
	main._on_play()
	await _until(func() -> bool: return library.current("warbound-waters") == "0.1.0" and library.job.is_empty(), "Warbound Waters installed", 120.0)
	_check(library.executable(main.chosen, "0.1.0").ends_with("/WarboundWaters.exe"), "its program is there")
	_check(library._running.has("warbound-waters"), "and Play started it once installed")
	var pid := int(library._running.get("warbound-waters", 0))
	await get_tree().create_timer(12.0 if "--real-warbound-waters" in OS.get_cmdline_user_args() else 1.0).timeout
	if "--real-warbound-waters" in OS.get_cmdline_user_args():
		_check(library.is_running("warbound-waters"), "the real game keeps running")
		OS.execute("taskkill", ["/PID", str(pid), "/T", "/F"])   # with the program it started
		var inner := library.folder("warbound-waters", "0.1.0").path_join("WarboundWaters/Binaries/Win64/WarboundWaters-Win64-Shipping.exe")
		await _until(func() -> bool: return FileAccess.open(inner, FileAccess.READ_WRITE) != null, "the game let go of its files", 30.0)
	await _until(func() -> bool: return not library.is_running("warbound-waters"), "the game ended", 10.0)
	main._choose(feed.games()[0])
	main._refresh()
	_check(main._system_menu.selected == 1 and not main._system_menu.is_item_disabled(1), "Unproven is still shown for Linux")
	_check(library.uninstall("warbound-waters"), "and Warbound Waters can be uninstalled")


func _helpers() -> void:
	_check(Paths.newer("0.2.10", "0.2.9") and not Paths.newer("0.2.9", "0.2.10") and not Paths.newer("1.0", "1.0.0"), "versions compare as numbers")
	_check(Paths.newer("1.0.1", "1.0.0-beta") and Paths.newer("0.3", "0.2.99"), "versions with fewer parts and suffixes")
	for bad in ["../x", "a/../../x", "/etc/x", "C:/x", "a\\..\\x"]:
		_check(not Paths.safe_entry(bad), "zip entry %s refused" % bad)
	_check(Paths.safe_entry("data/x.pck") and Paths.safe_entry("Unproven.app/Contents/MacOS/Unproven"), "ordinary zip entries allowed")
	_check(Paths.ago(30) == "just now" and Paths.ago(61) == "1 minute ago" and Paths.ago(7300) == "2 hours ago", "times ago")
	var old := Library.upgraded({"games": {"unproven": {"current": "0.2.16", "versions": ["0.2.16"]}}})
	_check(old.games == {"unproven": {Paths.platform(): {"current": "0.2.16", "versions": ["0.2.16"]}}} and old.settings == {}, "what launcher 1.0.0 saved is read (%s)" % [old])
	_check(Library.upgraded(null).games == {} and Library.upgraded({"games": {"x": 3}}).games == {}, "a broken state file is read as empty")
	var text: String = main._bbcode("## New\n- **Ladders** and `code`\n  - inner [x]")
	_check(text == "[b]New[/b]\n•  [b]Ladders[/b] and [color=#f2c98a]code[/color]\n  •  inner [lb]x]", "notes as BBCode (%s)" % text)


## Shows the first `step` test releases, then checks for them.
func _publish(step: int) -> void:
	var request := HTTPRequest.new()
	add_child(request)
	request.request(main.feed.api_base.get_slice("/repos/", 0) + "/control/%d" % step)
	await request.request_completed
	request.queue_free()
	await _frames(65)   # Check Now is not throttled, but the times of checks must differ
	main.feed.check()
	await _settled()


func _settled() -> void:
	while main.feed.checking:
		await main.feed.updated
	await get_tree().process_frame


func _until(test: Callable, what: String, seconds := 30.0) -> void:
	var end := Time.get_ticks_msec() + seconds * 1000.0
	while Time.get_ticks_msec() < end:
		if test.call():
			return
		await get_tree().process_frame
	_failed.append(what)


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame

