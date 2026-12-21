extends Node
## A long press on an empty part of the title or installer opens the local diagnostic tools.

const Capture := preload("res://diagnostics/performance_capture.gd")
const VideoProbe := preload("res://diagnostics/video_probe.gd")
const REPORT := "user://performance-latest.json"
const NEXT_LAUNCH := "user://performance-next-launch"
const HOLD_MS := 1800

var capture := Capture.new()
var _video := VideoProbe.new()
var sample_extra: Callable
var japanese: Callable
var pointer_uses_touch: Callable
var _down_at := -1
var _pointer := -1
var _surface := 0
var _paused := false
var _dialog: AcceptDialog
var _status := ""
var _capture_btn: Button
var _arm_btn: Button
var _copy_btn: Button
var _last_text := ""
var _previous_mouse_mode := -1
var _pointer_counts := PackedInt64Array()

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_process(false)
	var armed := FileAccess.file_exists(NEXT_LAUNCH)
	if armed and DirAccess.remove_absolute(NEXT_LAUNCH) != OK:
		armed = false # never arm every future launch if consuming the marker failed
	if armed or "--aquarium-perf" in OS.get_cmdline_user_args():
		start()

func start() -> void:
	if capture.active:
		return
	Capture.current = capture
	RenderingServer.frame_post_draw.connect(capture.after_draw)
	capture.start(Time.get_ticks_usec())
	_video.start(get_tree())
	_pointer_counts = PackedInt64Array([0, 0, 0, 0, 0, 0])
	get_window().window_input.connect(_count_pointer_event)
	_video.set_paused(_paused)
	mark(&"capture_start")
	set_process(true)
	_status = ""

func stop() -> bool:
	if not capture.active:
		return false
	mark(&"capture_stop")
	set_process(false)
	var ok := _persist()
	_video.stop()
	get_window().window_input.disconnect(_count_pointer_event)
	RenderingServer.frame_post_draw.disconnect(capture.after_draw)
	if Capture.current == capture:
		Capture.current = null
	capture.active = false
	return ok

## Count delivery at the window boundary, never coordinates, key values or button identities.
func _count_pointer_event(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		_pointer_counts[2 if event.canceled else (0 if event.pressed else 1)] += 1
	elif event is InputEventScreenDrag:
		_pointer_counts[3] += 1
	elif event is InputEventMouseMotion or event is InputEventMouseButton:
		_pointer_counts[4 if event.device == InputEvent.DEVICE_ID_EMULATION else 5] += 1


func mark(label: StringName) -> void:
	if capture.active:
		if label in [&"title_attached", &"story_setup_begin"]:
			capture.story_step("", [])
		capture.mark(label, Time.get_ticks_usec())

func _process(_delta: float) -> void:
	if _paused:
		return
	var now := Time.get_ticks_usec()
	if not capture.frame(now):
		return
	var values: Dictionary = sample_extra.call() if sample_extra.is_valid() else {}
	# Godot documents static allocator accounting as debug-only; never report
	# zero/unavailable memory as a physical measurement on release builds.
	var allocator := int(Performance.get_monitor(Performance.MEMORY_STATIC)) if OS.is_debug_build() else 0
	values["engine_allocator_bytes"] = allocator if allocator > 0 else null
	var video := int(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED))
	values["renderer_estimated_video_bytes"] = video if video > 0 else null
	values["process_resident_bytes"] = _resident_bytes()
	values["pipeline_counts"] = capture.pipeline_counts()
	values["video"] = _video.sample(now)
	var popup := get_window().get_last_exclusive_window()
	values["window_input"] = {"down": _pointer_counts[0], "up": _pointer_counts[1],
		"canceled": _pointer_counts[2], "drag": _pointer_counts[3],
		"emulated_mouse": _pointer_counts[4], "physical_mouse": _pointer_counts[5],
		"focused": get_window().has_focus(), "mouse_mode": Input.mouse_mode,
		"exclusive_popup": popup != null and popup != get_window()}
	values["scene_nodes"] = get_tree().get_node_count()
	values["draw_calls_previous_frame"] = int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
	capture.sample(now, values)

## The process RSS includes libraries and mapped/shared pages; it is not Java heap or PSS.
## Read only the aggregate VmRSS value, never persist paths, command lines or file contents.
static func _resident_bytes() -> Variant:
	if OS.get_name() not in ["Linux", "Android"]:
		return null
	var status := FileAccess.open("/proc/self/status", FileAccess.READ)
	if status != null:
		while not status.eof_reached():
			var line := status.get_line()
			if line.begins_with("VmRSS:"):
				var parts := line.replace("\t", " ").split(" ", false)
				if parts.size() == 3 and parts[1].is_valid_int() and parts[2] == "kB":
					return parts[1].to_int() * 1024
				break
	return null

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_PAUSED:
		_paused = true
		if not capture.active:
			return
		_video.set_paused(true)
		mark(&"application_paused")
		capture.reset_clock()
		_persist()
	elif what == NOTIFICATION_APPLICATION_RESUMED:
		_paused = false
		if capture.active:
			_video.set_paused(false)
			capture.reset_clock()
			mark(&"application_resumed")

func _exit_tree() -> void:
	if capture.active:
		stop()

## For the main title/installation screen only. No global input handler while playing.
func attach_surface(screen: Control) -> void:
	_down_at = -1
	screen.gui_input.connect(_surface_input.bind(screen))

func _surface_input(event: InputEvent, screen: Control) -> void:
	if event.device == InputEvent.DEVICE_ID_EMULATION:
		return
	var position: Vector2
	var pressed: bool
	var pointer: int
	if event is InputEventScreenTouch:
		position = event.position
		pressed = event.pressed
		pointer = event.index
		if event.canceled:
			_down_at = -1
			return
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		position = event.position
		pressed = event.pressed
		pointer = -2
	else:
		return
	var corner := Rect2(screen.size * Vector2(0.85, 0.02), screen.size * Vector2(0.14, 0.15))
	var inside := corner.has_point(position)
	if pressed:
		_down_at = Time.get_ticks_msec() if inside else -1
		_pointer = pointer
		_surface = screen.get_instance_id()
	elif _pointer == pointer:
		var held := _down_at >= 0 and Time.get_ticks_msec() - _down_at >= HOLD_MS
		_down_at = -1
		if inside and held and screen.get_instance_id() == _surface:
			screen.accept_event()
			open_tools.call_deferred()

func _t(en: String, jp: String) -> String:
	return jp if japanese.is_valid() and japanese.call() else en

func open_tools() -> void:
	if not is_instance_valid(_dialog):
		_dialog = AcceptDialog.new()
		_dialog.name = "PerformanceTools"
		_dialog.exclusive = true
		_dialog.transient = true
		_dialog.title = "AQUARIUM"
		_dialog.dialog_autowrap = true
		_capture_btn = _dialog.add_button("", false, "capture")
		_arm_btn = _dialog.add_button("", false, "arm")
		_copy_btn = _dialog.add_button("", false, "copy")
		_dialog.custom_action.connect(_action)
		_dialog.visibility_changed.connect(_dialog_visibility)
		_dialog.get_label().add_theme_font_size_override("font_size", 24)
		for button: Button in [_capture_btn, _arm_btn, _copy_btn, _dialog.get_ok_button()]:
			button.add_theme_font_size_override("font_size", 22)
			button.custom_minimum_size.y = 60
		add_child(_dialog)
	_refresh()
	_dialog.popup_centered_clamped(Vector2i(880, 360), 0.95)

func _dialog_visibility() -> void:
	if DisplayServer.get_name() == "headless" or OS.has_feature("mobile"):
		return
	var touch: bool = pointer_uses_touch.is_valid() and pointer_uses_touch.call() == true
	if _dialog.visible:
		_previous_mouse_mode = Input.mouse_mode
		if not touch:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	elif _previous_mouse_mode >= 0:
		if not touch:
			Input.mouse_mode = _previous_mouse_mode as Input.MouseMode
		_previous_mouse_mode = -1

func _refresh() -> void:
	_dialog.dialog_text = _t("Local performance diagnostics", "ローカルのパフォーマンス診断") + "\n\n" + (
			_t("Recording. Close this panel and play normally.", "記録中。この画面を閉じて通常どおりプレイしてください。")
			if capture.active else _t("Recording is off.", "記録は停止中です。"))
	if FileAccess.file_exists(NEXT_LAUNCH):
		_dialog.dialog_text += "\n" + _t("The next launch will be recorded once.", "次回の起動時に一度だけ記録します。")
	if not _status.is_empty():
		_dialog.dialog_text += "\n" + _status
	_capture_btn.text = _t("Stop and save", "停止して保存") if capture.active else _t("Start", "開始")
	_arm_btn.text = _t("Disarm next launch", "次回の予約を解除") if FileAccess.file_exists(NEXT_LAUNCH) else _t("Record next launch", "次回起動を記録")
	_copy_btn.text = _t("Copy last JSON", "前回のJSONをコピー")
	_copy_btn.disabled = not DisplayServer.has_feature(DisplayServer.FEATURE_CLIPBOARD) or (
			_last_text.is_empty() and not FileAccess.file_exists(REPORT))

func _action(action: StringName) -> void:
	match action:
		&"capture":
			if capture.active:
				_status = _t("Report saved.", "保存しました。") if stop() else _t("Local write failed. Copy the report instead.", "保存に失敗しました。コピーを使ってください。")
			else:
				start()
		&"arm":
			var err := OK
			if FileAccess.file_exists(NEXT_LAUNCH):
				err = DirAccess.remove_absolute(NEXT_LAUNCH)
			else:
				var f := FileAccess.open(NEXT_LAUNCH, FileAccess.WRITE)
				if f == null:
					err = FileAccess.get_open_error()
				else:
					f.close()
			_status = "" if err == OK else _t("Could not change the startup recording.", "起動時の記録設定を変更できませんでした。")
		&"copy":
			if _last_text.is_empty():
				var f := FileAccess.open(REPORT, FileAccess.READ)
				if f != null and f.get_length() <= 250000:
					_last_text = f.get_as_text()
			if not _last_text.is_empty() and DisplayServer.has_feature(DisplayServer.FEATURE_CLIPBOARD):
				DisplayServer.clipboard_set(_last_text)
				_status = _t("Report copied. Paste it into a local text file.", "コピーしました。テキストファイルに貼り付けてください。")
			else:
				_status = _t("Cannot copy the report.", "コピーできませんでした。")
	_refresh()

func _persist() -> bool:
	var now := Time.get_ticks_usec()
	var report := capture.report(now)
	report["video_summary"] = _video.sample(now)
	_last_text = JSON.stringify(report)
	var temp := REPORT + ".tmp"
	var f := FileAccess.open(temp, FileAccess.WRITE)
	if f == null:
		return false
	var ok := f.store_string(_last_text)
	f.close()
	if not ok or DirAccess.rename_absolute(temp, REPORT) != OK:
		DirAccess.remove_absolute(temp)
		return false
	return true
