class_name RailIcon extends Control
## A game in the bar on the left: its icon with rounded corners, a mark beside the one chosen.

signal chosen

const SIZE := 52.0

var texture: Texture2D:
	set(value):
		texture = value
		queue_redraw()
var selected := false:
	set(value):
		selected = value
		queue_redraw()
var _hover := false
var _image: TextureRect


func _init(name_text: String) -> void:
	tooltip_text = name_text
	custom_minimum_size = Vector2(76.0, SIZE + 12.0)
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	focus_mode = Control.FOCUS_ALL
	_image = TextureRect.new()
	_image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_image.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_image.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var rounded := ShaderMaterial.new()
	rounded.shader = load("res://scripts/rounded.gdshader")
	_image.material = rounded
	add_child(_image)
	mouse_entered.connect(func() -> void: _hover = true; queue_redraw())
	mouse_exited.connect(func() -> void: _hover = false; queue_redraw())


func _gui_input(event: InputEvent) -> void:
	var click: bool = event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT
	if click or event.is_action_pressed(&"ui_accept"):
		chosen.emit()
		accept_event()


func _draw() -> void:
	var square := Rect2((size.x - SIZE) * 0.5, (size.y - SIZE) * 0.5, SIZE, SIZE)
	_image.position = square.position
	_image.size = square.size
	_image.texture = texture
	_image.modulate = Color.WHITE if selected or _hover else Color(0.78, 0.8, 0.84)
	if selected:
		draw_rect(Rect2(0.0, square.position.y + 8.0, 4.0, SIZE - 16.0), Style.ACCENT)
		draw_style_box(Style.box(Color.TRANSPARENT, 14, 0.0, Style.ACCENT, 2), square.grow(3.0))
	elif _hover:
		draw_rect(Rect2(0.0, square.position.y + 18.0, 4.0, SIZE - 36.0), Style.MUTED)
	if has_focus() and not selected:
		draw_style_box(Style.box(Color.TRANSPARENT, 14, 0.0, Style.MUTED, 1), square.grow(3.0))
