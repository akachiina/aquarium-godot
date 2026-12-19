extends Control
## The PC textbox's standby and read marks. They have no input or story state of their own.

const Table := preload("res://config/button_table.gd")
const Spm := preload("res://presentation/spm_reader.gd")
const Pages := preload("res://presentation/sprite_pages.gd")
const SCREEN := Vector2(1920, 1080)

var _atlas := Pages.new()
var _sequence := 0
var _origin := Vector2.ZERO
var _viewed_origin := Vector2.ZERO
var _viewed_page := -1
var _wait: Callable
var _durations: Array = []
var _period := 0
var _age := 0
var _fraction := 0.0
var _alpha := 0
var _page := -1


func setup(path: String, texture: Texture2D, wait_for_input: Callable) -> bool:
	var table := Table.new().load_table(path.path_join("config/system.dat"))
	var model := Spm.new().read(path.path_join("system/messageicon.spm"))
	if not table.ok or table.rows.is_empty() or table.rows[0].size() <= 360 or not model.ok or texture == null:
		return false
	var row: Array = table.rows[0]
	_sequence = int(row[353])
	if _sequence < 0 or _sequence >= model.sequence_records.size() or not _atlas.open_model(model):
		return false
	for frame: Dictionary in model.sequence_records[_sequence].frames:
		var duration := maxi(0, int(frame.timing)) + 1 # FUN_007aae10 counts both endpoints.
		_durations.append(float(duration))
		_period += duration
	if _period == 0 or _atlas.first_page(_sequence) < 0:
		return false
	_origin = Vector2(int(row[340]) + int(row[356]), int(row[341]) + int(row[357]))
	_viewed_origin = Vector2(int(row[340]) + int(row[359]), int(row[341]) + int(row[360]))
	_viewed_page = _atlas.first_page(int(row[358]))
	_atlas.set_texture("messagewindow.png", texture)
	_wait = wait_for_input
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	resized.connect(queue_redraw)
	return true


## Uses the window's fade, not its background opacity.
func draw_viewed(canvas: CanvasItem) -> void:
	if _viewed_page >= 0:
		_atlas.draw_page(canvas, _viewed_page, _viewed_origin, 1.0)


func set_enabled(enabled: bool) -> void:
	visible = enabled
	set_process(enabled)
	if not enabled:
		_alpha = 0
		_fraction = 0.0
	queue_redraw()


func _process(delta: float) -> void:
	_fraction += minf(delta, 1.0 / 30.0) * 60.0
	var ticks := int(_fraction)
	if ticks > 0:
		_fraction -= ticks
		advance(ticks, _wait.call())


func advance(ticks: int, waiting: bool) -> void:
	var old_alpha := _alpha
	var old_page := _page
	if waiting:
		_age = posmod(_age + ticks, _period)
		_page = _atlas.cell_page(_sequence, Pages.frame_at(_durations, _age))
		_alpha = mini(256, _alpha + 32 * ticks)
	else:
		_alpha = maxi(0, _alpha - 32 * ticks)
	if old_alpha != _alpha or old_page != _page:
		queue_redraw()


func _draw() -> void:
	if _alpha > 0 and _page >= 0:
		draw_set_transform(Vector2.ZERO, 0.0, size / SCREEN)
		_atlas.draw_page(self, _page, _origin, float(_alpha) / 256.0)
