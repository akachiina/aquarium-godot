extends SceneTree
## A reusable test against one standing expression in a local installation.
const Api := preload("res://mods/mod_api.gd")
const Source := preload("res://presentation/image_source.gd")
const Runner := preload("res://story/story_runner.gd")
const OWNER := "org.example.spriteprobe"

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 2:
		_fail("Pass a local installation and a known expression ID suffix.")
		return
	Source.layers = [args[0]]
	var id := "original:sprite/" + args[1]
	var api := Api.new(OWNER, args[0])
	var frame := api.load_sprite(id)
	if not api.sprite_ids().has(id) or not frame.get("texture") is Texture2D:
		_fail("Discover and compose an original standing expression")
		return
	var image: Image = frame.texture.get_image()
	if not image.get_used_rect().has_area() or not frame.get("origin") is Vector2i:
		_fail("Sprite has visible pixels and an authored origin")
		return
	if not api.register_campaign("sprite", "Synthetic sprite probe", "intro", {"intro": [
			{"id": 10, "type": "line", "text": "Test", "next": 1,
				"presentation": [{"type": "sprite", "asset": id, "place": 0}]},
			{"id": 20, "type": "line", "text": "Test again", "next": 2,
				"presentation": [{"type": "remove_sprite", "place": 0}]},
			{"id": 30, "type": "title"}
		]}):
		_fail("Register validated stand cues")
		return
	var runner := Runner.new("en")
	if runner.start(OWNER + "/sprite/intro").kind != "line" or runner.picture().stands.is_empty():
		_fail("Stage owns the original standing expression")
		return
	var saved := runner.snapshot(true)
	var clone := Runner.new("en")
	if not clone.restore(saved) or clone.picture().stands != runner.picture().stands:
		_fail("Standing expression is reconstructed after loading")
		return
	if runner.advance().kind != "line" or not runner.picture().stands.is_empty():
		_fail("Remove sprite cue clears the stage")
		return
	print("Mod sprite OK: composed pixels, display, removal and restore")
	quit()

func _fail(message: String) -> void:
	printerr("FAIL: ", message)
	quit(1)
