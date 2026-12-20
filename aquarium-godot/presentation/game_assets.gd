extends RefCounted
## IDs used by the scenes. Their files are supplied by the local installation.

const ImageSource := preload("res://presentation/image_source.gd")
## These BONUS UI sheets live with gallery visuals rather than the UI PAC.
const UI_VISUALS := ["visual/visual_cgmode.png", "visual/visual_musicmode.png"]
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

# These PC atlases share regular and additive draws, so keep their texture
# format and extend colors only into transparent texels.
const EDGE_SHEETS := {
	"charsoundbutton": true, "checkbutton": true, "checkwindowbutton": true,
	"configmenubutton": true, "configtabbarbutton": true,
	"controlbarbutton (2)": true, "extramodebarbutton": true, "keyboardbutton": true,
	"messagewindow": true, "mousecursorbutton": true, "quickconfig": true,
	"savebarbuttonmenu": true, "savelockicon": true, "savetabbarbutton": true,
	"soundbarbutton": true, "systembarbutton": true, "voicebutton": true,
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
	var image: Image = _take(key) if _decoding.has(key) else decode_interface(filename)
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
		var task := WorkerThreadPool.add_task(func() -> void: result.image = decode_interface(filename))
		_decoding[key] = {"task": task, "result": result}


## Decode and extend edge colors before upload, including when prepared on a worker.
static func decode_interface(filename: String) -> Image:
	var image := ImageSource.image(filename)
	if image == null or image.get_format() != Image.FORMAT_RGBA8:
		return image
	var path := _key(filename)
	if path.get_base_dir().get_file() not in ["system", "system-en"]:
		return image
	var sheet := path.get_file()
	# Only CONFIG's page layer draws these sheets, with its premultiplied material.
	if sheet.begins_with("configmenu0") and sheet.length() == 12 and sheet.right(1) in "123456789":
		image.premultiply_alpha()
		return image
	if not EDGE_SHEETS.has(sheet):
		return image
	# Linear sampling reads RGB from clear texels too. Restore every covered
	# texel after extending colors so the authored antialiasing stays intact.
	var original: Image = image.duplicate()
	image.fix_alpha_edges()
	image.blit_rect_mask(original, original, Rect2i(Vector2i.ZERO, image.get_size()), Vector2i.ZERO)
	return image


## Boot-time mod replacements invalidate both forms used by menu callers.
static func invalidate_image(filename: String) -> void:
	var key := _key(filename)
	if _decoding.has(key):
		_take(key)
	_ui.erase(key)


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
	var image := decode_interface(filename)
	if image == null or image.is_empty():
		return null
	built += 1
	return ImageTexture.create_from_image(image)
