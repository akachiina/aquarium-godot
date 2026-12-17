extends ColorRect
## The installer's backdrop: waves in the blues of the original LOAD menu, drifting slowly. A shader
## paints it, so it covers any window shape without a texture. Drift stops while the window is
## unfocused (the node is not processed) and never touches input.

const Shader_ := preload("res://installation/ui/waves.gdshader")
const DRIFT := 0.12 # radians per second: one swell in about 50 s

var _material := ShaderMaterial.new()


func _init() -> void:
	_material.shader = Shader_
	material = _material
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	color = Color.WHITE


func _ready() -> void:
	resized.connect(_fit)
	_fit()


## The waves keep their size in design pixels, so a taller or wider window shows more of the same sea
## (more bands) rather than a stretched one.
func _fit() -> void:
	_material.set_shader_parameter("area", size)


func set_drift(enabled: bool) -> void:
	set_process(enabled)


func _process(_delta: float) -> void:
	_material.set_shader_parameter("phase", fmod(Time.get_ticks_msec() / 1000.0 * DRIFT, TAU))
