extends Control
## What loading a save looks like in the original (recorded from the title and from within the story):
## the screen darkens, NOW LOADING shows for a moment — black with CONFIG's "Loading Indicator" on
## Hide — and the loaded screen comes out of black. Input waits meanwhile.

const DARKEN := 0.26 # seconds
const BLACK := 0.08
const COVER := 0.11
const REVEAL := 0.34
const PATIENCE := 10.0 # never held longer than this, whatever the screen says

var _black := ColorRect.new()


## How dark the screen is, 0 to 1.
func darkness() -> float:
	return _black.modulate.a


## `apply` changes the screen once it is black; `settled` says when the new one can be shown; `cover`
## is what shows meanwhile (NOW LOADING or plain black).
func run(apply: Callable, settled: Callable, cover: Control) -> void:
	name = "LoadTransition"
	z_index = 2 # Cover the music name above the story and its menus.
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_black.color = Color.BLACK
	_black.modulate.a = 0.0
	_black.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_black)
	var darken := create_tween()
	darken.tween_property(_black, "modulate:a", 1.0, DARKEN)
	await darken.finished
	apply.call()
	get_parent().move_child(self, -1) # above whatever screen `apply` brought
	await get_tree().create_timer(BLACK).timeout
	add_child(cover)
	cover.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var shown := Time.get_ticks_msec()
	while Time.get_ticks_msec() - shown < COVER * 1000.0 \
			or (not settled.call() and Time.get_ticks_msec() - shown < PATIENCE * 1000.0):
		await get_tree().process_frame
	remove_child(cover)
	cover.queue_free()
	var reveal := create_tween()
	reveal.tween_property(_black, "modulate:a", 0.0, REVEAL)
	await reveal.finished
	queue_free()


func _input(_event: InputEvent) -> void:
	get_viewport().set_input_as_handled()
