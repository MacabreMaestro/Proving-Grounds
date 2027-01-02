extends Control
## The Proving Grounds launcher: the games on the left, the chosen one in the middle with Play.
##
## Checks for new releases when it starts and every 30 minutes (Feed), downloads them while it is
## open and puts them in place (Library). Play starts the game; if it isn't installed yet, Play
## downloads it first and then starts it.
##
## The system menu under Play picks which system's version of a game to get: this computer's (the
## default), or another's, which is downloaded as its zip to copy to a computer that runs it.
##
## For tests: `--data-dir=` (where it keeps things), `--feed=` (a test server for GitHub),
## `--self-test` (runs tests/self_test.gd), `--shot=file.png` (a picture of the window, then quits),
## `--quit-after=seconds`, `--update-launcher` (updates the launcher as soon as it may).

const NOTES_WIDTH := 340.0

var feed: Feed
var library: Library
var chosen := {}               # the game shown
var _rail_icons := {}          # id -> RailIcon
var _art := {}                 # "<id>/<kind>" -> Texture2D, or null while being fetched
var _play_when_installed := ""
var _restart_pending := false
var _tried := {}               # Library.key(id, system) -> Feed.last_tried when an update of it was last begun
var _was_playing := false

var _banner: TextureRect
var _title: Label
var _tagline: Label
var _play: Button
var _system_menu: OptionButton
var _progress: ProgressBar
var _status: Label
var _checked: Label
var _check_now: Button
var _check_updates: Button   # in Settings
var _check_result: Label     # what Check for Updates found
var _update_button: Button
var _notes_title: Label
var _notes_date: Label
var _notes: RichTextLabel
var _notes_card: PanelContainer
var _notice: PanelContainer
var _notice_text: Label
var _notice_button: Button
var _settings: PopupPanel
var _auto_box: CheckBox
var _minimize_box: CheckBox
var _game_header: Label
var _game_detail: Label
var _open_folder: Button
var _uninstall: Button
var _confirm: ConfirmationDialog


func _ready() -> void:
	Library.tidy_after_update()
	theme = Style.theme()
	get_window().min_size = Vector2i(900, 560)
	get_window().title = "Proving Grounds"
	feed = Feed.new()
	library = Library.new()
	add_child(feed)
	add_child(library)
	_build()
	feed.updated.connect(_on_feed_updated)
	library.changed.connect(_refresh)
	library.installed.connect(_on_installed)
	var games := feed.games()
	if not games.is_empty():
		var last := str(library.setting("chosen", ""))
		var pick: Dictionary = games[0]
		for game: Dictionary in games:
			if str(game.id) == last:
				pick = game
		_choose(pick)
	var clock := Timer.new()
	clock.wait_time = 15.0
	clock.autostart = true
	clock.timeout.connect(_tick)
	add_child(clock)
	_refresh()
	feed.check()
	if Paths.flag("self-test"):
		var test: Node = load("res://tests/self_test.gd").new()
		test.set("main", self)
		add_child(test)
	if Paths.arg("quit-after") != "":
		get_tree().create_timer(Paths.arg("quit-after").to_float()).timeout.connect(get_tree().quit)
	if Paths.arg("shot") != "":
		_take_shot(Paths.arg("shot"))


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_IN and Time.get_unix_time_from_system() - feed.last_tried > Feed.EVERY:
		feed.check()


# ------------------------------------------------------------------ the window

func _build() -> void:
	var back := ColorRect.new()
	back.color = Style.BACKGROUND
	back.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(back)
	var row := HBoxContainer.new()
	row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	row.add_theme_constant_override(&"separation", 0)
	add_child(row)
	row.add_child(_build_rail())
	row.add_child(_build_stage())
	_build_settings()


func _build_rail() -> Control:
	var rail := PanelContainer.new()
	rail.add_theme_stylebox_override(&"panel", Style.box(Style.RAIL, 0))
	rail.custom_minimum_size.x = 76.0
	var column := VBoxContainer.new()
	column.add_theme_constant_override(&"separation", 6)
	rail.add_child(column)
	var logo := TextureRect.new()
	logo.texture = load("res://icon.svg")
	logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	logo.custom_minimum_size = Vector2(76.0, 76.0)
	logo.tooltip_text = "Proving Grounds"
	column.add_child(logo)
	var line := ColorRect.new()
	line.color = Style.BORDER
	line.custom_minimum_size = Vector2(0.0, 1.0)
	var line_box := MarginContainer.new()
	line_box.add_theme_constant_override(&"margin_left", 18)
	line_box.add_theme_constant_override(&"margin_right", 18)
	line_box.add_theme_constant_override(&"margin_bottom", 6)
	line_box.add_child(line)
	column.add_child(line_box)
	var list := VBoxContainer.new()
	list.name = "Games"
	list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override(&"separation", 4)
	column.add_child(list)
	var gear := Button.new()
	gear.icon = load("res://icons/settings.svg")
	gear.expand_icon = true
	gear.flat = true
	gear.tooltip_text = "Settings"
	gear.custom_minimum_size = Vector2(76.0, 64.0)
	gear.add_theme_constant_override(&"icon_max_width", 24)
	gear.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	gear.focus_mode = Control.FOCUS_NONE
	for state in [&"normal", &"hover", &"pressed", &"focus"]:
		gear.add_theme_stylebox_override(state, Style.box(Color.TRANSPARENT, 0, 20.0))
	gear.pressed.connect(_open_settings)
	column.add_child(gear)
	return rail


func _fill_rail() -> void:
	var list: VBoxContainer = find_child("Games", true, false)
	var games := feed.games()
	var ids := games.map(func(game: Dictionary) -> String: return str(game.id))
	for id: String in _rail_icons.keys():
		if not id in ids:
			_rail_icons[id].queue_free()
			_rail_icons.erase(id)
	for game: Dictionary in games:
		var id := str(game.id)
		if not _rail_icons.has(id):
			var icon := RailIcon.new(str(game.get("name", id)))
			icon.chosen.connect(func() -> void: _choose(feed.games().filter(func(g: Dictionary) -> bool: return str(g.id) == id)[0]))
			list.add_child(icon)
			_rail_icons[id] = icon
		var icon: RailIcon = _rail_icons[id]
		icon.texture = _art_of(game, "icon")
		icon.selected = id == str(chosen.get("id", ""))


func _build_stage() -> Control:
	var stage := Control.new()
	stage.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stage.clip_contents = true
	_banner = TextureRect.new()
	_banner.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_banner.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_banner.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	stage.add_child(_banner)
	stage.add_child(_shade(true))
	stage.add_child(_shade(false))
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 44 if side != "top" else 36)
	stage.add_child(margin)
	var columns := HBoxContainer.new()
	columns.add_theme_constant_override(&"separation", 36)
	margin.add_child(columns)
	var main := VBoxContainer.new()
	main.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	main.add_theme_constant_override(&"separation", 0)
	columns.add_child(main)
	_notice = PanelContainer.new()
	_notice.add_theme_stylebox_override(&"panel", Style.box(Color(0.94, 0.64, 0.23, 0.16), 8, 10.0, Style.ACCENT.darkened(0.2), 1))
	var notice_row := HBoxContainer.new()
	notice_row.add_theme_constant_override(&"separation", 14)
	_notice.add_child(notice_row)
	_notice_text = Label.new()
	_notice_text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_notice_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_notice_text.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	notice_row.add_child(_notice_text)
	_notice_button = Button.new()
	_notice_button.text = "Update Launcher"
	_notice_button.pressed.connect(_update_launcher)
	notice_row.add_child(_notice_button)
	_notice.visible = false
	main.add_child(_notice)
	_title = Label.new()
	_title.add_theme_font_override(&"font", Style.bold(0.9, 1))
	_title.add_theme_font_size_override(&"font_size", 52)
	_title.add_theme_color_override(&"font_shadow_color", Color(0, 0, 0, 0.45))
	_title.add_theme_constant_override(&"shadow_offset_y", 2)
	_title.add_theme_constant_override(&"shadow_outline_size", 6)
	main.add_child(_title)
	_tagline = Label.new()
	_tagline.add_theme_color_override(&"font_color", Color("d6dde8"))
	_tagline.add_theme_font_size_override(&"font_size", 18)
	_tagline.add_theme_color_override(&"font_shadow_color", Color(0, 0, 0, 0.5))
	_tagline.add_theme_constant_override(&"shadow_outline_size", 4)
	main.add_child(_tagline)
	var space := Control.new()
	space.size_flags_vertical = Control.SIZE_EXPAND_FILL
	main.add_child(space)
	var center := VBoxContainer.new()
	center.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	center.add_theme_constant_override(&"separation", 12)
	main.add_child(center)
	_play = Button.new()
	_play.text = "Play"
	_play.custom_minimum_size = Vector2(340.0, 86.0)
	_play.add_theme_font_override(&"font", Style.bold(0.75, 3))
	_play.add_theme_font_size_override(&"font_size", 32)
	_play.add_theme_stylebox_override(&"normal", Style.box(Style.ACCENT, 10))
	_play.add_theme_stylebox_override(&"hover", Style.box(Style.ACCENT_HOVER, 10))
	_play.add_theme_stylebox_override(&"pressed", Style.box(Style.ACCENT_PRESSED, 10))
	_play.add_theme_stylebox_override(&"disabled", Style.box(Color(0.24, 0.27, 0.32, 0.92), 10))
	_play.add_theme_stylebox_override(&"focus", Style.box(Color.TRANSPARENT, 12, 0.0, Color(1, 1, 1, 0.85), 2))
	for state in [&"font_color", &"font_hover_color", &"font_pressed_color", &"font_focus_color"]:
		_play.add_theme_color_override(state, Style.ON_ACCENT)
	_play.add_theme_color_override(&"font_disabled_color", Color("aab3c0"))
	_play.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_play.pressed.connect(_on_play)
	center.add_child(_play)
	var systems := HBoxContainer.new()
	systems.add_theme_constant_override(&"separation", 10)
	center.add_child(systems)
	var systems_label := _small("Version for")
	systems_label.add_theme_font_size_override(&"font_size", 14)
	systems_label.add_theme_color_override(&"font_color", Color("d6dde8"))
	systems_label.add_theme_color_override(&"font_shadow_color", Color(0, 0, 0, 0.6))
	systems_label.add_theme_constant_override(&"shadow_outline_size", 4)
	systems.add_child(systems_label)
	_system_menu = OptionButton.new()
	_system_menu.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_system_menu.tooltip_text = "The system to get the game for. Another system's version is downloaded to copy to a computer that runs it."
	for system: String in Paths.SYSTEMS:
		var label := Paths.system_name(system)
		_system_menu.add_item(label + (" (This Computer)" if system == Paths.platform() else ""))
	_system_menu.item_selected.connect(func(index: int) -> void:
		library.set_setting("system", Paths.SYSTEMS[index])
		_refresh()
		_auto_update())
	systems.add_child(_system_menu)
	_progress = ProgressBar.new()
	_progress.show_percentage = false
	_progress.custom_minimum_size = Vector2(340.0, 6.0)
	_progress.max_value = 1.0
	center.add_child(_progress)
	_status = Label.new()
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.custom_minimum_size.x = 460.0
	_status.add_theme_font_size_override(&"font_size", 16)
	_status.add_theme_color_override(&"font_shadow_color", Color(0, 0, 0, 0.6))
	_status.add_theme_constant_override(&"shadow_outline_size", 4)
	center.add_child(_status)
	var line := HBoxContainer.new()
	line.alignment = BoxContainer.ALIGNMENT_CENTER
	line.add_theme_constant_override(&"separation", 8)
	center.add_child(line)
	_checked = Label.new()
	_checked.add_theme_color_override(&"font_color", Style.MUTED)
	_checked.add_theme_font_size_override(&"font_size", 13)
	_checked.add_theme_color_override(&"font_shadow_color", Color(0, 0, 0, 0.6))
	_checked.add_theme_constant_override(&"shadow_outline_size", 4)
	line.add_child(_checked)
	_check_now = _link("Check for Updates")
	_check_now.pressed.connect(func() -> void: feed.check())
	line.add_child(_check_now)
	_update_button = _link("Download Update")
	_update_button.pressed.connect(_on_download_update)
	line.add_child(_update_button)
	var bottom := Control.new()
	bottom.custom_minimum_size.y = 26.0
	main.add_child(bottom)
	columns.add_child(_build_notes())
	return stage


## A shade over the banner: from the bottom (`vertical`) or from the left, so text reads over it.
func _shade(vertical: bool) -> TextureRect:
	var gradient := Gradient.new()
	if vertical:
		gradient.set_color(0, Color(Style.BACKGROUND, 0.15))
		gradient.set_color(1, Color(Style.BACKGROUND, 0.97))
		gradient.add_point(0.5, Color(Style.BACKGROUND, 0.35))
	else:
		gradient.set_color(0, Color(Style.BACKGROUND, 0.55))
		gradient.set_color(1, Color(Style.BACKGROUND, 0.0))
	var texture := GradientTexture2D.new()
	texture.gradient = gradient
	texture.width = 64
	texture.height = 64
	texture.fill_from = Vector2(0.0, 0.0)
	texture.fill_to = Vector2(0.0, 1.0) if vertical else Vector2(0.7, 0.0)
	var shade := TextureRect.new()
	shade.texture = texture
	shade.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	shade.stretch_mode = TextureRect.STRETCH_SCALE
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return shade


func _build_notes() -> Control:
	_notes_card = PanelContainer.new()
	_notes_card.custom_minimum_size.x = NOTES_WIDTH
	_notes_card.size_flags_vertical = Control.SIZE_SHRINK_END
	_notes_card.add_theme_stylebox_override(&"panel", Style.box(Style.PANEL, 10, 20.0, Style.BORDER, 1))
	var column := VBoxContainer.new()
	column.add_theme_constant_override(&"separation", 4)
	_notes_card.add_child(column)
	_notes_title = Label.new()
	_notes_title.add_theme_font_override(&"font", Style.bold(0.7))
	_notes_title.add_theme_font_size_override(&"font_size", 17)
	column.add_child(_notes_title)
	_notes_date = Label.new()
	_notes_date.add_theme_color_override(&"font_color", Style.FAINT)
	_notes_date.add_theme_font_size_override(&"font_size", 13)
	column.add_child(_notes_date)
	var gap := Control.new()
	gap.custom_minimum_size.y = 8.0
	column.add_child(gap)
	_notes = RichTextLabel.new()
	_notes.bbcode_enabled = true
	_notes.fit_content = true
	_notes.scroll_active = false
	_notes.custom_minimum_size = Vector2(NOTES_WIDTH - 40.0, 0.0)
	_notes.selection_enabled = true
	_notes.meta_clicked.connect(func(meta: Variant) -> void: OS.shell_open(str(meta)))
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.custom_minimum_size.y = 240.0
	scroll.add_child(_notes)
	_notes.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_child(scroll)
	return _notes_card


func _build_settings() -> void:
	_settings = PopupPanel.new()
	add_child(_settings)
	var column := VBoxContainer.new()
	column.custom_minimum_size.x = 420.0
	column.add_theme_constant_override(&"separation", 8)
	_settings.add_child(column)
	column.add_child(_heading("Settings"))
	_auto_box = CheckBox.new()
	_auto_box.text = "Download Updates Automatically"
	_auto_box.toggled.connect(func(on: bool) -> void: library.set_setting("auto_update", on); _refresh(); _auto_update())
	column.add_child(_auto_box)
	_minimize_box = CheckBox.new()
	_minimize_box.text = "Minimize the Launcher While Playing"
	_minimize_box.toggled.connect(func(on: bool) -> void: library.set_setting("minimize", on))
	column.add_child(_minimize_box)
	var checking := HBoxContainer.new()
	checking.add_theme_constant_override(&"separation", 12)
	column.add_child(checking)
	_check_updates = Button.new()
	_check_updates.text = "Check for Updates"
	_check_updates.tooltip_text = "Looks for new versions of the games and of the launcher now."
	_check_updates.pressed.connect(check_for_updates)
	checking.add_child(_check_updates)
	_check_result = _small("")
	_check_result.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_check_result.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_check_result.custom_minimum_size.x = 250.0   # a wrapping label needs a width, or it grows tall
	_check_result.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	checking.add_child(_check_result)
	column.add_child(HSeparator.new())
	_game_header = _heading("")
	column.add_child(_game_header)
	_game_detail = _small("")
	_game_detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_game_detail.custom_minimum_size.x = 420.0
	column.add_child(_game_detail)
	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override(&"separation", 10)
	column.add_child(buttons)
	_open_folder = Button.new()
	_open_folder.text = "Open Game Folder"
	_open_folder.pressed.connect(func() -> void:
		var id := str(chosen.id)
		var system := _system() if library.current(id, _system()) != "" else Paths.platform()
		OS.shell_open(library.folder(id, library.current(id, system), system)))
	buttons.add_child(_open_folder)
	_uninstall = Button.new()
	_uninstall.text = "Uninstall"
	_uninstall.pressed.connect(func() -> void:
		_confirm.dialog_text = "Uninstall %s? Your saved worlds and settings are kept." % str(chosen.get("name", ""))
		_confirm.popup_centered())
	buttons.add_child(_uninstall)
	column.add_child(HSeparator.new())
	var about := HBoxContainer.new()
	column.add_child(about)
	var version := _small("Proving Grounds Launcher %s" % _own_version())
	version.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	about.add_child(version)
	var page := _link("Releases on GitHub")
	page.pressed.connect(func() -> void: OS.shell_open(feed.page_url))
	about.add_child(page)
	_confirm = ConfirmationDialog.new()
	_confirm.title = "Uninstall"
	_confirm.ok_button_text = "Uninstall"
	_confirm.confirmed.connect(func() -> void:
		library.uninstall(str(chosen.id))
		_settings.hide()
		_refresh())
	add_child(_confirm)


## Checks now (Settings → Check for Updates); what it found shows beside the button.
func check_for_updates() -> void:
	feed.check()
	_fill_check_result()


func _fill_check_result() -> void:
	if _check_result == null:
		return
	_check_updates.disabled = feed.checking
	if feed.checking:
		_check_result.text = "Checking…"
		return
	if feed.error != "":
		_check_result.text = "Couldn't check: %s" % feed.error
		return
	if feed.last_checked <= 0.0:
		_check_result.text = ""
		return
	var found: Array[String] = []
	for game: Dictionary in feed.games():
		var id := str(game.id)
		var have := library.current(id, Paths.platform())
		var release: Dictionary = feed.releases.get(id, {})
		if have != "" and not release.is_empty() and Paths.newer(str(release.version), have):
			var job: bool = library.job.get("id", "") == id
			found.append("%s %s%s" % [game.get("name", id), release.version, " is downloading" if job else " is available"])
	var own: Dictionary = feed.releases.get(Feed.LAUNCHER, {})
	if not own.is_empty() and Paths.newer(str(own.version), _own_version()):
		found.append("Launcher %s is available" % own.version)
	var when := Paths.ago(Time.get_unix_time_from_system() - feed.last_checked)
	_check_result.text = ("%s. Checked %s." % ["; ".join(found), when]) if not found.is_empty() else "Everything is up to date. Checked %s." % when


func _open_settings() -> void:
	_fill_check_result()
	_auto_box.set_pressed_no_signal(bool(library.setting("auto_update", true)))
	_minimize_box.set_pressed_no_signal(bool(library.setting("minimize", true)))
	var id := str(chosen.get("id", ""))
	var lines: Array[String] = []
	for system: String in Paths.SYSTEMS:
		var have := library.current(id, system)
		if have != "":
			lines.append("%s: version %s, in %s" % [Paths.system_name(system), have, library.folder(id, have, system)])
	_game_header.text = str(chosen.get("name", ""))
	_game_detail.text = "\n".join(lines) if not lines.is_empty() else "Not installed."
	_open_folder.disabled = lines.is_empty()
	_uninstall.disabled = lines.is_empty() or library.is_running(id) or library.job.get("id", "") == id
	_settings.popup_centered()
	_settings.size.y = 0   # as tall as what is in it
	_settings.popup_centered()


func _heading(text: String) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_override(&"font", Style.bold(0.7))
	label.add_theme_font_size_override(&"font_size", 18)
	return label


func _small(text: String) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_color_override(&"font_color", Style.MUTED)
	label.add_theme_font_size_override(&"font_size", 13)
	return label


## A button that looks like a link.
func _link(text: String) -> Button:
	var button := Button.new()
	button.text = text
	button.flat = true
	button.focus_mode = Control.FOCUS_NONE
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.add_theme_font_size_override(&"font_size", 13)
	button.add_theme_color_override(&"font_color", Style.ACCENT)
	button.add_theme_color_override(&"font_hover_color", Style.ACCENT_HOVER)
	button.add_theme_color_override(&"font_pressed_color", Style.ACCENT_PRESSED)
	button.add_theme_color_override(&"font_disabled_color", Style.FAINT)
	for state in [&"normal", &"hover", &"pressed", &"disabled", &"focus"]:
		button.add_theme_stylebox_override(state, Style.box(Color.TRANSPARENT, 0, 2.0))
	return button


# ------------------------------------------------------------------ what it shows

func _choose(game: Dictionary) -> void:
	chosen = game
	library.set_setting("chosen", str(game.id))
	_title.text = str(game.get("name", ""))
	_tagline.text = str(game.get("tagline", ""))
	_banner.texture = _art_of(game, "banner")
	_fill_rail()
	_refresh()


func _refresh() -> void:
	if chosen.is_empty():
		_title.text = "Proving Grounds"
		_tagline.text = "No games yet." if feed.last_checked > 0.0 else "Looking for games…"
		_play.disabled = true
		_progress.visible = false
		_status.text = feed.error
		_checked.text = _checked_text()
		_update_button.visible = false
		_notes_card.visible = false
		_fill_check_result()
		return
	var id := str(chosen.id)
	var name := str(chosen.get("name", id))
	var system := _system()
	for index in Paths.SYSTEMS.size():
		_system_menu.set_item_disabled(index, not Paths.SYSTEMS[index] in Feed.platforms(chosen))
	_system_menu.select(Paths.SYSTEMS.find(system))
	var here := system == Paths.platform()   # off: the version for another computer, kept as a zip
	var system_name := Paths.system_name(system)
	var have := library.current(id, system)
	var release: Dictionary = feed.releases.get(id, {})
	var latest := str(release.get("version", ""))
	var offered := (release.get("files", {}) as Dictionary).has(system)
	var job: Dictionary = library.job if library.job.get("id", "") == id and library.job.get("system", "") == system else {}
	var running := here and library.is_running(id)
	var newer := have != "" and latest != "" and offered and Paths.newer(latest, have)
	var auto := bool(library.setting("auto_update", true))
	# The big button.
	if running:
		_play.text = "Playing"
		_play.disabled = true
	elif have != "":
		_play.text = "Play" if here else "Show Files"
		_play.disabled = false
	elif not job.is_empty():
		_play.text = "Installing" if job.phase != "download" and here else "Downloading"
		_play.disabled = true
	else:
		_play.text = "Play" if here else "Download"
		_play.disabled = not offered or not library.job.is_empty()
	# What is going on.
	_progress.visible = not job.is_empty()
	var status := ""
	var color := Style.TEXT
	if not job.is_empty():
		match str(job.phase):
			"download":
				var total := int(job.total)
				_progress.value = float(job.done) / total if total > 0 else 0.0
				status = "Downloading %s %s: %d %%  (%s of %s)" % [name, job.version, roundi(_progress.value * 100.0),
					Paths.size_text(int(job.done)), Paths.size_text(total)]
			"verify":
				_progress.value = 1.0
				status = "Checking the download…"
			_:
				_progress.value = 1.0
				status = "Installing %s %s…" % [name, job.version]
	elif library.errors.has(Library.key(id, system)):
		status = str(library.errors[Library.key(id, system)])
		color = Style.BAD
	elif running:
		status = "%s %s is running." % [name, have]
	elif newer:
		status = ("Update %s is coming: it downloads by itself." if auto else "Update available: %s") % latest
		color = Style.WARNING
	elif have != "" and not here:
		status = "The %s version %s is downloaded, to copy to a %s computer. Show Files opens its folder." % [
			system_name, have, system_name]
	elif have != "" and feed.last_checked > 0.0 and latest != "":
		status = "You're up to date"
		color = Style.GOOD
	elif have != "":
		status = "Ready to play"
	elif latest != "" and not offered:
		status = "%s isn't available for %s yet." % [name, system_name]
	elif latest != "":
		var size := Paths.size_text(int((release.files as Dictionary)[system].get("size", 0)))
		if here:
			status = "Not installed yet. Play downloads it (%s) and starts it." % size
		else:
			status = "Download gets the %s version (%s), to copy to a %s computer." % [system_name, size, system_name]
	elif feed.checking:
		status = "Looking for %s…" % name
	elif feed.last_checked > 0.0:
		status = "No version of %s has been published yet." % name
	else:
		status = feed.error
		color = Style.BAD
	_status.text = status
	_status.add_theme_color_override(&"font_color", color)
	_checked.text = _checked_text()
	_check_now.disabled = feed.checking
	_fill_check_result()
	_update_button.visible = newer and not auto and library.job.is_empty()
	_fill_notes(release)
	_fill_notice()


func _checked_text() -> String:
	var id := str(chosen.get("id", ""))
	var have := library.current(id, _system())
	var parts: Array[String] = []
	if have != "":
		parts.append("Version %s" % have)
	if feed.checking:
		parts.append("Checking for updates…")
	elif feed.error != "" and feed.last_checked > 0.0:
		parts.append("Couldn't check: %s Last checked %s" % [feed.error, Paths.ago(Time.get_unix_time_from_system() - feed.last_checked)])
	elif feed.error != "":
		parts.append("Couldn't check: %s" % feed.error)
	elif feed.last_checked > 0.0:
		parts.append("Last checked %s" % Paths.ago(Time.get_unix_time_from_system() - feed.last_checked))
	return "  ·  ".join(parts)


func _fill_notes(release: Dictionary) -> void:
	_notes_card.visible = not release.is_empty() and size.x > 960.0
	if release.is_empty():
		return
	_notes_title.text = "What's New in %s" % release.version
	_notes_date.text = release.date
	_notes.text = _bbcode(str(release.notes)) if str(release.notes).strip_edges() != "" else "[color=#5f6a7b]No notes for this version.[/color]"


## The few bits of Markdown that release notes use, as BBCode: headings, bullets, **bold**, `code`.
static func _bbcode(markdown: String) -> String:
	var lines: Array[String] = []
	for raw in markdown.replace("\r", "").split("\n"):
		var line := raw.replace("[", "[lb]")
		var stripped := line.strip_edges()
		if stripped.begins_with("#"):
			line = "[b]%s[/b]" % stripped.lstrip("#").strip_edges()
		elif stripped.begins_with("- ") or stripped.begins_with("* "):
			var depth := (line.length() - line.lstrip(" ").length()) / 2
			line = "  ".repeat(depth) + "•  " + stripped.substr(2)
		var bold := RegEx.create_from_string("\\*\\*(.+?)\\*\\*")
		line = bold.sub(line, "[b]$1[/b]", true)
		var code := RegEx.create_from_string("`([^`]+)`")
		line = code.sub(line, "[color=#f2c98a]$1[/color]", true)
		lines.append(line)
	return "\n".join(lines).strip_edges()


func _fill_notice() -> void:
	var release: Dictionary = feed.releases.get(Feed.LAUNCHER, {})
	var newer := not release.is_empty() and Paths.newer(str(release.version), _own_version())
	_notice.visible = newer and OS.has_feature("template")
	if not _notice.visible:
		return
	var busy: bool = library.job.get("id", "") == Feed.LAUNCHER
	var can_replace := Paths.platform() != "macos" and (release.files as Dictionary).has(Paths.platform())
	_notice_text.text = ("Downloading the new launcher…" if busy else
		"A new version of the launcher is available: %s." % release.version)
	_notice_button.text = "Update Launcher" if can_replace else "Download It"
	_notice_button.disabled = busy or _restart_pending or (can_replace and not library.job.is_empty())


## A picture of a game: in the launcher (res://games/<id>/), or downloaded once into its cache.
func _art_of(game: Dictionary, kind: String) -> Texture2D:
	var key := "%s/%s" % [game.id, kind]
	if _art.has(key):
		return _art[key]
	var path := str(game.get(kind, ""))
	var inside := "res://games/%s/%s" % [game.id, path.get_file()]
	if path != "" and ResourceLoader.exists(inside):
		_art[key] = load(inside)
		return _art[key]
	var cached := Paths.data_dir().path_join("cache").path_join("%s-%s.%s" % [game.id, kind, path.get_extension()])
	if FileAccess.file_exists(cached):
		var image := Image.load_from_file(cached)
		if image != null:
			_art[key] = ImageTexture.create_from_image(image)
			return _art[key]
	_art[key] = null
	if path != "":
		_fetch_art(path, cached, key)
	return null


func _fetch_art(path: String, cached: String, key: String) -> void:
	DirAccess.make_dir_recursive_absolute(cached.get_base_dir())
	var request := HTTPRequest.new()
	request.download_file = cached + ".part"
	request.timeout = 30.0
	add_child(request)
	if request.request(feed.raw(path), PackedStringArray(Feed.HEADERS)) == OK:
		var result: Array = await request.request_completed
		if int(result[0]) == HTTPRequest.RESULT_SUCCESS and int(result[1]) == 200:
			DirAccess.rename_absolute(cached + ".part", cached)
			_art.erase(key)
			if not chosen.is_empty():
				_banner.texture = _art_of(chosen, "banner")
			_fill_rail()
	DirAccess.remove_absolute(cached + ".part")
	request.queue_free()


# ------------------------------------------------------------------ what it does

func _on_play() -> void:
	var id := str(chosen.get("id", ""))
	var system := _system()
	if system != Paths.platform():   # another computer's version: download it, or show it
		var have := library.current(id, system)
		var release: Dictionary = feed.releases.get(id, {})
		if have != "":
			OS.shell_open(library.folder(id, have, system))
		elif not release.is_empty() and library.job.is_empty():
			library.install(chosen, release, system)
		return
	if library.current(id) == "":   # not installed: download it, then play
		var release: Dictionary = feed.releases.get(id, {})
		if release.is_empty() or not library.job.is_empty():
			return
		_play_when_installed = id
		library.install(chosen, release)
		return
	if library.play(chosen) > 0 and bool(library.setting("minimize", true)):
		get_window().mode = Window.MODE_MINIMIZED
	_refresh()


func _on_download_update() -> void:
	var release: Dictionary = feed.releases.get(str(chosen.get("id", "")), {})
	if not release.is_empty() and library.job.is_empty():
		library.install(chosen, release, _system())


func _on_installed(id: String, system: String) -> void:
	if id == _play_when_installed and system == Paths.platform():
		_play_when_installed = ""
		if id == str(chosen.get("id", "")):
			_on_play()
	_auto_update()


func _on_feed_updated() -> void:
	var before := str(chosen.get("id", ""))
	var games := feed.games()
	if chosen.is_empty() and not games.is_empty():
		_choose(games[0])
	else:
		for game: Dictionary in games:   # the catalog may have changed what it says of a game
			if str(game.id) == before and game != chosen:
				_choose(game)
		_fill_rail()
	_refresh()
	if not feed.checking and feed.error == "":   # a failed check (offline, most likely) starts no downloads
		_auto_update()
		if Paths.flag("update-launcher") and _notice.visible and not _restart_pending:   # tools/test_launcher.py
			_update_launcher()


## Downloads the next new version of an installed game, one at a time: for this computer, and for
## the system chosen under Play if that is another one. One that failed is tried again after the
## next check, not straight away.
func _auto_update() -> void:
	if not bool(library.setting("auto_update", true)) or not library.job.is_empty() or feed.checking:
		return
	for game: Dictionary in feed.games():
		var systems: Array[String] = [Paths.platform()]
		if _system(game) != Paths.platform():
			systems.append(_system(game))
		var id := str(game.id)
		var release: Dictionary = feed.releases.get(id, {})
		for system in systems:
			var have := library.current(id, system)
			var key := Library.key(id, system)
			if have == "" or release.is_empty() or float(_tried.get(key, -1.0)) == feed.last_tried:
				continue
			if (release.files as Dictionary).has(system) and Paths.newer(str(release.version), have):
				_tried[key] = feed.last_tried
				library.install(game, release, system)
				return


func _update_launcher() -> void:
	var release: Dictionary = feed.releases.get(Feed.LAUNCHER, {})
	if release.is_empty():
		return
	if Paths.platform() == "macos" or not (release.files as Dictionary).has(Paths.platform()):
		OS.shell_open(str(release.get("page", feed.page_url)))
		return
	_restart_pending = true
	_refresh()
	var problem: String = await library.replace_launcher(release)
	if problem != "":
		_restart_pending = false
		_notice_text.text = problem
		_notice_button.disabled = false
		return
	var keep: Array[String] = []   # the new launcher starts with the same folder and feed
	for one in OS.get_cmdline_user_args():
		if one.begins_with("--data-dir=") or one.begins_with("--feed=") or one.begins_with("--quit-after="):
			keep.append(one)
	var args: Array[String] = []
	if not keep.is_empty():
		args.append("--")
		args.append_array(keep)
	OS.create_process(OS.get_executable_path(), args)
	get_tree().quit()


func _tick() -> void:
	if Time.get_unix_time_from_system() - feed.last_tried >= Feed.EVERY:
		feed.check()
	_refresh()
	var playing := library.any_running()
	if _was_playing and not playing and get_window().mode == Window.MODE_MINIMIZED:
		get_window().mode = Window.MODE_WINDOWED   # the game was closed: back to the launcher
		get_window().grab_focus()
	_was_playing = playing


## The system to get a game for: the one picked under Play, else this computer's. A game that isn't made
## for that one gives this computer's, or the first it is made for.
func _system(game: Dictionary = chosen) -> String:
	var has := Feed.platforms(game)
	for system: String in [str(library.setting("system", Paths.platform())), Paths.platform()]:
		if system in has:
			return system
	return has[0]


func _own_version() -> String:
	return str(ProjectSettings.get_setting("application/config/version", "0.0.0"))


func _take_shot(path: String) -> void:
	await get_tree().create_timer(2.5).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(path)
	get_tree().quit()
