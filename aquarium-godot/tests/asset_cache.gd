extends SceneTree
## The picture cache: building off the main thread, upload, budget, pinning and cancelling.

const SIDE := 16
const BYTES := SIDE * SIDE * 4

var _failures := 0
var _completed := 0
var _built: Array = []
var _threads: Array = []
var _guard := Mutex.new()
var _gate := Semaphore.new()
var Cache: GDScript


func _initialize() -> void:
	Cache = load("res://presentation/asset_cache.gd")
	if Cache == null:
		push_error("There is no asset cache")
		quit(1)
		return
	_check_arrival()
	_check_budget()
	_check_pinned()
	_check_failure()
	_check_load_now()
	_check_queue()
	_check_shutdown()
	_check_interface_images()
	_check_limits()
	_check_glyphs()
	_check_bounded()
	_check_held()
	_check_cache_setting()
	check(_completed == 13, "A check stopped before its end (%d of 13 finished)" % _completed)
	if _failures == 0:
		print("Asset cache checks passed")
	quit(1 if _failures else 0)


func check(condition: bool, message: String) -> void:
	if not condition:
		_failures += 1
		push_error(message)


## The picture budget follows the device, and can be set from the command line.
func _check_limits() -> void:
	var Limits: GDScript = load("res://presentation/resource_limits.gd")
	if Limits == null:
		check(false, "There are no resource limits")
		return
	var mb := 1048576
	check(Limits.image_bytes(PackedStringArray(), false) == 256 * mb, "Desktop picture budget")
	check(Limits.image_bytes(PackedStringArray(), true) == 256 * mb, "Mobile picture budget")
	check(Limits.image_bytes(PackedStringArray(["--cache-mb=128"]), true) == 128 * mb, "Set from the command line")
	check(Limits.image_bytes(PackedStringArray(["--cache-mb=plenty"]), false) == 256 * mb, "Nonsense is ignored")
	check(Limits.depth(false, false) == 8 and Limits.depth(true, false) == 24, "Desktop reads far ahead")
	check(Limits.depth(false, true) < 8 and Limits.depth(true, true) < 24, "A phone reads less far")
	_completed += 1


## "Image Cache Size": a setting in settings.cfg, a value of the command line that wins over it.
func _check_cache_setting() -> void:
	var Limits: GDScript = load("res://presentation/resource_limits.gd")
	var Settings: GDScript = load("res://config/settings.gd")
	var mb := 1048576
	var none := PackedStringArray()
	for step: int in [0, 64, 128, 256, 512, 1024]:
		check(Limits.image_bytes(none, false, step) == step * mb, "The setting %d MB sets the budget" % step)
	check(Limits.CACHE_STEPS == [0, 64, 128, 256, 512, 1024], "The six sizes of the original, times eight")
	for wrong: Variant in [100, -64, 2048, "256", 64.0, null]:
		check(Limits.image_bytes(none, false, wrong) == 256 * mb, "A value off the list falls to 256 MB: %s" % [wrong])
	check(Limits.image_bytes(PackedStringArray(["--cache-mb=128"]), false, 1024) == 128 * mb, "The command line wins")
	check(Limits.image_bytes(PackedStringArray(["--cache-mb=0"]), false, 1024) == 0, "Even for 0")
	check(Limits.image_bytes(PackedStringArray(["--cache-mb=-5"]), false, 64) == 64 * mb, "A negative size is ignored")
	var path := "user://test-cache-setting.cfg"
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	var settings: RefCounted = Settings.new(path)
	check(settings.value("image_cache_mb") == 256, "The default is 256")
	settings.set_value("image_cache_mb", 64)
	check(Settings.new(path).value("image_cache_mb") == 64, "A value written to the file persists")
	var file := ConfigFile.new()
	file.load(path)
	file.set_value("preferences", "image_cache_mb", 100)
	file.save(path)
	check(Limits.image_bytes(none, false, Settings.new(path).value("image_cache_mb")) == 256 * mb, "100 in the file means the default")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	check(Limits.depth(false, false, 0) == 1 and Limits.pinned_lines(0) == 1, "With no cache only the next line is looked at")
	check(Limits.depth(false, false, 64 * mb) == 8 and Limits.pinned_lines(64 * mb) == 3, "With a little, as before")
	var cache: RefCounted = Cache.new(BYTES * 4, 1)
	for name in ["a", "b", "c", "d"]:
		cache.load_now(name, _paint(name))
	cache.set_budget(BYTES)
	check(cache.bytes() == BYTES and cache.has("d"), "A smaller budget is applied at once: %d" % cache.bytes())
	cache.shutdown()
	_completed += 1


## A picture a screen still holds costs memory whether the cache keeps it or not, so it is counted.
func _check_held() -> void:
	var cache: RefCounted = Cache.new(BYTES * 2, 1)
	var held: Texture2D = cache.load_now("held", _paint("held"))
	cache.load_now("b", _paint("b"))
	cache.load_now("c", _paint("c"))
	check(cache.has("held") and cache.bytes() == BYTES * 2, "What a screen holds is not dropped to make room")
	cache.release_unpinned()
	check(cache.bytes() == BYTES, "Dropped but still held, it still counts: %d" % cache.bytes())
	var built := _built.size()
	check(cache.load_now("held", _paint("held")) == held and _built.size() == built, "And is not built twice")
	cache.release_unpinned()
	held = null
	check(cache.bytes() == 0, "Let go by all, it is gone: %d" % cache.bytes())
	cache.shutdown()
	_completed += 1


## Nothing that is kept grows without end, and leaving the story lets go of what is not on screen.
## The letters drawn for the narration are kept up to a number, the least used leaving first.
func _check_glyphs() -> void:
	var Limits: GDScript = load("res://presentation/resource_limits.gd")
	var fonts: Dictionary = load("res://config/button_table.gd").new().load_table("user://game/config/fontresource.dat")
	var font := FontFile.new()
	font.load_dynamic_font("user://game/system/" + str(fonts.rows[0][0]).to_lower())
	var glyphs: RefCounted = load("res://story/narration_glyphs.gd").new(font, 36)
	var pixels := func(character: String) -> PackedByteArray:
		return glyphs._glyphs[glyphs.NARRATION_INK][character.unicode_at(0)].texture.get_image().get_data()
	glyphs.prepare("あ水")
	var before: PackedByteArray = pixels.call("あ")
	var last := ""
	for batch in 30:
		last = ""
		for index in 100:
			last += String.chr(0x4E00 + batch * 100 + index)
		glyphs.prepare(last)
		glyphs.prepare("水") # in use all along
	check(glyphs.size() <= Limits.GLYPHS and Limits.GLYPHS == 2000, "Letters are bounded: %d" % glyphs.size())
	check(glyphs.has_all(last) and glyphs.has_all("水"), "The latest text and what is in use stay")
	check(not glyphs.has_all("あ"), "The least used left")
	glyphs.prepare("あ")
	check(pixels.call("あ") == before, "Drawn again, it is the same picture")
	_completed += 1


func _check_bounded() -> void:
	var cache: RefCounted = Cache.new(BYTES * 10, 1)
	cache.load_now("shown", _paint("shown"))
	cache.load_now("old", _paint("old"))
	cache.request("queued", _paint("queued"))
	cache.pin(["shown"])
	cache.release_unpinned()
	check(cache.has("shown") and not cache.has("old") and cache.bytes() == BYTES and cache.idle(),
		"Only what is pinned stays")
	cache.shutdown()
	var Limits: GDScript = load("res://presentation/resource_limits.gd")
	var audio: Node = load("res://story/story_audio.gd").new()
	var stream := AudioStreamOggVorbis.new()
	for index in 200:
		audio._keep(audio._voices, "v%d" % index, stream, Limits.VOICES)
		audio._keep(audio._voices, "again", stream, Limits.VOICES) # one in use all along
	check(audio._voices.size() == Limits.VOICES and audio._voices.has("again") and audio._voices.has("v199")
		and not audio._voices.has("v0"), "The least recently used voices go: %d" % audio._voices.size())
	audio.free()
	var Library: GDScript = load("res://story/story_library.gd")
	Library.invalidate_cache()
	for index in 20:
		Library._keep("scene%d" % index, {"ok": true})
	check(Library._scenes.size() == Limits.SCENES and Library._scenes.has("scene19"), "Few scenes are kept")
	Library.invalidate_cache()
	_completed += 1


## A builder that paints a square, and records that it ran and where.
func _paint(name: String, colour := Color.RED) -> Callable:
	return func() -> Image:
		_guard.lock()
		_built.append(name)
		_threads.append(OS.get_thread_caller_id())
		_guard.unlock()
		var image := Image.create_empty(SIDE, SIDE, false, Image.FORMAT_RGBA8)
		image.fill(colour)
		return image


## A builder that does not return until the test lets it, to hold the only worker busy.
func _held(name: String) -> Callable:
	return func() -> Image:
		_gate.wait()
		return _paint(name).call()


func _settle(cache: RefCounted) -> void:
	var until := Time.get_ticks_msec() + 5000
	while not cache.idle() and Time.get_ticks_msec() < until:
		cache.pump(1000000)
		OS.delay_msec(1)
	check(cache.idle(), "The cache settles")


func _check_arrival() -> void:
	_built.clear()
	_threads.clear()
	var cache: RefCounted = Cache.new(BYTES * 8)
	cache.request("a", _paint("a", Color.BLUE))
	check(cache.texture("a") == null, "Nothing arrives before a pump")
	_settle(cache)
	var texture: Texture2D = cache.texture("a")
	check(texture != null and texture.get_size() == Vector2(SIDE, SIDE), "The picture arrives")
	if texture != null and DisplayServer.get_name() != "headless":
		check(texture.get_image().get_pixel(3, 3) == Color.BLUE, "With its pixels")
	check(_threads.size() == 1 and _threads[0] != OS.get_main_thread_id(), "It was built off the main thread")
	check(cache.bytes() == BYTES and cache.misses == 0, "Its bytes are counted: %d" % cache.bytes())
	cache.request("a", _paint("a"))
	_settle(cache)
	check(_built.size() == 1, "A kept picture is not built again")
	cache.shutdown()
	_completed += 1


func _check_budget() -> void:
	var cache: RefCounted = Cache.new(BYTES * 2)
	for key: String in ["a", "b"]:
		cache.request(key, _paint(key))
		_settle(cache)
	cache.texture("a") # "b" is now the one longest unused
	cache.request("c", _paint("c"))
	_settle(cache)
	check(cache.has("a") and not cache.has("b") and cache.has("c"), "The least recently used goes first")
	check(cache.bytes() == BYTES * 2, "Within the budget: %d" % cache.bytes())
	cache.shutdown()
	_completed += 1


func _check_pinned() -> void:
	var cache: RefCounted = Cache.new(BYTES)
	cache.pin(["a", "b"])
	for key: String in ["a", "b", "c"]:
		cache.request(key, _paint(key))
		_settle(cache)
	check(cache.has("a") and cache.has("b") and not cache.has("c"), "What is pinned stays, over the budget too")
	cache.pin([])
	cache.pump(1000000)
	check(cache.bytes() == BYTES, "Unpinned, the excess goes: %d" % cache.bytes())
	cache.shutdown()
	_completed += 1


func _check_failure() -> void:
	var cache: RefCounted = Cache.new(BYTES * 8)
	var calls: Array = []
	var broken := func() -> Image:
		calls.append(1)
		return null
	for attempt in 2:
		cache.request("gone", broken)
		_settle(cache)
	check(cache.texture("gone") == null and cache.failed("gone"), "A picture that cannot be built says so")
	check(calls.size() == 1, "And is tried once: %d" % calls.size())
	cache.shutdown()
	_completed += 1


func _check_load_now() -> void:
	_built.clear()
	var cache: RefCounted = Cache.new(BYTES * 8, 1)
	check(cache.load_now("a", _paint("a")) != null and cache.misses == 1, "load_now answers at once, and counts")
	check(cache.load_now("a", _paint("a")) != null and cache.misses == 1 and _built.size() == 1, "A kept one is no miss")
	cache.request("b", _paint("b"))
	cache.pump(1000000) # starts it
	check(cache.load_now("b", _paint("b")) != null and _built.count("b") == 1, "One on its way is waited for, not rebuilt")
	_settle(cache)
	check(cache.bytes() == BYTES * 2, "Nothing is counted twice: %d" % cache.bytes())
	cache.shutdown()
	var tiny: RefCounted = Cache.new(0)
	check(tiny.load_now("x", _paint("x")) != null and tiny.load_now("y", _paint("y")) != null, "Handed over even with no room")
	check(tiny.bytes() == 0, "And what does not fit is not kept: %d" % tiny.bytes())
	tiny.shutdown()
	_completed += 1


func _check_queue() -> void:
	_built.clear()
	var cache: RefCounted = Cache.new(BYTES * 8, 1)
	cache.request("held", _held("held"))
	cache.pump(1000000) # the only worker takes it
	cache.request("later", _paint("later"), 5)
	cache.request("unwanted", _paint("unwanted"), 5)
	cache.request("urgent", _paint("urgent"), 1)
	cache.keep_only(["held", "later", "urgent"])
	_gate.post()
	_settle(cache)
	check(_built == ["held", "urgent", "later"], "By urgency, and without what is no longer wanted: %s" % [_built])
	cache.shutdown()
	_built.clear()
	cache = Cache.new(BYTES * 8, 1)
	cache.request("running", _held("running"), -1)
	cache.pump(1000000)
	cache.request("obsolete", _paint("obsolete"), -1)
	cache.request("still-useful", _paint("still-useful"), -1)
	cache.release_urgency("running", -1, false)
	cache.release_urgency("obsolete", -1, false)
	cache.release_urgency("still-useful", -1, true)
	cache.request("current-turn", _paint("current-turn"), -1)
	_gate.post()
	_settle(cache)
	check(_built == ["running", "current-turn", "still-useful"],
		"A superseded turn finishes its running worker without delaying the new one: %s" % [_built])
	cache.shutdown()
	_completed += 1


## The interface's own pictures: a fixed set, read once, decoded ahead on workers when asked.
func _check_interface_images() -> void:
	var Assets: GDScript = load("res://presentation/game_assets.gd")
	var path := "user://asset-cache-test.png"
	var image := Image.create_empty(SIDE, SIDE, false, Image.FORMAT_RGBA8)
	image.fill(Color.GREEN)
	image.save_png(path)
	Assets.prefetch([path, "user://no-such-picture.png"])
	var first: Texture2D = Assets.ui_image(path)
	check(first != null and first.get_size() == Vector2(SIDE, SIDE), "A picture decoded ahead is handed over")
	check(Assets.ui_image(path) == first, "And is read only once")
	check(Assets.ui_image("user://no-such-picture.png") == null, "A missing one is null")
	Assets.release()
	check(Assets.ui_image(path) != first, "Released, it is read again")
	Assets.release()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	_completed += 1


func _check_shutdown() -> void:
	var cache: RefCounted = Cache.new(BYTES * 8, 2)
	for index in 12:
		cache.request("p%d" % index, _paint("p"))
	cache.pump(1000000)
	cache.shutdown()
	check(cache.idle() and cache.bytes() == 0, "Shutting down leaves nothing behind")
	_completed += 1
