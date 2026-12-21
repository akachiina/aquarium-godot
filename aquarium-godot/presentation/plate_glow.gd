extends Node
## CButton feedback for live controls. Tint Godot's own draw calls, including
## the caption, instead of placing a second plate under the original text.

const Feedback := preload("res://presentation/button_feedback.gd")
const Pulse := preload("res://presentation/button_pulse.gdshader")

var feedback := Feedback.new()
var _button: BaseButton
var _material := ShaderMaterial.new()
var _strength := 0.0


static func attach(button: BaseButton) -> Node:
	var existing := button.get_node_or_null(^"PlateGlow")
	if existing != null:
		return existing
	var glow: Node = load("res://presentation/plate_glow.gd").new()
	glow.name = "PlateGlow"
	button.add_child(glow)
	return glow


func _ready() -> void:
	_button = get_parent() as BaseButton
	_material.shader = Pulse
	_button.material = _material
	_button.mouse_entered.connect(_wake)
	_button.focus_entered.connect(_wake)
	_button.button_down.connect(_wake)
	_wake()


## Let the stock control draw its own plate and text with matching insets.
func set_plate(box: StyleBox) -> void:
	var button := get_parent() as BaseButton
	for state in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		button.add_theme_stylebox_override(state, box)
	button.add_theme_stylebox_override("focus", StyleBoxEmpty.new())


## Decorative children of composite buttons share their parent's tint.
static func include_children(parent: CanvasItem) -> void:
	for node: Node in parent.get_children():
		if node is CanvasItem:
			node.use_parent_material = true
			include_children(node)


func _wake() -> void:
	set_process(true)


func _process(delta: float) -> void:
	var highlighted := not _button.disabled and (_button.is_hovered() or _button.has_focus() or _button.button_pressed)
	if _button.disabled:
		feedback.progress = 0
	else:
		feedback.advance(delta, highlighted)
	var strength := feedback.strength()
	if strength != _strength:
		_strength = strength
		var tint := Feedback.additive(strength)
		_material.set_shader_parameter("boost", Vector3(tint.r, tint.g, tint.b))
	if not highlighted and feedback.progress == 0:
		set_process(false)
