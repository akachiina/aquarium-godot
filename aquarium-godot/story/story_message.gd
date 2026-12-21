extends Node2D
## The message window and its text as they come and go. The screen paints them; this keeps what was
## painted while it leaves, since a canvas item holds its picture until it is drawn again.
## Durations from the engine, `speed` being CONFIG's "Textbox" from 0 to 32: the window takes 32 - speed
## frames (FUN_0067ff70) and the text left behind by an advance 6 (32 - speed) / 16 (FUN_00681580).

const Portrait := preload("res://story/story_portrait.gd")

var speed := 16
var alpha := 0.0 # of the window and everything in it
var left := 0.0 # of the text being left behind
var portrait := Portrait.new()
var _wanted := false
var _box := Node2D.new()
var _texts: Array[Node2D] = [Node2D.new(), Node2D.new()] # the current one and the one left behind
var _current := 0
var _paint_box := Callable()
var _paint_text := Callable()


func _init() -> void:
	add_child(_box)
	add_child(portrait)
	_box.draw.connect(func() -> void:
		if _paint_box.is_valid():
			_paint_box.call(_box))
	for text: Node2D in _texts:
		add_child(text)
		text.draw.connect(func() -> void:
			if _paint_text.is_valid() and text == _texts[_current]:
				_paint_text.call(text))


## Both painters take the canvas item to paint on.
func setup(paint_box: Callable, paint_text: Callable) -> void:
	_paint_box = paint_box
	_paint_text = paint_text


## Whether the window should be on screen now. Instant for loads and skips; a text without a window
## has nothing to fade in, so it is simply there.
func present(wanted: bool, instant: bool, boxless := false) -> void:
	_wanted = wanted
	if instant:
		alpha = 1.0 if wanted else 0.0
		left = 0.0
	if wanted:
		if boxless:
			alpha = 1.0
		_box.queue_redraw()
		_texts[_current].queue_redraw()
	_apply()


## The line is about to change: what is written now fades away before the new text begins.
func leave_text() -> void:
	if alpha <= 0.0:
		return
	_current = 1 - _current
	left = 1.0
	_texts[_current].queue_redraw()
	_apply()


## The old text goes at once: the player asked to see the new one whole.
func hurry() -> void:
	left = 0.0
	_apply()


func advance(frames: float) -> void:
	portrait.advance(frames)
	var window_frames := maxf(32 - speed, 1)
	alpha = move_toward(alpha, 1.0 if _wanted else 0.0, frames / window_frames)
	left = move_toward(left, 0.0, frames / maxf((32 - speed) * 6 / 16, 1))
	_apply()


func moving() -> bool:
	return alpha != (1.0 if _wanted else 0.0) or left > 0.0 or portrait.moving()


## True while the old text is still there: the new one has not started.
func holding() -> bool:
	return left > 0.0


func _apply() -> void:
	modulate.a = alpha
	_texts[_current].modulate.a = 0.0 if left > 0.0 else 1.0
	_texts[1 - _current].modulate.a = left
