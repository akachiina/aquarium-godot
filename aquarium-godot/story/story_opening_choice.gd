extends Control
## The first choice in aqu_01_01 and append. It is shown before a script language is selected.

signal selected(language: String)
signal options_opened

const Choice := preload("res://story/story_choice.gd")
const Localized := preload("res://presentation/localized_paths.gd")
const FontSource := preload("res://presentation/ui_font.gd")
const InputEvents := preload("res://presentation/input_events.gd")
const Assets := preload("res://presentation/game_assets.gd")
const Info := preload("res://presentation/system_notice.gd")
# Native opening PNG, x=540..739 at 1280x720; both choices share the width.
const WIDTH := 300.0

var _choice := Choice.new()
var _cursor := AudioStreamPlayer.new()
var _confirm := AudioStreamPlayer.new()
var _font: Font
var _mouse := false
var _entrance_speed := 16
var _info: Info
var _notice: String:
	get: return _info.message
var _prelude_ticks := 0
var _prelude_until_usec := 0
var _options_shown := false
var extra_languages: Array[Dictionary] = []
var _codes := []


func _init() -> void:
	add_child(_choice)
	for sound: AudioStreamPlayer in [_cursor, _confirm]:
		sound.bus = &"SystemSound"
		add_child(sound)


func setup(assets: Assets, mouse: bool, animation_speed: float, prelude_ticks: int, notice: Info) -> bool:
	_prelude_ticks = prelude_ticks
	_mouse = mouse
	_entrance_speed = roundi(clampf(animation_speed, 0.0, 100.0) * 0.32)
	_font = FontSource.menu_font(assets.root)
	_info = notice
	_cursor.stream = AudioStreamOggVorbis.load_from_file(assets.path("audio.cursor"))
	_confirm.stream = AudioStreamOggVorbis.load_from_file(assets.path("audio.select"))
	return _font != null and _choice.setup(assets.root, _font)


func _ready() -> void:
	name = "OpeningLanguage"
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_choice.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_choice.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if _prelude_ticks > 0:
		# The previous frame can include asset setup. Start the black interval from here, not that delta.
		_prelude_until_usec = Time.get_ticks_usec() + ceili(_prelude_ticks * 1000000.0 / 60.0)
	else:
		_open_options()


func _process(_delta: float) -> void:
	if not _options_shown and Time.get_ticks_usec() >= _prelude_until_usec:
		_open_options()

func _open_options() -> void:
	set_process(false)
	_options_shown = true
	_choice.name = "OpeningLanguageChoice"
	_choice.entered.connect(_entered)
	var labels := Localized.OPENING_LABELS.duplicate()
	_codes = Localized.OPENING_CODES.duplicate()
	for extra: Dictionary in extra_languages:
		var caption: String = extra.name
		while Choice.layout([caption])[0].size.x > 1500.0:
			caption = caption.left(-2).trim_suffix("…") + "…"
		labels.append(caption)
		_codes.append(extra.locale)
	_choice.ask(labels, [], WIDTH if extra_languages.is_empty() else 600.0, _entrance_speed)
	options_opened.emit()


func _entered() -> void:
	if _mouse:
		_choice.point_at(_point(_choice.get_local_mouse_position()))
	else:
		_choice.light(0)
		_cursor.play()


func show_info(message: String) -> void:
	_info.present(message)


func notice_bounds() -> Rect2i:
	return _info.notice_bounds()


func _notice_frame(age: int) -> Dictionary:
	return _info._notice_frame(age)


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color.BLACK)

func _point(local: Vector2) -> Vector2:
	return local * Choice.SCREEN / _choice.size


func _input(event: InputEvent) -> void:
	# Both source scripts use a non-cancelable, untimed choice.
	get_viewport().set_input_as_handled()
	if event.device == InputEvent.DEVICE_ID_EMULATION:
		return
	if not _options_shown or _choice.is_entering():
		if event is InputEventMouseMotion:
			_mouse = true
		return
	var previous := _choice.lit()
	if event is InputEventScreenTouch or event is InputEventScreenDrag:
		if _choice.contact(event, _point(_choice.make_input_local(event).position), _select):
			if _choice.lit() >= 0 and previous != _choice.lit() and is_processing_input():
				_cursor.play()
		return
	if event is InputEventMouseMotion:
		_choice.point_at(_point(_choice.make_input_local(event).position))
		if _choice.lit() >= 0 and _choice.lit() != previous:
			_cursor.play()
		return
	if event.is_action_pressed("ui_down") or event.is_action_pressed("ui_up"):
		var down := event.is_action_pressed("ui_down")
		var next := int(down)
		if not extra_languages.is_empty():
			next = clampi(previous + (1 if down else -1), 0, _codes.size() - 1)
		_choice.light(next)
		if next != previous:
			_cursor.play()
		return
	var option := -1
	if InputEvents.is_primary(event) and event.pressed:
		option = _choice.option_at(_point(_choice.make_input_local(event).position))
	elif event.is_action_pressed("ui_accept") and not event.is_echo():
		option = maxi(0, previous)
	_select(option)


func _select(option: int) -> void:
	if option < 0 or option >= _codes.size():
		return
	set_process_input(false)
	_choice.light(option)
	_confirm.play()
	if _confirm.playing:
		await _confirm.finished
	selected.emit(_codes[option])
