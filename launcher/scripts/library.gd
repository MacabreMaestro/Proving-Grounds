class_name Library extends Node
## The games installed here, and putting new versions of them in place.
##
## Each version of a game is unpacked into a folder of its own, games/<id>/<version>/, and only then
## made the current one, so the version being played is never written over and a broken download
## never replaces a working game. The last two versions are kept (the one before is there to go
## back to); older ones are deleted. Every download is checked against its SHA-256 before it is
## unpacked, and a zip with a file that would land outside its folder is refused.
##
## A game can also be downloaded for another system, to copy to a computer that runs it. That
## download is checked the same way but kept as its zip, in games/<id>/<system>/<version>/: a zip
## keeps which files are programs, which unpacking it on Windows would lose.

signal changed                      ## what is installed, being installed or running changed
signal installed(id: String, system: String)   ## a version of a game was just put in place

const KEEP := 2                     # versions of a game kept
const STALLED := 60.0               # seconds without a byte before a download is given up

## What is installed, and the settings. games: {<id>: {<system>: {current, versions}}}; see _ready().
var state := {}
## The download under way, or {}: {id, system, version, phase ("download", "verify", "unpack"), done, total}.
var job := {}
## Why the last try at installing a game failed, by key(id, system).
var errors := {}

var _http: HTTPRequest
var _thread: Thread
var _running := {}                  # id -> pid of the game started from here
var _last_bytes := 0
var _last_progress := 0.0
var _told := 0.0

signal _unpacked(problem: String)


func _ready() -> void:
	state = upgraded(Paths.read_json(_state_path(), {}))
	_http = HTTPRequest.new()
	_http.use_threads = true
	_http.download_chunk_size = 256 * 1024
	add_child(_http)


func _process(_delta: float) -> void:
	if job.get("phase", "") != "download":
		return
	var now := Time.get_ticks_msec() / 1000.0
	var bytes := _http.get_downloaded_bytes()
	if bytes != _last_bytes:
		_last_bytes = bytes
		_last_progress = now
	elif now - _last_progress > STALLED:   # cancel_request() says nothing: finish the wait here
		_http.cancel_request()
		_http.request_completed.emit(HTTPRequest.RESULT_TIMEOUT, 0, PackedStringArray(), PackedByteArray())
		return
	job.done = bytes
	if _http.get_body_size() > 0:
		job.total = _http.get_body_size()
	if now - _told > 0.25:
		_told = now
		changed.emit()


func setting(key: String, otherwise: Variant) -> Variant:
	return state.settings.get(key, otherwise)


func set_setting(key: String, value: Variant) -> void:
	state.settings[key] = value
	_save()


## What was saved, in today's form. Launcher 1.0.0 kept {current, versions} of each game, for this
## computer's system only.
static func upgraded(saved: Variant) -> Dictionary:
	var fresh: Dictionary = saved if saved is Dictionary else {}
	if not fresh.get("games") is Dictionary:
		fresh.games = {}
	if not fresh.get("settings") is Dictionary:
		fresh.settings = {}
	for id: String in fresh.games.keys():
		var record: Variant = fresh.games[id]
		if not record is Dictionary:
			fresh.games.erase(id)
		elif (record as Dictionary).has("current"):
			fresh.games[id] = {Paths.platform(): record}
	return fresh


## The version of a game installed for `system` (this computer's by default), or "".
func current(id: String, system := Paths.platform()) -> String:
	return str(_record(id, system).get("current", ""))


## Where a version of a game for `system` is. This computer's versions are unpacked there; the
## others are their zip.
func folder(id: String, version: String, system := Paths.platform()) -> String:
	var base := Paths.data_dir().path_join("games").path_join(id)
	if system != Paths.platform():
		base = base.path_join(system)
	return base.path_join(version)


## The key of errors for a game on a system.
static func key(id: String, system := Paths.platform()) -> String:
	return id if system == Paths.platform() else "%s/%s" % [id, system]


## The program that starts a version of a game, or "" if it isn't there.
func executable(game: Dictionary, version: String) -> String:
	if version == "":
		return ""
	var base := folder(str(game.id), version)
	if Paths.platform() == "macos":
		for dir in DirAccess.get_directories_at(base):
			if dir.ends_with(".app"):
				var inside := base.path_join(dir).path_join("Contents/MacOS")
				var files := DirAccess.get_files_at(inside)
				if not files.is_empty():
					return inside.path_join(files[0])
		return ""
	var name := str((game.get("run", {}) as Dictionary).get(Paths.platform(), ""))
	if name != "" and FileAccess.file_exists(base.path_join(name)):
		return base.path_join(name)
	for file in DirAccess.get_files_at(base):   # no name given: the only program there
		if file.ends_with(".exe" if Paths.platform() == "windows" else ".x86_64"):
			return base.path_join(file)
	return ""


func is_running(id: String) -> bool:
	if _running.has(id) and not OS.is_process_running(int(_running[id])):
		_running.erase(id)
	return _running.has(id)


func any_running() -> bool:
	for id: String in _running.keys():
		if is_running(id):
			return true
	return false


## Starts the current version of a game: its process id, or -1.
func play(game: Dictionary) -> int:
	var program := executable(game, current(str(game.id)))
	if program == "" or is_running(str(game.id)):
		return -1
	var pid := OS.create_process(program, [])
	if pid > 0:
		_running[str(game.id)] = pid
		changed.emit()
	return pid


## Downloads and checks a release of a game for `system`, puts it in place (unpacked, if it is for
## this computer), then makes it the current version.
func install(game: Dictionary, release: Dictionary, system := Paths.platform()) -> void:
	var id := str(game.id)
	if not job.is_empty():
		return
	errors.erase(key(id, system))
	var into := folder(id, str(release.version), system)
	var problem := await _fetch(id, release, into, system)
	if problem == "":
		var games: Dictionary = state.games.get(id, {})
		var record: Dictionary = games.get(system, {"versions": []})
		var versions: Array = record.get("versions", [])
		if not str(release.version) in versions:
			versions.append(str(release.version))
		record.versions = versions
		record.current = str(release.version)
		games[system] = record
		state.games[id] = games
		_prune(id, system)
		_save()
	else:
		errors[key(id, system)] = problem
	job = {}
	changed.emit()
	if problem == "":
		installed.emit(id, system)


## Deletes every version of a game, for every system. Its saves are the game's own, elsewhere: they stay.
func uninstall(id: String) -> bool:
	if is_running(id) or job.get("id", "") == id:
		return false
	var gone := Paths.remove_tree(Paths.data_dir().path_join("games").path_join(id))
	state.games.erase(id)
	for one: String in errors.keys():
		if one == id or one.begins_with(id + "/"):
			errors.erase(one)
	_save()
	changed.emit()
	return gone


## Downloads a new launcher and puts it where this one is; the caller then starts it and quits.
## Returns why it couldn't, or "".
func replace_launcher(release: Dictionary) -> String:
	if not job.is_empty():
		return "Wait for the download under way to finish."
	if not OS.has_feature("template") or Paths.platform() == "macos":
		return "This launcher can't update itself here. Download the new one from GitHub."
	var into := Paths.data_dir().path_join("launcher").path_join(str(release.version))
	var problem := await _fetch(Feed.LAUNCHER, release, into, Paths.platform())
	job = {}
	changed.emit()
	if problem != "":
		return problem
	var fresh := ""
	for file in DirAccess.get_files_at(into):
		if file.ends_with(".exe" if Paths.platform() == "windows" else ".x86_64"):
			fresh = into.path_join(file)
	if fresh == "":
		return "The new launcher wasn't in its download."
	var program := OS.get_executable_path()
	var old := program + ".old"
	if FileAccess.file_exists(old):
		DirAccess.remove_absolute(old)
	# A running program can be renamed (not deleted): this one moves aside for the new one.
	if DirAccess.rename_absolute(program, old) != OK:
		return "The launcher can't replace itself in %s. Download the new one from GitHub." % program.get_base_dir()
	if DirAccess.copy_absolute(fresh, program) != OK:
		DirAccess.rename_absolute(old, program)
		return "The new launcher couldn't be copied into place."
	if Paths.platform() == "linux":
		OS.execute("chmod", ["+x", program])
	Paths.remove_tree(Paths.data_dir().path_join("launcher"))
	return ""


## Deletes what an update of the launcher left behind (the old program, once it has quit).
static func tidy_after_update() -> void:
	if OS.has_feature("template"):
		var old := OS.get_executable_path() + ".old"
		if FileAccess.file_exists(old):
			DirAccess.remove_absolute(old)


## Downloads `release` for `system` and checks it, then unpacks it into `into` (for this computer)
## or puts its zip there (for another system): why it failed, or "".
func _fetch(id: String, release: Dictionary, into: String, system: String) -> String:
	var asset: Dictionary = (release.get("files", {}) as Dictionary).get(system, {})
	if asset.is_empty():
		return "This version has no download for %s." % Paths.system_name(system)
	job = {"id": id, "system": system, "version": str(release.version), "phase": "download", "done": 0,
		"total": int(asset.get("size", 0))}
	changed.emit()
	var sha := str(asset.get("sha256", ""))
	if sha == "" and str(release.get("sums_url", "")) != "":
		sha = await _sum_of(str(release.sums_url), str(asset.name))
	if sha.length() != 64:
		return "This version has no checksum, so its download can't be checked. It wasn't installed."
	var downloads := Paths.data_dir().path_join("downloads")
	DirAccess.make_dir_recursive_absolute(downloads)
	var part := downloads.path_join(str(asset.name) + ".part")
	_http.download_file = part
	_last_bytes = 0
	_last_progress = Time.get_ticks_msec() / 1000.0
	var problem := ""
	if _http.request(str(asset.url), PackedStringArray(Feed.HEADERS)) != OK:
		problem = "The download couldn't be started."
	else:
		var result: Array = await _http.request_completed
		if int(result[0]) == HTTPRequest.RESULT_TIMEOUT:
			problem = "The download stalled. It is tried again at the next check."
		elif int(result[0]) != HTTPRequest.RESULT_SUCCESS:
			problem = Feed.why(int(result[0])) + " The download is tried again at the next check."
		elif int(result[1]) != 200:
			problem = "The download failed (GitHub answered %d). It is tried again at the next check." % int(result[1])
	_http.download_file = ""
	if problem == "":
		job.phase = "verify"
		changed.emit()
		_thread = Thread.new()
		_thread.start(_unpack.bind(part, sha, into, system == Paths.platform()))
		problem = await _unpacked
		_thread.wait_to_finish()
		_thread = null
	DirAccess.remove_absolute(part)
	return problem


## The SHA-256 of `name` from a release's SHA256SUMS.txt, or "".
func _sum_of(url: String, name: String) -> String:
	var request := HTTPRequest.new()
	request.timeout = 20.0
	add_child(request)
	var sha := ""
	if request.request(url, PackedStringArray(Feed.HEADERS)) == OK:
		var result: Array = await request.request_completed
		if int(result[0]) == HTTPRequest.RESULT_SUCCESS and int(result[1]) == 200:
			for line in (result[3] as PackedByteArray).get_string_from_utf8().split("\n"):
				var parts := line.strip_edges().split(" ", false)
				if parts.size() == 2 and parts[1].trim_prefix("*") == name:
					sha = parts[0].to_lower()
	request.queue_free()
	return sha


## On a thread of its own: checks the download, then unpacks it beside `into` (or only moves it
## there, if `unpack` is off) and renames that into place. Says what happened with _unpacked.
func _unpack(zip_path: String, sha: String, into: String, unpack: bool) -> void:
	var problem := ""
	if FileAccess.get_sha256(zip_path) != sha:
		problem = "The download was damaged (its checksum doesn't match). It is tried again at the next check."
	elif unpack:
		_set_phase.call_deferred("unpack")
		problem = _unzip(zip_path, into)
	else:
		problem = _keep_zip(zip_path, into)
	_unpacked.emit.call_deferred(problem)


## Puts a checked download, as it is, into a folder `into` of its own.
static func _keep_zip(zip_path: String, into: String) -> String:
	var fresh := into + ".partial"
	Paths.remove_tree(fresh)
	DirAccess.make_dir_recursive_absolute(fresh)
	if DirAccess.rename_absolute(zip_path, fresh.path_join(zip_path.get_file().trim_suffix(".part"))) != OK:
		Paths.remove_tree(fresh)
		return "The download couldn't be put in place."
	Paths.remove_tree(into)
	if DirAccess.rename_absolute(fresh, into) != OK:
		Paths.remove_tree(fresh)
		return "The download couldn't be put in place."
	return ""


func _set_phase(phase: String) -> void:
	if not job.is_empty():
		job.phase = phase
		changed.emit()


func _unzip(zip_path: String, into: String) -> String:
	var fresh := into + ".partial"
	Paths.remove_tree(fresh)
	DirAccess.make_dir_recursive_absolute(fresh)
	var zip := ZIPReader.new()
	if zip.open(zip_path) != OK:
		return "The download isn't a zip that can be opened."
	var problem := ""
	var names := zip.get_files()
	for name in names:
		if not Paths.safe_entry(name):
			problem = "The download holds a file that would go outside its folder. It was refused."
			break
	for name in names:
		if problem != "":
			break
		var path := fresh.path_join(name)
		if name.ends_with("/"):
			DirAccess.make_dir_recursive_absolute(path)
			continue
		DirAccess.make_dir_recursive_absolute(path.get_base_dir())
		var file := FileAccess.open(path, FileAccess.WRITE)
		if file == null:
			problem = "The game couldn't be unpacked. Is the disk full?"
			break
		file.store_buffer(zip.read_file(name))
		file.close()
	zip.close()
	if problem != "":
		Paths.remove_tree(fresh)
		return problem
	if Paths.platform() != "windows":   # zips don't keep which files are programs
		_mark_programs(fresh)
	Paths.remove_tree(into)
	if DirAccess.rename_absolute(fresh, into) != OK:
		Paths.remove_tree(fresh)
		return "The game couldn't be put in place."
	return ""


## Lets the programs of an unpacked game run (Linux and macOS).
static func _mark_programs(base: String) -> void:
	for file in DirAccess.get_files_at(base):
		if file.ends_with(".x86_64") or file.ends_with(".arm64") or file.ends_with(".sh"):
			OS.execute("chmod", ["+x", base.path_join(file)])
	for dir in DirAccess.get_directories_at(base):
		if dir.ends_with(".app"):
			OS.execute("chmod", ["-R", "+x", base.path_join(dir).path_join("Contents/MacOS")])


## Deletes all but the newest KEEP versions of a game for a system, except one that is running.
func _prune(id: String, system: String) -> void:
	var record := _record(id, system)
	var versions: Array = record.versions
	versions.sort_custom(func(a: String, b: String) -> bool: return Paths.newer(b, a))
	while versions.size() > KEEP:
		var oldest: String = versions[0]
		if system == Paths.platform() and is_running(id) and oldest != record.current:
			break   # it may be the one playing: deleted next time
		Paths.remove_tree(folder(id, oldest, system))
		versions.remove_at(0)
	record.versions = versions


## What is installed of a game for a system: {current, versions}, or {}.
func _record(id: String, system: String) -> Dictionary:
	var games: Variant = state.games.get(id, {})
	return (games as Dictionary).get(system, {}) if games is Dictionary else {}


func _save() -> void:
	Paths.write_json(_state_path(), state)


static func _state_path() -> String:
	return Paths.data_dir().path_join("state.json")
