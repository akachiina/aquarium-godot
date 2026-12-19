extends Control
## CSaving is separate from the system-message preference. The original has one sprite
## which spins during the 60-tick minimum and produces a notice when that minimum is over.
signal finished(kind: String)

const Assets := preload("res://presentation/game_assets.gd")
const Pages := preload("res://presentation/sprite_pages.gd")
const SCREEN := Vector2(1920, 1080)
const HOLD := 60
const SPIN := 0x71C
const ANCHOR := Vector2(25, 1055)

var _atlas := Pages.new()
var _page := -1
var _kind := ""
var _age := 0
var _phase := 0
var _fraction := 0.0


func setup(root: String) -> void:
	if _atlas.open(root.path_join("system/saving.spm")):
		_page = _atlas.first_page(0)
		for image: String in _atlas.image_names():
			_atlas.set_texture(image, Assets.ui_image("system/" + image))


func _ready() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	hide()
	set_process(false)


func begin(kind: String) -> void:
	if not visible:
		_phase = 0
		_fraction = 0.0
	_kind = kind
	_age = 0
	show()
	set_process(true)
	queue_redraw()


func _process(delta: float) -> void:
	_fraction += minf(delta, 1.0 / 30.0) * 60.0
	var ticks := floori(_fraction)
	_fraction -= ticks
	for tick in ticks:
		if _age >= HOLD:
			hide()
			set_process(false)
			finished.emit(_kind)
			return
		_age += 1
		_phase = (_phase + SPIN) & 0xFFFF
	if ticks > 0:
		queue_redraw()


func _draw() -> void:
	if _page >= 0:
		var scale := Transform2D(0.0, size / SCREEN, 0.0, Vector2.ZERO)
		draw_set_transform_matrix(scale * Transform2D(TAU * _phase / 65536.0, ANCHOR))
		_atlas.draw_page(self, _page, Vector2.ZERO, 1.0)
