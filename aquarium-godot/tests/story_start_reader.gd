extends SceneTree


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	var script_path := OS.get_environment("AQUARIUM_TEST_SCRIPT")
	if script_path.is_empty():
		fail("Set AQUARIUM_TEST_SCRIPT to the installed original aqu_01_01_en.bin")
		return

	var file := FileAccess.open(script_path, FileAccess.READ)
	if file == null:
		fail("Could not open the original START script: " + script_path)
		return
	var data := file.get_buffer(file.get_length())
	file.close()

	var reader_script := load("res://story/nexas_script_reader.gd") as Script
	if reader_script == null:
		fail("The START route needs a NeXAS script reader")
		return
	var reader: RefCounted = reader_script.new()
	var result: Dictionary = reader.parse(data)
	if not result.get("ok", false):
		fail("Could not parse the original START script: " + str(result.get("error", "unknown error")))
		return

	var opcodes: Array = result["opcodes"]
	if opcodes.size() != 6615:
		fail("The original opening script must retain all 6615 global instructions")
		return
	if result["constant_strings"][3] != "—Everything was engulfed in a raging sea of fire. ":
		fail("The reader must preserve the original UTF-8 story text")
		return

	var functions: Array = result["functions"]
	var function_ids: Array[int] = []
	for function: Dictionary in functions:
		function_ids.append(int(function["id"]))
	if function_ids != [1, 2, 75, 76, 83, 84, 89, 91, 126, 127]:
		fail("The opening script's declared function IDs must be preserved")
		return

	data[0] = 0
	var malformed: Dictionary = reader.parse(data)
	if malformed.get("ok", true):
		fail("A script with a damaged signature must be rejected")
		return

	print("START script reader checks passed")
	quit()


func fail(message: String) -> void:
	push_error(message)
	quit(1)
