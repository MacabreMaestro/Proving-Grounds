class_name Paths
## Where the launcher keeps things, and small helpers for files, versions and sizes.


static var _data := ""


## "windows", "linux" or "macos": how this platform is named in release files.
static func platform() -> String:
	match OS.get_name():
		"Windows":
			return "windows"
		"macOS":
			return "macos"
		_:
			return "linux"


## The systems games are published for, in the order the launcher lists them.
const SYSTEMS := ["windows", "linux", "macos"]


## How a system is named to people: "Windows", "Linux", "macOS".
static func system_name(system: String) -> String:
	return {"windows": "Windows", "linux": "Linux", "macos": "macOS"}.get(system, system)


## The value of a command line option `--name=value`, or "" (after `--`, or before it).
static func arg(name: String) -> String:
	for one in OS.get_cmdline_user_args() + OS.get_cmdline_args():
		if one.begins_with("--" + name + "="):
			return one.trim_prefix("--" + name + "=")
	return ""


static func flag(name: String) -> bool:
	return ("--" + name) in OS.get_cmdline_user_args() or ("--" + name) in OS.get_cmdline_args()


## The launcher's own folder: the games, downloads and what it remembers. `--data-dir=` puts it
## somewhere else (tests). Windows: %LOCALAPPDATA%\Proving Grounds; Linux: ~/.local/share/proving-grounds;
## macOS: ~/Library/Application Support/Proving Grounds.
static func data_dir() -> String:
	if _data != "":
		return _data
	_data = arg("data-dir")
	if _data == "":
		var home := OS.get_environment("HOME")
		match platform():
			"windows":
				var local := OS.get_environment("LOCALAPPDATA")
				_data = local.path_join("Proving Grounds") if local != "" else OS.get_user_data_dir()
			"macos":
				_data = home.path_join("Library/Application Support/Proving Grounds")
			_:
				var xdg := OS.get_environment("XDG_DATA_HOME")
				_data = (xdg if xdg != "" else home.path_join(".local/share")).path_join("proving-grounds")
	_data = _data.replace("\\", "/")
	DirAccess.make_dir_recursive_absolute(_data)
	return _data


## Whether version `a` ("0.2.17") is newer than `b`. Parts are compared as numbers; anything after
## a "-" is left out.
static func newer(a: String, b: String) -> bool:
	var x := a.split("-")[0].split(".")
	var y := b.split("-")[0].split(".")
	for i in maxi(x.size(), y.size()):
		var p := x[i].to_int() if i < x.size() else 0
		var q := y[i].to_int() if i < y.size() else 0
		if p != q:
			return p > q
	return false


## "45.5 MB", "820 KB".
static func size_text(bytes: int) -> String:
	if bytes >= 1000 * 1000 * 1000:
		return "%.1f GB" % (bytes / 1e9)
	if bytes >= 1000 * 1000:
		return "%.1f MB" % (bytes / 1e6)
	return "%d KB" % maxi(roundi(bytes / 1e3), 1)


## "just now", "1 minute ago", "3 hours ago" for a time `seconds` ago.
static func ago(seconds: float) -> String:
	if seconds < 60.0:
		return "just now"
	for unit: Array in [[86400.0, "day"], [3600.0, "hour"], [60.0, "minute"]]:
		if seconds >= float(unit[0]):
			var n := floori(seconds / float(unit[0]))
			return "%d %s%s ago" % [n, unit[1], "" if n == 1 else "s"]
	return "just now"


## Whether a name inside a zip stays inside the folder it is unpacked into.
static func safe_entry(name: String) -> bool:
	if name == "" or name.begins_with("/") or name.begins_with("\\") or ":" in name:
		return false
	for part in name.replace("\\", "/").split("/"):
		if part == "..":
			return false
	return true


## Deletes a folder and everything in it. Returns whether it is gone.
static func remove_tree(path: String) -> bool:
	if not DirAccess.dir_exists_absolute(path):
		return true
	for file in DirAccess.get_files_at(path):
		DirAccess.remove_absolute(path.path_join(file))
	for dir in DirAccess.get_directories_at(path):
		remove_tree(path.path_join(dir))
	return DirAccess.remove_absolute(path) == OK


## Reads a JSON file, or returns `otherwise`.
static func read_json(path: String, otherwise: Variant) -> Variant:
	if not FileAccess.file_exists(path):
		return otherwise
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if typeof(parsed) == typeof(otherwise) else otherwise


## Writes a JSON file whole or not at all (a new file, then renamed over the old one).
static func write_json(path: String, value: Variant) -> bool:
	var fresh := path + ".new"
	var file := FileAccess.open(fresh, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(JSON.stringify(value, "\t"))
	file.close()
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)
	return DirAccess.rename_absolute(fresh, path) == OK
