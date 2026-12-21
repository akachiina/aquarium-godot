extends "res://title/title_button.gd"
## A TITLE button with live captions. No authored image per label is needed.

const CaptionArt := preload("res://title/title_caption_art.gd")
const ART_Y := 1.0
var _caption := ""
var _subtitle := ""
var _draw_width := 0
var _art: Array[ImageTexture] = []


func setup_caption(bounds: Rect2, caption: String, subtitle: String, action_id: String) -> void:
	_bounds = bounds
	size = bounds.size
	action = action_id
	set_caption(caption, subtitle)
	set_entry_tick(0.0)
	disabled = true
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	focus_mode = Control.FOCUS_ALL


func _ready() -> void:
	super._ready()
	resized.connect(_redraw_art)


func set_caption(caption: String, subtitle := "") -> void:
	if caption == _caption and subtitle == _subtitle:
		return
	_caption = caption
	_subtitle = subtitle
	accessibility_name = caption
	_draw_width = 0
	_redraw_art()


func _redraw_art() -> void:
	queue_redraw()
	if is_instance_valid(_highlight_layer):
		_highlight_layer.queue_redraw()


func _refresh_art() -> void:
	var next_width := clampi(roundi(size.x), 2 * CaptionArt.RIGHT_PAD + 1, CaptionArt.MAX_WIDTH)
	if next_width == _draw_width:
		return
	_draw_width = next_width
	_art = CaptionArt.build(_caption, _subtitle, next_width)


func _draw() -> void:
	_refresh_art()
	if not _art.is_empty():
		draw_texture(_art[0], Vector2(size.x - _art[0].get_width(), ART_Y))


func _draw_highlight() -> void:
	_refresh_art()
	if not _art.is_empty():
		_highlight_layer.draw_texture(_art[1], Vector2(size.x - _art[1].get_width(), ART_Y),
			Color(1.0, 1.0, 1.0, _hover_alpha))
