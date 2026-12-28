class_name Style
## The launcher's colors and its theme.

const BACKGROUND := Color("0f1218")
const RAIL := Color("0a0c10")
const PANEL := Color(0.075, 0.09, 0.12, 0.86)
const BORDER := Color("263040")
const TEXT := Color("e8edf5")
const MUTED := Color("97a3b6")
const FAINT := Color("5f6a7b")
const ACCENT := Color("f0a43a")
const ACCENT_HOVER := Color("ffb95c")
const ACCENT_PRESSED := Color("d48c26")
const ON_ACCENT := Color("1d1407")
const GOOD := Color("72d18f")
const WARNING := Color("f2c15a")
const BAD := Color("ef6b63")


static func box(color: Color, radius := 6, margin := 0.0, border := Color.TRANSPARENT, border_width := 0) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.set_corner_radius_all(radius)
	style.set_content_margin_all(margin)
	style.border_color = border
	style.set_border_width_all(border_width)
	style.anti_aliasing = true
	return style


static func bold(weight := 0.6, spacing := 0) -> FontVariation:
	var font := FontVariation.new()
	font.base_font = ThemeDB.fallback_font
	font.variation_embolden = weight
	font.spacing_glyph = spacing
	return font


static func theme() -> Theme:
	var t := Theme.new()
	t.default_font = ThemeDB.fallback_font
	t.default_font_size = 15
	t.set_color(&"font_color", &"Label", TEXT)
	# Buttons: quiet, with a border; the big Play button has its own look (see Main).
	t.set_stylebox(&"normal", &"Button", box(Color(1, 1, 1, 0.06), 6, 10.0, BORDER, 1))
	t.set_stylebox(&"hover", &"Button", box(Color(1, 1, 1, 0.12), 6, 10.0, BORDER.lightened(0.25), 1))
	t.set_stylebox(&"pressed", &"Button", box(Color(1, 1, 1, 0.03), 6, 10.0, BORDER, 1))
	t.set_stylebox(&"disabled", &"Button", box(Color(1, 1, 1, 0.03), 6, 10.0, BORDER.darkened(0.3), 1))
	t.set_stylebox(&"focus", &"Button", box(Color.TRANSPARENT, 6, 10.0, ACCENT, 2))
	t.set_color(&"font_color", &"Button", TEXT)
	t.set_color(&"font_hover_color", &"Button", Color.WHITE)
	t.set_color(&"font_pressed_color", &"Button", TEXT)
	t.set_color(&"font_disabled_color", &"Button", FAINT)
	t.set_color(&"icon_normal_color", &"Button", MUTED)
	t.set_color(&"icon_hover_color", &"Button", TEXT)
	t.set_color(&"icon_pressed_color", &"Button", ACCENT)
	t.set_color(&"font_color", &"CheckBox", TEXT)
	t.set_color(&"font_hover_color", &"CheckBox", Color.WHITE)
	t.set_color(&"font_pressed_color", &"CheckBox", TEXT)
	for state in [&"normal", &"hover", &"pressed", &"hover_pressed", &"focus"]:
		t.set_stylebox(state, &"CheckBox", box(Color.TRANSPARENT, 4, 4.0))
	t.set_stylebox(&"panel", &"PopupPanel", box(Color("141922"), 10, 22.0, BORDER, 1))
	t.set_stylebox(&"panel", &"PopupMenu", box(Color("141922"), 6, 6.0, BORDER, 1))
	t.set_stylebox(&"hover", &"PopupMenu", box(Color(1, 1, 1, 0.08), 4))
	t.set_color(&"font_color", &"PopupMenu", TEXT)
	t.set_color(&"font_hover_color", &"PopupMenu", Color.WHITE)
	t.set_constant(&"v_separation", &"PopupMenu", 10)
	t.set_stylebox(&"panel", &"AcceptDialog", box(Color("141922"), 10, 18.0, BORDER, 1))
	t.set_stylebox(&"background", &"ProgressBar", box(Color(1, 1, 1, 0.10), 3))
	t.set_stylebox(&"fill", &"ProgressBar", box(ACCENT, 3))
	t.set_stylebox(&"separator", &"HSeparator", box(BORDER, 0))
	t.set_constant(&"separation", &"HSeparator", 18)
	t.set_stylebox(&"panel", &"TooltipPanel", box(Color("1b212c"), 5, 8.0, BORDER, 1))
	t.set_color(&"font_color", &"TooltipLabel", TEXT)
	t.set_color(&"default_color", &"RichTextLabel", Color("c9d2df"))
	t.set_font(&"bold_font", &"RichTextLabel", bold(0.7))
	t.set_font_size(&"normal_font_size", &"RichTextLabel", 14)
	t.set_font_size(&"bold_font_size", &"RichTextLabel", 14)
	t.set_constant(&"line_separation", &"RichTextLabel", 3)
	return t
