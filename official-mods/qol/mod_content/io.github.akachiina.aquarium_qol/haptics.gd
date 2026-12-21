extends RefCounted
## The mod owns the opt-in, patterns, rate limit and actuator. The host only reports events.
const PATTERNS := {
	"activate": Vector3(24, 0.28, 0.10),
	"back": Vector3(28, 0.14, 0.16),
	"confirm": Vector3(40, 0.34, 0.23),
	"panel_reveal": Vector3(36, 0.24, 0.21),
}
const STORY_PATTERNS := {
	"impact": Vector3(90, 0.20, 0.62),
	"knock": Vector3(36, 0.34, 0.18),
	"surprise": Vector3(52, 0.45, 0.25),
}
# Reviewed against the original Japanese SEPlay instructions and nearby scene actions.
# No matching by character, filename prefix, inferred emotion or dialogue at runtime.
const ORIGINAL_SE := {
	"knock02": "knock",
	"falldown14": "impact",
	"explo_medium_10": "impact",
	"ga-n01": "surprise",
}
const GAP_MS := 100
var _category := ""
var _device := -1
var _handheld := false
var _until := -1
var _last := -1000
var _android_motor: Object
var _android_motor_checked := false


static func service_action(category: String, pattern: String, target: Dictionary) -> String:
	if category == "interface" and target.get("recent", false) and pattern in ["activate", "back", "confirm"]:
		return pattern
	if category == "story" and target.get("story", false) and pattern in STORY_PATTERNS:
		return pattern
	return ""


static func plan(event: Dictionary, prefs: Dictionary, mobile: bool, pads: PackedInt32Array) -> Dictionary:
	var category: String = event.get("category", "")
	var pattern := Vector3.ZERO
	if category == "interface":
		pattern = PATTERNS.get(event.get("action"), Vector3.ZERO)
	elif category == "story" and event.get("action") == "screen_shake":
		var detail: Dictionary = event.get("detail", {})
		var frames := int(detail.get("frames", 0))
		var strength := int(detail.get("strength", 0))
		if frames >= 3 and strength >= 4:
			var heft := clampf(float(strength) / 32.0, 0.18, 1.0)
			pattern = Vector3(clampf(frames * 1000.0 / 60.0, 20, 140), 0.34 * heft, 0.60 * heft)
	elif category == "story":
		var action: String = event.get("action", "")
		if action == "sound_effect":
			var asset: String = event.get("detail", {}).get("id", "")
			action = ORIGINAL_SE.get(asset.to_lower().get_file().get_basename(), "") if not "/" in asset else ""
		pattern = STORY_PATTERNS.get(action, Vector3.ZERO)
	if pattern.x <= 0:
		return {}
	var level := clampf(float(prefs.get("haptic_" + category, 0)) / 100.0, 0.0, 1.0)
	if level <= 0:
		return {}
	var device: int = int(event.get("device", -1))
	var handheld: bool = event.get("input") == "touch" and mobile
	if not handheld and (event.get("input") != "controller" or device not in pads):
		return {}
	return {"duration": roundi(pattern.x), "weak": pattern.y * level, "strong": pattern.z * level,
		"device": device, "handheld": handheld, "category": category}


func _vibrator() -> Object:
	if not _android_motor_checked:
		_android_motor_checked = true
		if OS.has_feature("android") and Engine.has_singleton("AndroidRuntime"):
			var runtime: Object = Engine.get_singleton("AndroidRuntime")
			var context: Object = runtime.getApplicationContext()
			if context != null:
				_android_motor = context.getSystemService("vibrator")
	return _android_motor


func feedback(event: Dictionary, prefs: Dictionary) -> bool:
	if event.get("category") == "lifecycle":
		if event.get("action") == "cancel" or (event.get("action") == "cancel_story" and _category == "story"):
			stop()
		return false
	if DisplayServer.get_name() == "headless":
		return false
	var output := plan(event, prefs, OS.has_feature("android") or OS.has_feature("ios"),
		PackedInt32Array(Input.get_connected_joypads()))
	if output.is_empty():
		return false
	if output.handheld and OS.has_feature("android"):
		var motor := _vibrator()
		if motor != null and not bool(motor.hasVibrator()):
			return false
	var now := Time.get_ticks_msec()
	if now - _last < GAP_MS:
		return false
	_last = now
	stop(false)
	_category = output.category
	_until = now + int(output.duration)
	_device = output.device
	_handheld = output.handheld
	if _handheld:
		Input.vibrate_handheld(output.duration, maxf(output.weak, output.strong))
	else:
		Input.start_joy_vibration(_device, output.weak, output.strong, float(output.duration) / 1000.0)
	return true


func stop(reset_gap := true) -> void:
	if Time.get_ticks_msec() < _until:
		if _handheld:
			# Do not assume a zero-duration pulse cancels a running Android effect.
			# Without this service, the existing pulse expires by itself (at most 140 ms).
			var motor := _vibrator()
			if motor != null:
				motor.cancel()
		elif _device >= 0 and _device in Input.get_connected_joypads():
			Input.stop_joy_vibration(_device)
	_category = ""
	_device = -1
	_handheld = false
	_until = -1
	if reset_gap:
		_last = -1000
