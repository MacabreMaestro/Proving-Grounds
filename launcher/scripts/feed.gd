class_name Feed extends Node
## What has been published: the catalog of games (launcher/catalog.json in the Proving Grounds repository)
## and the releases on GitHub. Each game's releases are tagged with its prefix and version
## ("unproven-v0.2.16"); the launcher's own are "launcher-v1.0.0". A release holds a zip for each
## platform ("Unproven-0.2.16-windows.zip") and SHA256SUMS.txt.
##
## The releases are one call to the GitHub API, sent with the ETag of the last answer: when nothing
## has changed GitHub answers 304, which doesn't count against its limit (60 an hour without a
## sign-in). `--feed=http://127.0.0.1:port` asks a test server instead.

signal updated   ## a check began or ended

const REPO := "MacabreMaestro/Proving-Grounds"
const EVERY := 30.0 * 60.0          # seconds between checks
const LAUNCHER := "launcher"        # the id the launcher's own releases are kept under
const PLATFORMS := ["windows", "linux", "macos"]
const HEADERS := ["User-Agent: ProvingGroundsLauncher", "Accept: application/vnd.github+json"]

var api_base := "https://api.github.com/repos/" + REPO
var raw_base := "https://raw.githubusercontent.com/" + REPO + "/main"
var page_url := "https://github.com/" + REPO + "/releases"
var catalog := {}            # as catalog.json says
var releases := {}           # game id (or LAUNCHER) -> its newest release: see _release_of()
var last_checked := 0.0      # unix time of the last check that reached GitHub
var last_tried := 0.0
var error := ""              # why the last check failed, in plain words; "" if it didn't
var checking := false

var _etag := ""
var _raw: Array = []         # the releases as GitHub last gave them


func _ready() -> void:
	var feed := Paths.arg("feed")
	if feed != "":
		api_base = feed + "/repos/" + REPO
		raw_base = feed + "/raw"
		page_url = feed + "/releases"
	catalog = Paths.read_json("res://catalog.json", {})
	var cache: Dictionary = Paths.read_json(_cache_path(), {})
	if (cache.get("catalog", {}) as Dictionary).has("games"):
		catalog = cache.catalog
	_raw = cache.get("releases", [])
	_etag = str(cache.get("etag", "")) if not _raw.is_empty() else ""
	last_checked = float(cache.get("last_checked", 0.0))
	_choose()


## The games to show, each {id, name, tagline, tag, run, icon, banner}.
func games() -> Array:
	var out: Array = []
	for game: Variant in catalog.get("games", []):
		if game is Dictionary and str(game.get("id", "")) != "" and str(game.get("tag", "")) != "":
			out.append(game)
	return out


func check() -> void:
	if checking:
		return
	checking = true
	last_tried = Time.get_unix_time_from_system()
	updated.emit()
	var problem := ""
	var listing := await _fetch_text(raw_base + "/launcher/catalog.json", "")
	if listing.reached and listing.code == 200:
		var parsed: Variant = JSON.parse_string(listing.text)
		if parsed is Dictionary and parsed.has("games"):
			catalog = parsed
	var answer := await _fetch_text(api_base + "/releases?per_page=100", _etag)
	if not answer.reached:
		problem = answer.why
	elif answer.code == 200:
		var parsed: Variant = JSON.parse_string(answer.text)
		if parsed is Array:
			_raw = parsed
			_etag = answer.etag
		else:
			problem = "GitHub's answer couldn't be read."
	elif answer.code == 403 or answer.code == 429:
		problem = "GitHub is limiting checks for now. The launcher tries again later."
	elif answer.code != 304:
		problem = "GitHub answered with an error (%d)." % answer.code
	if problem == "":
		last_checked = Time.get_unix_time_from_system()
	error = problem
	_choose()
	Paths.write_json(_cache_path(), {"catalog": catalog, "releases": _raw, "etag": _etag, "last_checked": last_checked})
	checking = false
	updated.emit()


## The address of a file in the Proving Grounds repository.
func raw(path: String) -> String:
	return raw_base + "/" + path.uri_encode().replace("%2F", "/")


## One GET: {reached, code, text, etag, why}.
func _fetch_text(url: String, etag: String) -> Dictionary:
	var request := HTTPRequest.new()
	request.timeout = 20.0
	add_child(request)
	var headers := PackedStringArray(HEADERS)
	if etag != "":
		headers.append("If-None-Match: " + etag)
	var out := {"reached": false, "code": 0, "text": "", "etag": "", "why": ""}
	if request.request(url, headers) != OK:
		out.why = "The check couldn't be started."
	else:
		var result: Array = await request.request_completed
		out.why = why(int(result[0]))
		out.reached = int(result[0]) == HTTPRequest.RESULT_SUCCESS
		out.code = int(result[1])
		out.text = (result[3] as PackedByteArray).get_string_from_utf8()
		for header: String in result[2]:
			if header.to_lower().begins_with("etag:"):
				out.etag = header.substr(5).strip_edges()
	request.queue_free()
	return out


## Why a request failed (HTTPRequest.Result), in plain words.
static func why(result: int) -> String:
	match result:
		HTTPRequest.RESULT_SUCCESS:
			return ""
		HTTPRequest.RESULT_CANT_RESOLVE, HTTPRequest.RESULT_CANT_CONNECT, HTTPRequest.RESULT_CONNECTION_ERROR:
			return "No connection to GitHub."
		HTTPRequest.RESULT_TLS_HANDSHAKE_ERROR:
			return "A secure connection to GitHub couldn't be made."
		HTTPRequest.RESULT_TIMEOUT:
			return "GitHub didn't answer in time."
		HTTPRequest.RESULT_DOWNLOAD_FILE_CANT_OPEN, HTTPRequest.RESULT_DOWNLOAD_FILE_WRITE_ERROR:
			return "The download couldn't be saved. Is the disk full?"
		_:
			return "The connection failed (error %d)." % result


## The newest release of each game, and of the launcher.
func _choose() -> void:
	releases = {}
	var prefixes := {LAUNCHER + "-v": LAUNCHER}
	for game: Dictionary in games():
		prefixes[str(game.tag)] = str(game.id)
	for one: Variant in _raw:
		if not one is Dictionary or one.get("draft", false):
			continue
		var tag := str(one.get("tag_name", ""))
		for prefix: String in prefixes:
			if not tag.begins_with(prefix):
				continue
			var release := _release_of(one, tag.trim_prefix(prefix))
			var id: String = prefixes[prefix]
			if not releases.has(id) or Paths.newer(release.version, releases[id].version):
				releases[id] = release


## The systems a game is made for: all of them, unless its entry in the catalog names fewer.
static func platforms(game: Dictionary) -> Array:
	var named: Variant = game.get("platforms")
	var known := PLATFORMS.filter(func(one: String) -> bool: return named is Array and one in named)
	return PLATFORMS if known.is_empty() else known


## {version, title, notes, date, page, files: {platform: {name, url, size, sha256}}, sums_url}.
static func _release_of(one: Dictionary, version: String) -> Dictionary:
	var files := {}
	var sums := ""
	for asset: Variant in one.get("assets", []):
		if not asset is Dictionary:
			continue
		var name := str(asset.get("name", ""))
		var url := str(asset.get("browser_download_url", ""))
		if name.to_lower() == "sha256sums.txt":
			sums = url
			continue
		if not name.to_lower().ends_with(".zip"):
			continue
		for platform: String in PLATFORMS:
			if ("-" + platform) in name.to_lower():
				var digest := str(asset.get("digest", ""))
				files[platform] = {"name": name, "url": url, "size": int(asset.get("size", 0)),
					"sha256": digest.trim_prefix("sha256:").to_lower() if digest.begins_with("sha256:") else ""}
	return {"version": version, "title": str(one.get("name", "")), "notes": str(one.get("body", "")),
		"date": str(one.get("published_at", "")).left(10), "page": str(one.get("html_url", "")),
		"files": files, "sums_url": sums}


static func _cache_path() -> String:
	return Paths.data_dir().path_join("feed.json")
