extends RefCounted
## IDs used by the scenes. Their files are supplied by the local installation.

const ImageSource := preload("res://presentation/image_source.gd")
const PATHS := {
	"boot.publisher": "visual/visual_eg.png",
	"boot.voice": "system/02068.ogg",
	"title.background": "movie/op_title.wmv",
	"title.overlay": "system/siromoya.png",
	"title.logo": "system/title_logo.png",
	"title.buttons": "prepared/title_button.json",
	"title.buttons.normal": "system/titlebutton_off.png",
	"title.buttons.highlighted": "system/titlebutton_on.png",
	"title.voice": "system/02056.ogg",
	"audio.cursor": "system/systemse_cursor.ogg",
	"audio.select": "system/systemse_select.ogg",
	"config.background": "system/configbase.png",
}

# The interface's own pictures are a fixed set: kept once read, and shared by whoever draws them.
static var _ui := {} # path -> ImageTexture
static var _decoding := {} # path -> {task, result}
## Textures made so far: a screen that was prepared opens without raising it.
static var built := 0

var root: String


func _init(install_root: String) -> void:
	root = install_root


func path(id: String) -> String:
	return root.path_join(PATHS[id])


func texture(id: String) -> ImageTexture:
	return ui_image(PATHS[id])


static func ui_image(filename: String) -> ImageTexture:
	var key := _key(filename)
	if _ui.has(key):
		return _ui[key]
	var image: Image = _take(key) if _decoding.has(key) else ImageSource.image(filename)
	keep(filename, image)
	return _ui.get(key)


static func holds(filename: String) -> bool:
	return _ui.has(_key(filename))


## Takes a picture decoded elsewhere (see preparation.gd) as an interface picture.
static func keep(filename: String, image: Image) -> void:
	var key := _key(filename)
	if _ui.has(key) or image == null or image.is_empty():
		return
	_ui[key] = ImageTexture.create_from_image(image)
	built += 1


## Decodes interface pictures on workers, ahead of the screen that will want them.
static func prefetch(filenames: Array) -> void:
	for filename: String in filenames:
		var key := _key(filename)
		if _ui.has(key) or _decoding.has(key) or not ImageSource.has(filename):
			continue
		var result := {}
		var task := WorkerThreadPool.add_task(func() -> void: result.image = ImageSource.image(filename))
		_decoding[key] = {"task": task, "result": result}


## Waits for the decoding under way and drops every picture not named in `kept`.
static func release(kept: Array = []) -> void:
	for key: String in _decoding.keys():
		_take(key)
	var wanted := kept.map(_key)
	for key: String in _ui.keys():
		if not wanted.has(key):
			_ui.erase(key)


## One picture whether it is named with or without its extension.
static func _key(filename: String) -> String:
	return filename.to_lower().trim_suffix(".png")


static func _take(filename: String) -> Image:
	var job: Dictionary = _decoding[filename]
	WorkerThreadPool.wait_for_task_completion(job.task)
	_decoding.erase(filename)
	return job.result.get("image")


## `filename` is a logical name, as for ui_image and prefetch (see image_source.gd).
static func load_image(filename: String) -> ImageTexture:
	var image := ImageSource.image(filename)
	if image == null or image.is_empty():
		return null
	built += 1
	return ImageTexture.create_from_image(image)
