extends "res://title/title_button.gd"
## A new sprite pair with the same rendering and interaction path as TITLE.
## See installation/original_art/ORIGINS.md for measurement and generation.

const ImageSource := preload("res://presentation/image_source.gd")
const Off := preload("res://installation/original_art/mod_title_off.png")
const On := preload("res://installation/original_art/mod_title_on.png")
# Keep the hitbox at its existing slot. The atlas origins are not the ink
# origins: MOD needs 13 design pixels down to center the text between
# BONUS and END in either layout, less the 12 baked halo pixels above it.
const ART_Y := 13.0 - 12.0
var _off: Texture2D = Off
var _on: Texture2D = On

func setup_mod(bounds: Rect2) -> void:
	_off = _localized(Off)
	_on = _localized(On)
	_bounds = bounds
	size = bounds.size
	action = "MOD"
	set_entry_tick(0)
	disabled = true
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	accessibility_name = tr("MOD")

func _localized(stock: Texture2D) -> Texture2D:
	var image := ImageSource.skin(stock.resource_path)
	return ImageTexture.create_from_image(image) if image != null else stock

func _draw() -> void:
	draw_texture(_off, Vector2(_bounds.size.x - _off.get_width(), ART_Y))

func _draw_highlight() -> void:
	_highlight_layer.draw_texture(_on, Vector2(_bounds.size.x - _on.get_width(), ART_Y), Color(1.0, 1.0, 1.0, _hover_alpha))
